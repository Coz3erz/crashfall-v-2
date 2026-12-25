extends Node
## Resumable run slot. One versioned JSON file under user:// with temp-write
## validation and a last-good backup. Writes are coalesced; never every frame.
## Only a game world that registered itself (attach_world) while the run is
## "armed" can write, so tutorial / cutscene / replay never touch the slot.

signal save_status_changed(status: String)

## The campaign and Endless Mode each have their own slot, so starting one never touches the other.
var slot_name := "run_slot"
var SLOT: String:
	get: return "user://%s.json" % slot_name
var TMP: String:
	get: return "user://%s.tmp" % slot_name
var BAK: String:
	get: return "user://%s.bak" % slot_name
const COALESCE_SEC := 1.0
const MAX_LATENCY_SEC := 4.0
const PERIODIC_SEC := 20.0

var schema_version: int = RunSnapshot.VERSION
var write_pending := false
var restoring := false
var suspended := false            ## true = never write (set while a non-run scene drives the game)
var armed := false                ## a real run (New Game / Continue / first-run tutorial) is active
var last_valid_snapshot: RunSnapshot = null
var last_status := ""
var pending_resume: RunSnapshot = null   ## handed from the menu to game.gd
var tutorial_return := "game"            ## "game" = story entry (crash choice), "menu" = How to Play replay

var _world: Node = null
var _since_request := 0.0
var _since_first := 0.0
var _periodic := 0.0
var _toast: Label
signal saved_toast   ## the HUD plays a small save animation next to the day counter

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_slot()
	_split_old_slot()
	var layer := CanvasLayer.new()
	layer.layer = 140
	add_child(layer)
	_toast = Label.new()
	_toast.text = "Progress saved"
	_toast.add_theme_font_override("font", GameFont.get_font())
	_toast.add_theme_font_size_override("font_size", 16)
	_toast.add_theme_color_override("font_color", Color(0.6, 1.0, 0.75))
	_toast.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_toast.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_toast.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_toast.offset_right = -24
	_toast.offset_bottom = -18
	_toast.modulate.a = 0.0
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_toast)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED \
			or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		flush_checkpoint()

# ---------------------------------------------------------------- world link
func attach_world(world: Node) -> void:
	_world = world
	if not armed and not can_resume():
		armed = true   # first run (e.g. straight from the tutorial) with no slot to protect
	_periodic = 0.0

func detach_world(world: Node) -> void:
	if _world == world:
		_world = null
	write_pending = false

func can_write() -> bool:
	return armed and not suspended and not restoring and is_instance_valid(_world)

# ---------------------------------------------------------------- loading
func can_resume() -> bool:
	return last_valid_snapshot != null

func load_slot() -> RunSnapshot:
	var snap := _read(SLOT)
	if snap == null and FileAccess.file_exists(SLOT):
		snap = _read(BAK)
		if snap != null:
			DirAccess.copy_absolute(BAK, SLOT)   # repair the main slot from the last good copy
			_status("recovered")
		else:
			_status("corrupt")
	elif snap == null:
		snap = _read(BAK)
	last_valid_snapshot = snap
	return snap

## Points loading and saving at one of the two modes.
func use_slot(endless: bool) -> RunSnapshot:
	write_pending = false
	slot_name = "endless_slot" if endless else "run_slot"
	return load_slot()

## Endless runs used to live in the campaign's slot: move one over if it's there.
func _split_old_slot() -> void:
	if last_valid_snapshot == null or not is_endless(last_valid_snapshot):
		return
	if not FileAccess.file_exists("user://endless_slot.json"):
		DirAccess.copy_absolute(SLOT if FileAccess.file_exists(SLOT) else BAK, "user://endless_slot.json")
	clear_slot()

static func is_endless(snap: RunSnapshot) -> bool:
	var run: Variant = snap.extensions.get("run", {})
	return run is Dictionary and bool(run.get("endless", false))

func _read(path: String) -> RunSnapshot:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var text := f.get_as_text()
	f.close()
	return RunSnapshot.from_dict(JSON.parse_string(text))

# ---------------------------------------------------------------- writing
func request_checkpoint(_reason: String = "") -> void:
	if not can_write():
		return
	if not write_pending:
		_since_first = 0.0
	write_pending = true
	_since_request = 0.0

func _process(delta: float) -> void:
	if _toast.modulate.a > 0.0:
		_toast.modulate.a = maxf(0.0, _toast.modulate.a - delta * 0.8)
	if get_tree().paused or not can_write():
		return
	if GameManager.current_phase == GameManager.Phase.SURVIVE:
		_periodic += delta
		if _periodic >= PERIODIC_SEC:
			_periodic = 0.0
			request_checkpoint("periodic")
	if write_pending:
		_since_request += delta
		_since_first += delta
		if _since_request >= COALESCE_SEC or _since_first >= MAX_LATENCY_SEC:
			flush_checkpoint()

## Capture now (if the world is in a stable state) and write. Safe to call any time.
func flush_checkpoint() -> bool:
	write_pending = false
	if not can_write():
		return false
	var snap := capture_run(_world)
	if snap == null:
		return false
	return write_snapshot(snap)

func write_snapshot(snap: RunSnapshot, toast := true) -> bool:
	if not armed or suspended:
		return false
	snap.saved_unix = int(Time.get_unix_time_from_system())
	var text := JSON.stringify(snap.to_dict())
	_status("saving")
	var f := FileAccess.open(TMP, FileAccess.WRITE)
	if f == null:
		_status("error")
		return false
	f.store_string(text)
	f.close()
	# Validate what actually landed on disk before it may replace anything.
	if _read(TMP) == null:
		_status("error")
		return false
	if _read(SLOT) != null:
		DirAccess.copy_absolute(SLOT, BAK)
	if DirAccess.rename_absolute(TMP, SLOT) != OK:
		var g := FileAccess.open(SLOT, FileAccess.WRITE)
		if g == null:
			_status("error")
			return false
		g.store_string(text)
		g.close()
		if _read(SLOT) == null:
			DirAccess.copy_absolute(BAK, SLOT)
			_status("error")
			return false
	last_valid_snapshot = snap
	_status("saved")
	if toast and is_instance_valid(_world):
		saved_toast.emit()
	return true

func clear_slot() -> void:
	write_pending = false
	for p in [SLOT, TMP, BAK]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
	last_valid_snapshot = null
	_status("cleared")

func _status(s: String) -> void:
	last_status = s
	save_status_changed.emit(s)

# ---------------------------------------------------------------- run-level helpers
## Fresh BUILD checkpoint built from GameManager alone (day rollover / death retry).
func snapshot_day_start(loadout: Dictionary = {}, day := -1) -> RunSnapshot:
	var s := RunSnapshot.new()
	s.day = GameManager.current_sol if day < 1 else day
	s.phase = "BUILD"
	s.time_left = GameManager.day_length
	s.mass_remaining = GameManager.budget_for_day(s.day)
	s.inventory = loadout.duplicate()
	s.equipped_loadout = loadout.duplicate()
	s.extensions = _ext(true)
	return s

## Namespaced extra state: run mode (endless/seed/rerolls) and the Field Kit + garden.
func _ext(morning: bool) -> Dictionary:
	var out := {"run": GameManager.run_state()}
	out["run"]["rerolls"] = 0 if morning else GameManager.rerolls
	var field := get_node_or_null("/root/Field")
	if field != null:
		out["field"] = field.save_state(morning)
	return out

func save_day_start(loadout: Dictionary = {}, day := -1) -> void:
	write_pending = false
	write_snapshot(snapshot_day_start(loadout, day), false)

func begin_new_run(endless := false) -> void:
	use_slot(endless)
	clear_slot()
	var field := get_node_or_null("/root/Field")
	if field != null:
		field.reset()
	tutorial_return = "game"
	armed = true
	suspended = false
	pending_resume = null

func begin_continue(endless := false) -> RunSnapshot:
	var snap := use_slot(endless)
	if snap == null:
		return null
	armed = true
	suspended = false
	pending_resume = snap
	GameManager.apply_snapshot(snap)
	return snap

func end_run() -> void:
	if suspended:
		return   # a test run finishing must not delete the real save
	clear_slot()
	armed = false

## Non-run entry (tutorial / replay) – keeps the slot untouched.
func enter_sandbox() -> void:
	armed = false
	pending_resume = null

# ---------------------------------------------------------------- capture
func capture_run(world: Node) -> RunSnapshot:
	if not is_instance_valid(world) or not world.has_method("checkpoint_phase"):
		return null
	var phase: String = world.checkpoint_phase()
	if phase == "":
		return null
	var s := RunSnapshot.new()
	s.day = GameManager.current_sol
	s.phase = phase
	s.mass_remaining = GameManager.mass_budget
	s.inventory = GameManager.inventory.duplicate()
	s.pending_delivery = GameManager.pending_delivery.duplicate()
	s.equipped_loadout = GameManager.equipped_loadout.duplicate()
	s.time_left = GameManager.day_length
	if phase == "SURVIVE":
		s.time_left = world.day_loop.time_left
	s.vitals = BaseManager.capture_vitals()
	s.extensions = _ext(false)
	if phase == "BUILD":
		return s   # the base is rebuilt from scratch every day; nothing placed yet
	var crate: Variant = world.get("crate")   # may be a freed instance after pickup; never type it
	var has_pending := false
	for k in s.pending_delivery:
		has_pending = has_pending or int(s.pending_delivery[k]) > 0
	if has_pending:
		var pos: Vector2 = world.crate_drop_pos()
		if is_instance_valid(crate) and not crate.is_queued_for_deletion() and crate.is_landed:
			pos = crate.global_position
		s.delivery_state = {"crate": "landed", "pos": RunSnapshot.arr(pos)}
	else:
		s.delivery_state = {"crate": "none"}
	var ids := {}
	for m in BaseManager.modules_in(world):
		var d: Dictionary = m.capture_state(world)
		ids[m] = d["id"]
		s.modules.append(d)
	for w in get_tree().get_nodes_in_group("wires"):
		if not is_instance_valid(w) or not world.is_ancestor_of(w) or not is_instance_valid(w.source_module):
			continue
		var src_id = ids.get(w.source_module)
		if src_id == null:
			continue
		var wd := {"src_mod": src_id, "src_port": str(w.source_node.name), "state": "dropped",
			"hand": RunSnapshot.arr(w.hand_pos)}
		if w.is_plugged and is_instance_valid(w.target_module) and ids.has(w.target_module):
			wd["state"] = "plugged"
			wd["dst_mod"] = ids[w.target_module]
			wd["dst_port"] = str(w.plugged_receiver.name)
		elif w.is_held:
			wd["state"] = "held"
		s.wires.append(wd)
	var p: Node = world.player
	if is_instance_valid(p):
		s.player_state = {"pos": RunSnapshot.arr(p.global_position), "outside": bool(p.is_outside),
			"facing": str(p.facing_dir)}
	return s

# ---------------------------------------------------------------- restore
## Order: modules (+ports) -> cables -> player -> vitals -> power -> timer (timer is the caller's).
func restore_run(world: Node, snap: RunSnapshot) -> void:
	restoring = true
	BaseManager.begin_batch()
	var by_id := {}
	for m in BaseManager.modules_in(world):
		by_id[m.get_save_id(world)] = m
	for d in snap.modules:
		if not (d is Dictionary):
			continue
		var id := str(d.get("id", ""))
		var m: BaseModule = by_id.get(id)
		if m == null and not bool(d.get("authored", false)):
			m = _spawn_module(world, d)
		if m == null:
			continue
		by_id[id] = m
		m.restore_state(d)
	var p: Node = world.player
	var held: Node2D = null
	for wd in snap.wires:
		if not (wd is Dictionary):
			continue
		var src: BaseModule = by_id.get(str(wd.get("src_mod", "")))
		if src == null:
			continue
		var port := src.get_node_or_null(NodePath(str(wd.get("src_port", ""))))
		if port == null or not port.has_method("spawn_wire"):
			continue
		var w: Node2D = port.spawn_wire(true)
		if w == null:
			continue
		var state := str(wd.get("state", "dropped"))
		var dst: BaseModule = by_id.get(str(wd.get("dst_mod", "")))
		var rcv: Node = dst.get_node_or_null(NodePath(str(wd.get("dst_port", "")))) if dst != null else null
		if state == "plugged" and rcv != null and rcv.has_method("restore_wire"):
			rcv.restore_wire(w)
		elif state == "held" and is_instance_valid(p) and held == null:
			held = w
		else:
			w.restore_dropped(RunSnapshot.vec(wd.get("hand"), w.socket_pos))
	if is_instance_valid(p):
		var ps := snap.player_state
		world.restore_player(RunSnapshot.vec(ps.get("pos"), p.global_position), bool(ps.get("outside", false)))
		if held != null:
			p.current_wire = held
			held.pick_up(p.global_position)
			held.restore_dropped(p.global_position, true)
	BaseManager.restore_vitals(snap.vitals)
	BaseManager.end_batch()
	restoring = false

func _spawn_module(world: Node, d: Dictionary) -> BaseModule:
	var path := str(d.get("scene", ""))
	if not path.begins_with("res://scenes/modules/") or not ResourceLoader.exists(path):
		return null
	var ps := load(path) as PackedScene
	if ps == null:
		return null
	var m := ps.instantiate() as BaseModule
	if m == null:
		return null
	m.set_meta("save_id", str(d.get("id", "")))
	m.is_constructing = bool(d.get("constructing", false))
	m.position = RunSnapshot.vec(d.get("pos"))
	m.rotation = float(d.get("rot", 0.0))
	m.set("_restored_ports", d.get("ports", []))
	world.add_child(m)
	if m.is_constructing:
		m.start_construction()
	return m
