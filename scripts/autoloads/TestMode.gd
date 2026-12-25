extends Node
## AUTOLOAD "TestMode". Everything behind the dev console (scripts/ui/DevMenu.gd).
##
## A TEST RUN is a throwaway run: whole base built and plugged in, every item infinite, every journal
## page and recipe unlocked, no shop or rover. While `active` is true nothing reaches the player's real
## save, journal, codex or endless record. It ends when the main menu loads (leave()).

const GAME := "res://scenes/main scenes/game.tscn"
const START_DAY := 5      ## late enough for the dust devil to be outside
const PLENTY := 99

## Machine id -> centres. Spots respect the reactor and exit clearances used by build mode.
const LAYOUT := [
	["Solar Panel", Vector2(-250, 340)], ["Solar Panel", Vector2(-250, 580)], ["Solar Panel", Vector2(60, 640)],
	["Solar Panel", Vector2(760, 730)], ["Life Support", Vector2(980, 180)], ["Thermal Control", Vector2(-60, 130)],
	["Solar Splitter", Vector2(860, 480)], ["Workshop", Vector2(1150, 440)], ["Lab", Vector2(1150, 600)],
	["Comms", Vector2(1100, 755)]]
## [from, output socket, to]. Numbers index LAYOUT, -1 is the reactor.
const CABLES := [
	[0, "WireSource", -1], [1, "WireSource", -1], [2, "WireSource", -1], [3, "WireSource", 9],
	[-1, "WireSource3", 4], [-1, "WireSource2", 5], [-1, "WireSource", 6]]

var active := false
var skip_morning := true     ## test runs start with the base up instead of the day card, shop and rover
var infinite := false
var all_shop := false        ## the supply sheet lists everything the rover can carry
var instant_build := false
var no_breakdowns := false   ## machines never fail on their own (hazards still break them)
var walk_speed := 1.0
var zoom := 1.0
var noclip := false
var hide_hud := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

func world() -> Node:
	var w: Variant = SaveManager.get("_world")
	return w if is_instance_valid(w) else null

func player() -> Node2D:
	var w := world()
	return w.player if w != null else null

## Infinite supplies apply only once the shop is closed, so shop limits and refunds stay honest.
func infinite_on() -> bool:
	return infinite and world() != null and GameManager.current_phase in [GameManager.Phase.ROVER, GameManager.Phase.SURVIVE]

# ------------------------------------------------------------------ entering / leaving
## Saves the real run one last time, then blocks every write until the main menu.
func enter() -> void:
	if active:
		return
	SaveManager.flush_checkpoint()
	SaveManager.write_pending = false
	SaveManager.suspended = true
	active = true
	PauseMenu.dev_unlocked = true
	infinite = true
	calm(true)
	unlock_journal()

func leave() -> void:
	infinite = false
	all_shop = false
	instant_build = false
	walk_speed = 1.0
	zoom = 1.0
	noclip = false
	hide_hud = false
	calm(false)
	Engine.time_scale = 1.0
	apply_view()
	if not active:
		return
	active = false
	SaveManager.suspended = false
	SaveManager.armed = false
	SaveManager.pending_resume = null
	Field.reset()
	Field.forget_codex()
	Journal.reload()
	GameManager.restart_all()

## on = nothing happens unless you start it. off = plays like a normal day.
func calm(on: bool) -> void:
	Hazards.dev_god = on
	Hazards.dev_no_hazards = on
	Hazards.dev_freeze_clock = on
	no_breakdowns = on

## (Re)starts a test run. day counts from 1 in both modes.
func start(day := START_DAY, endless := false, skip := true) -> bool:
	if Transition.transitioning:
		return false
	enter()
	skip_morning = skip
	Field.reset()
	stock()
	GameManager.restart_all()
	if endless:
		GameManager.start_endless(GameManager.total_days + maxi(1, day))
	else:
		GameManager.current_sol = clampi(day, 1, GameManager.total_days)
		GameManager.begin_day()
	SaveManager.pending_resume = null
	Hazards.clear()
	Transition.change_scene(GAME, 0.4)
	return true

func stock() -> void:
	Field.test_belt = [Field.make_entry("item", "Hoe", PLENTY), Field.make_entry("seeds", ["MEND"], PLENTY), Field.make_entry("item", "Water Flask", PLENTY),
		Field.make_entry("item", "Fertilizer", PLENTY), Field.make_entry("item", "Patch Kit", PLENTY), Field.make_entry("item", "Speed Potion", PLENTY)]
	Field._morning = Field._now()   # a death goes back to this

func unlock_journal() -> void:
	Journal.write_all()
	for id in Journal._pages:
		Journal._pages[id]["read"] = true
		Journal._pages[id]["seen"] = Journal._text(id).length()
		Journal._grant_lesson(id, true)
	Journal._queue.clear()
	Journal._save()
	Journal.changed.emit()

# ------------------------------------------------------------------ world
## Called by game.gd instead of the morning sequence.
func quick_start(w: Node) -> void:
	w._rover_finished = true
	w._rover_setup_done = true
	w._rover_stable = true
	build_base(w)
	w.restore_player(Vector2(640, 330), false)
	apply_view()
	w.day_loop.skip_intro()
	GameManager.current_phase = GameManager.Phase.SURVIVE
	w.day_loop.start_timer()
	w.player.set_input_locked(false)

func _reactor(w: Node) -> BaseModule:
	for m in BaseManager.modules_in(w):
		if m.module_name == "Reactor":
			return m
	return null

func _receiver(m: BaseModule) -> WireReceiver:
	for c in m.get_children():
		if c is WireReceiver:
			return c
	return null

## Removes every cable and every machine except the reactor.
func clear_base(w: Node) -> void:
	w.player.current_wire = null
	for c in get_tree().get_nodes_in_group("wires"):
		c.get_parent().remove_child(c)
		c.queue_free()
	for m in BaseManager.modules_in(w):
		m.connected_wires.clear()
		for port in m.get_children():
			if port is WireReceiver:
				port.connected_wires.clear()
				port.connected_wire = null
			elif "spawned_wire" in port:
				port.spawned_wire = null
		if m.module_name != "Reactor":
			BaseManager.active_modules.erase(m)
			w.remove_child(m)
			m.queue_free()
	BaseManager.calculate_power()

func build_base(w: Node) -> void:
	BaseManager.begin_batch()
	clear_base(w)
	var reactor := _reactor(w)
	if BaseManager.outage:
		Hazards.resolve_outage()
	if reactor.is_broken:
		reactor.repair_module()
	var placed: Array[BaseModule] = []
	for spot in LAYOUT:
		var m := (load(ShopCatalog.by_id(spot[0]).scene_path) as PackedScene).instantiate() as BaseModule
		m.position = spot[1] - (m.get_node("CollisionShape2D") as Node2D).position
		w.add_child(m)
		placed.append(m)
	for c in CABLES:
		var from: BaseModule = reactor if c[0] < 0 else placed[c[0]]
		var to: BaseModule = reactor if c[2] < 0 else placed[c[2]]
		_receiver(to).restore_wire(from.get_node(c[1]).spawn_wire())
	BaseManager.reactor_energy = 100.0
	BaseManager.end_batch()

func teleport(pos: Vector2, outside: bool) -> void:
	var w := world()
	w.player.current_wire = null
	w._ignore_mars_trigger = true
	w._ignore_outside_trigger = true
	w.player.global_position = pos
	w.player.set_outside_mode(outside, w.mars_bounds_rect if outside else Rect2())
	w.wind_particles.active = outside
	w.wind_player.volume_db = w.wind_volume_db if outside else -60.0
	if outside and not w.wind_player.playing:
		w.wind_player.play()
	SceneDelay.timer(w, 0.3, false).timeout.connect(func() -> void:
		w._ignore_mars_trigger = false
		w._ignore_outside_trigger = false)

## Pushes zoom, noclip and HUD settings onto the current world (also after a day reload).
func apply_view() -> void:
	var w := world()
	var p := player()
	var layers: Array = [Field._layer, Polish._hud, Notify]
	if p != null:
		if not p.has_meta("dev_mask"):
			p.set_meta("dev_mask", p.collision_mask)
			p.set_meta("dev_zoom", p._cam_zoom)
		p.collision_mask = 0 if noclip else int(p.get_meta("dev_mask"))
		p._cam_zoom = p.get_meta("dev_zoom") * zoom
		layers.append_array([p._hud, w.day_loop])
	for l in layers:
		if is_instance_valid(l) and l is CanvasLayer:
			l.offset = Vector2(0, 20000) if hide_hud else Vector2.ZERO   # moved, not hidden: owners toggle `visible`
