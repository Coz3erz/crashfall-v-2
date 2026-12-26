extends Node
class_name Disasters
## SECONDARY disasters, run by Hazards. They can happen on their own, or (endless) stack on top of a PRIMARY
## hazard. Every one of them kills you if you ignore it, and every one has a way out:
##   Marsquake        3 shocks: machines break, cables pop, and you get thrown about unless you stand still.
##   Power Surge      5 s of flicker, then EVERY running machine fries and shocks whoever is near one.
##                    Unplug things, step away, or have an Arrestor / Reinforced Plate / Magnetic Cables.
##   Frost Front      warmth is gone in ~9 s unless you stand by a running heater (or are WARM).
##   Perchlorate Haze air is gone in ~9 s unless you stand by a running oxygen maker (BREATH / Filter Mask).
##   Hull Breach      a hole in the back wall empties the air until you weld it (hold E or SPACE). A pointer
##                    shows where. It never closes by itself.
##   Ion Static       running machines and held cables zap you, plugs jump out every second.
## The Dust Devil is no longer a disaster: it lives outside permanently (scripts/world/Outside.gd).

const KINDS := ["Marsquake", "Power Surge", "Frost Front", "Perchlorate Haze", "Hull Breach", "Ion Static"]
const TINT := {"Marsquake": Color(0.55, 0.3, 0.15, 0.10), "Frost Front": Color(0.55, 0.8, 1.0, 0.14),
	"Power Surge": Color(0.45, 0.9, 1.0, 0.0), "Perchlorate Haze": Color(0.85, 0.8, 0.25, 0.12),
	"Hull Breach": Color(1.0, 0.2, 0.15, 0.0), "Ion Static": Color(0.35, 0.55, 1.0, 0.07)}
const LEN := {"Marsquake": 8.0, "Frost Front": 25.0, "Power Surge": 5.0, "Perchlorate Haze": 25.0,
	"Hull Breach": 45.0, "Ion Static": 20.0}
const WELD_SECONDS := 2.5
const COLD_PER_SEC := 13.0
const HAZE_PER_SEC := 13.0
const LEAK_PER_SEC := 11.0
const SHELTER := 150.0           ## this close to a running heater / oxygen maker you're fine
const SHELTERED := 0.1           ## what still gets through there
const SURGE_REACH := 130.0
const SURGE_DAMAGE := 60.0       ## near a running machine when it blows
const SURGE_CABLE_DAMAGE := 90.0
const ION_REACH := 64.0
const ION_DAMAGE := 12.0
const ION_CABLE_DAMAGE := 18.0
const QUAKE_DAMAGE := 26.0       ## on your feet and moving
const QUAKE_BRACED := 8.0        ## standing still

var kind := ""
var left := 0.0
var standalone := true
var _tint: ColorRect
var _layer: CanvasLayer
var _over: Overlay
var _world_fx: WorldFx
var _breach: Breach
var _ion: IonScreen
var _pointer: LeakPointer
var _gen := 0
var _shocks := 0
var _pop_cd := 0.0
var _zap_cd := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_layer = CanvasLayer.new()
	_layer.layer = 18
	add_child(_layer)
	_tint = ColorRect.new()
	_tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tint.color = Color(0, 0, 0, 0)
	_layer.add_child(_tint)
	_over = Overlay.new()
	_over.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(_over)
	var top := CanvasLayer.new()
	top.layer = 28
	add_child(top)
	_pointer = LeakPointer.new()
	_pointer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	top.add_child(_pointer)

func active() -> bool:
	return kind != ""

## alone = false: stacked on a primary hazard. It then doesn't own the Hazards scheduler.
func start(k: String, alone := true) -> void:
	stop()
	kind = k
	standalone = alone
	left = LEN[k]
	_gen += 1
	_shocks = 0
	_pop_cd = 1.0
	_zap_cd = 1.0
	_over.kind = k
	if k == "Ion Static":
		_ion = IonScreen.new()
		_ion.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_layer.add_child(_ion)
	if k != "Marsquake" and k != "Hull Breach":
		_world_fx = WorldFx.new()
		_world_fx.kind = k
		get_tree().current_scene.add_child(_world_fx)
	_over.t = 0.0
	var c: Color = TINT[k]
	create_tween().tween_property(_tint, "color", c, 1.2).from(Color(c, 0.0))
	var H := Hazards
	var also := "" if alone else "And on top of that: "
	match k:
		"Marsquake":
			H._fx.toast(also + "Marsquake! Three shocks. Stand still when they hit.", H.ORANGE)
			GameAudio.sfx("quake", -2.0, 0.0, 0.0)
		"Frost Front":
			H._fx.toast(also + "Frost front! Get next to a running heater. Heat packs and Ember Peppers work too.", H.CYAN)
			GameAudio.sfx("frost", -3.0, 0.0, 0.0)
			var hit := 0
			for p in Field.plots:
				if not p["genes"].is_empty() and not p["genes"].has("WARM") and int(p.get("cover", 0)) <= 0 and int(p["stage"]) > 0 and randf() < 0.8:
					p["stage"] = int(p["stage"]) - 1
					hit += 1
			if hit > 0:
				Notify.push("FROST BIT THE GARDEN", "%d plant(s) got knocked back. Covers keep the cold off." % hit, "warn")
		"Power Surge":
			H._fx.toast(also + "Power surge in 5 seconds! Unplug what you can, drop the cable and get away from the machines.", H.RED)
			GameAudio.sfx("surge_build", -3.0, 0.0, 0.0)
		"Perchlorate Haze":
			H._fx.toast(also + "Perchlorate haze! Get next to a running oxygen maker. A Puffleaf or a mask works too.", H.AMBER)
			GameAudio.sfx("haze", -4.0, 0.0, 0.0)
		"Hull Breach":
			H._fx.toast(also + "HULL BREACH! The air is pouring out of the back wall. Follow the arrow and hold %s or SPACE to weld it." % InputSupport.label("interact"), H.RED)
			_open_breach()
		"Ion Static":
			H._fx.toast(also + "Ion static! Keep off the machines and don't hold a cable. Every plug is jumping out.", H.CYAN)
	if not alone:
		Journal.trigger("event:stack")

func stop() -> void:
	_gen += 1
	kind = ""
	left = 0.0
	if is_instance_valid(_breach) and not _breach.sealed:
		_breach.queue_free()   # a welded one stays on the wall for the rest of the day
	_breach = null
	if _pointer != null:
		_pointer.breach = null
	if is_instance_valid(_ion):
		_ion.ending = true
	_ion = null
	if _tint != null:
		_tint.color = Color(0, 0, 0, 0)
	if is_instance_valid(_world_fx):
		_world_fx.ending = true
	_world_fx = null
	if _over != null:
		_over.kind = ""
		_over.queue_redraw()

func _process(delta: float) -> void:
	if kind == "":
		return
	if GameManager.current_phase != GameManager.Phase.SURVIVE:
		stop()
		return
	left -= delta
	_over.t += delta
	_over.left = left
	_over.queue_redraw()
	var player := get_tree().get_first_node_in_group("player") as Node2D
	match kind:
		"Marsquake":
			Hazards.shake(1.6 + 1.0 * sin(left * 22.0))
			var due := int((LEN[kind] - left + 1.1) / 2.6)   # 1.5 s to brace, then one every 2.6 s
			if due > _shocks and _shocks < 3:
				_aftershock()
		"Frost Front":
			if Field.k_of("WARM") <= 0.0:
				BaseManager.temp_level = maxf(0.0, BaseManager.temp_level - COLD_PER_SEC * (SHELTERED if sheltered("Thermal Control") else 1.0) * delta)
			_tint.color.a = TINT[kind].a * (0.85 + 0.15 * sin(left * 2.0))
		"Perchlorate Haze":
			if Field.k_of("BREATH") <= 0.0 and Field.k_of("FILTER") <= 0.0:
				BaseManager.oxygen_level = maxf(0.0, BaseManager.oxygen_level - HAZE_PER_SEC * (SHELTERED if sheltered("Life Support") else 1.0) * delta)
		"Power Surge":
			var soft := GameSettings.reduce_flashing()
			_tint.color = Color(0.45, 0.9, 1.0, 0.08 if soft else (0.2 if fmod(left, 0.4) < 0.2 else 0.0))
			Hazards.shake(3.0 * (1.0 - left / LEN[kind]))
		"Hull Breach":
			if is_instance_valid(_breach) and not _breach.sealed:
				left = LEN[kind]   # it leaks until somebody welds it
				BaseManager.oxygen_level = maxf(0.0, BaseManager.oxygen_level - LEAK_PER_SEC * delta)
				_tint.color = Color(1.0, 0.15, 0.1, 0.05 + 0.03 * sin(_over.t * 5.0))
			else:
				left = minf(left, 0.0)
		"Ion Static":
			_pop_cd -= delta
			if _pop_cd <= 0.0:
				_pop_cd = 1.1
				_rip_cable()
			_zap_cd = maxf(0.0, _zap_cd - delta)
			if player != null and _zap_cd <= 0.0:
				var held: bool = "current_wire" in player and player.current_wire != null
				if held or near_live(ION_REACH):
					_zap_cd = 0.9
					GameAudio.sfx("zap", -4.0, 0.15, 0.0)
					Hazards._damage(ION_CABLE_DAMAGE if held else ION_DAMAGE, "ZAPPED BY ION STATIC")
	if left <= 0.0:
		_end()

func _end() -> void:
	var k := kind
	var alone := standalone
	match k:
		"Marsquake":
			Field.scatter(["Scrap Metal", "Regolith", "Iron Nodule", "Scrap Metal"], randi_range(3, 5), 0.15)
		"Frost Front":
			Field.scatter(["Ice Shard"], randi_range(3, 4))
		"Power Surge":
			_surge_hit()
		"Hull Breach":
			if is_instance_valid(_breach) and _breach.sealed:
				Notify.push("BREACH SEALED", "The weld holds. Air stops leaking.", "good")
	stop()
	if alone:
		Hazards._finish(k)
	else:
		EventBus.hazard_ended.emit(k)

# ---------------------------------------------------------------- effects
## Machines with power in them right now (these are what bites in a surge or static).
static func live_machines() -> Array:
	return BaseManager.active_modules.filter(func(m) -> bool:
		return is_instance_valid(m) and m.is_powered and not m.is_broken and not m.is_constructing and not m.module_name in BaseManager.FURNITURE and m.module_name != "Solar Panel")

func near_live(reach: float) -> bool:
	var p := get_tree().get_first_node_in_group("player") as Node2D
	if p == null or p.is_outside:
		return false
	return live_machines().any(func(m) -> bool: return m.edge_distance(p.global_position) <= reach)

## Standing next to a running heater / oxygen maker.
func sheltered(id: String) -> bool:
	var p := get_tree().get_first_node_in_group("player") as Node2D
	if p == null or p.is_outside:
		return false
	return live_machines().any(func(m) -> bool: return m.module_name == id and m.edge_distance(p.global_position) <= SHELTER)

func _candidates(powered_only: bool) -> Array:
	var out: Array = []
	for m in BaseManager.active_modules:
		if not is_instance_valid(m) or m.is_broken or m.is_constructing:
			continue
		if m.module_name == "Reactor" or m.module_name == "Solar Panel" or m.has_meta("magnetic") or m.has_meta("shielded"):
			continue
		if powered_only and (not m.is_powered or m.module_name in BaseManager.FURNITURE):
			continue
		out.append(m)
	return out

func _aftershock() -> void:
	_shocks += 1
	Hazards.shake(30.0)
	GameAudio.sfx("quake_hit", -1.0, 0.1, 0.0)
	var c := _candidates(false)
	c.shuffle()
	var lost: Array = []
	for i in mini(c.size(), 2 if _shocks == 1 else 1):
		BaseManager.break_module_with_fx(c[i], true)
		lost.append(c[i].module_name)
	if not lost.is_empty():
		Notify.push("QUAKE DAMAGE", "%s shook apart." % " and ".join(lost), "danger")
	var p := get_tree().get_first_node_in_group("player") as Node2D
	var braced: bool = p == null or (p.velocity as Vector2).length() < 40.0
	Hazards._damage(QUAKE_BRACED if braced else QUAKE_DAMAGE, "CRUSHED IN A MARSQUAKE")
	if not braced:
		Hazards.slow_left = maxf(Hazards.slow_left, 1.5)   # thrown off your feet
	if _shocks == 1:
		Field.loosen(150.0)
	for i in 2:
		_rip_cable()
	BaseManager.calculate_power()

func _surge_hit() -> void:
	if int(Field.get("arrestor_charges")) > 0:
		Field.set("arrestor_charges", int(Field.get("arrestor_charges")) - 1)
		Notify.push("THE ARRESTOR ATE THE SURGE", "Nothing fried. It's spent now.", "good")
		GameAudio.sfx("breaker_zap", -4.0)
		Hazards.shake(6.0)
		return
	GameAudio.sfx("surge_hit", 0.0, 0.0, 0.0)
	var near := near_live(SURGE_REACH)   # before the machines go dark
	var fried: Array = []
	for m in _candidates(true):
		get_tree().call_group("player", "sparks", m.get_center(), Color(0.9, 2.4, 3.2, 1.0), 22, 340.0)
		BaseManager.break_module_with_fx(m, true)
		fried.append(m.module_name)
	if fried.is_empty():
		Notify.push("POWER SURGE", "Nothing was running, so nothing fried.", "danger")
	else:
		Notify.push("THE SURGE FRIED %d MACHINE%s" % [fried.size(), "" if fried.size() == 1 else "S"], ", ".join(fried), "danger")
	Hazards._fx.hurt.color = Color(0.75, 0.95, 1.0, 0.35 if GameSettings.reduce_flashing() else 0.8)
	Hazards.shake(28.0)
	for p in get_tree().get_nodes_in_group("player"):
		if "current_wire" in p and p.current_wire != null:
			Hazards._damage(SURGE_CABLE_DAMAGE, "ELECTROCUTED BY A POWER SURGE")
		elif near:
			Hazards._damage(SURGE_DAMAGE, "ELECTROCUTED BY A POWER SURGE")
	BaseManager.calculate_power()

func _rip_cable() -> void:
	var pool: Array = []
	for w in get_tree().get_nodes_in_group("wires"):
		if is_instance_valid(w) and w.is_plugged and not Hazards._magnetic(w):
			pool.append(w)
	if pool.is_empty():
		return
	var w: Node = pool[randi() % pool.size()]
	if is_instance_valid(w.plugged_receiver) and w.plugged_receiver.has_method("remove_wire"):
		w.plugged_receiver.remove_wire(w)
	elif w.has_method("disconnect_wire"):
		w.disconnect_wire(w.hand_pos)
	GameAudio.sfx("cable_pop", -5.0, 0.15, 0.0)
	BaseManager.calculate_power()

## Always on the back wall, on a bare bit of it: nothing hung there and nothing built in front (BaseRoom).
func _open_breach() -> void:
	var world := get_tree().current_scene
	if world == null:
		return
	var spots := BaseRoom.free_wall(get_tree())
	if spots.is_empty():   # the wall is full of old patches
		for q in get_tree().get_nodes_in_group("breach_patch"):
			q.remove_from_group("breach_patch")
			q.queue_free()
		spots = BaseRoom.free_wall(get_tree())
	if spots.is_empty():
		return
	_breach = Breach.new()
	world.add_child(_breach)
	_breach.global_position = spots.pick_random().snapped(Vector2(4, 4))
	_pointer.breach = _breach
	Hazards.shake(18.0)
	GameAudio.sfx("breach_open", -1.0, 0.0, 0.0)

# ---------------------------------------------------------------- hull breach
## A hole in the back wall. The node sits at the foot of the wall; the sprite hangs above it.
class Breach extends Node2D:
	const SPRITE := preload("res://sprites/hazards/breach.png")   ## 0-3 air gushing out, 4 half welded, 5 welded shut
	const REACH := 120.0
	var sealed := false
	var weld := 0.0
	var _t := 0.0
	var _near := false
	var _hiss: AudioStreamPlayer2D
	var _spark := 0.0

	func _ready() -> void:
		z_index = 1
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		add_to_group("hull_breach")
		add_to_group("breach_patch")
		_hiss = AudioStreamPlayer2D.new()
		_hiss.bus = &"SFX"
		_hiss.stream = GameAudio.looped("air_leak")
		_hiss.max_distance = 2400.0
		_hiss.volume_db = 2.0
		add_child(_hiss)
		if _hiss.stream != null:
			_hiss.play()

	## The hole itself.
	func hole() -> Vector2:
		return global_position + Vector2(0, -70)

	func _process(d: float) -> void:
		if sealed:
			return
		_t += d
		var p := get_tree().get_first_node_in_group("player") as Node2D
		var dd: float = p.global_position.distance_to(global_position + Vector2(0, 30)) if p != null and not p.is_outside else INF
		_near = dd < REACH and not p.is_build_mode and Field.claim(self, dd - 60.0)   # a leak beats whatever stands next to it
		if _near and (Input.is_action_pressed("interact") or Input.is_physical_key_pressed(KEY_SPACE)):
			weld += d
			_spark -= d
			if _spark <= 0.0:
				_spark = 0.24
				GameAudio.sfx("weld", -5.0, 0.12, 0.0)
				var at := hole() + Vector2(-40.0 + 80.0 * weld / Disasters.WELD_SECONDS, [-28.0, 28.0].pick_random())
				p.sparks(at, Color(2.2, 1.5, 0.6, 1.0), 10)
			if weld >= Disasters.WELD_SECONDS:
				sealed = true
				_near = false
				remove_from_group("hull_breach")
				_hiss.stop()
				GameAudio.sfx("weld_done", -2.0)
				Hazards.shake(6.0)
		else:
			weld = maxf(0.0, weld - d * 0.5)
		queue_redraw()

	func _draw() -> void:
		var f := 5 if sealed else (4 if weld > Disasters.WELD_SECONDS * 0.5 else int(_t * 10.0) % 4)
		draw_texture_rect_region(SPRITE, Rect2(-64, -118, 128, 160), Rect2(f * 32, 0, 32, 40))
		if sealed:
			return
		if _near:
			PixelKit.plate(self, Vector2(0, -156), "HOLD %s / SPACE  WELD" % InputSupport.label("interact").to_upper(), Color(1.0, 0.6, 0.4), 12)
		if weld > 0.0:
			PixelKit.bar(self, Vector2(0, -176), 96.0, weld / Disasters.WELD_SECONDS, Color(1.0, 0.8, 0.35))

## Arrow to the leak: hangs over the hole when it's on screen, slides along the screen edge when it isn't.
## From outside it points at the airlock.
class LeakPointer extends Control:
	var breach: Breach = null
	var _t := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(d: float) -> void:
		_t += d
		queue_redraw()

	func _draw() -> void:
		if not is_instance_valid(breach) or breach.sealed or breach._near:
			return   # nothing to find, or you found it
		var p := get_tree().get_first_node_in_group("player") as Node2D
		if p == null:
			return
		var out: bool = p.is_outside
		var at: Vector2 = get_viewport().get_canvas_transform() * (Field.garden_origin if out else breach.hole())
		var room := Rect2(Vector2(240, 130), size - Vector2(650, 330))   # clear of the gauges, the clock and the message cards
		var col := Color(1.0, 0.42, 0.32) if fmod(_t, 0.5) < 0.3 else Color(1.0, 0.86, 0.5)
		var text := "LEAK INSIDE" if out else "AIR LEAK"
		if Rect2(Vector2(70, 110), size - Vector2(140, 310)).has_point(at):
			var tip := at + Vector2(0, -52.0 - (8.0 if fmod(_t, 0.6) < 0.3 else 0.0))
			_arrow(tip, Vector2.DOWN, col)
			PixelKit.plate(self, tip + Vector2(0, -60), text, col)
			return
		var mid := size * 0.5
		var dir := (at - mid).normalized()
		var edge := at.clamp(room.position, room.end)
		_arrow(edge + dir * (8.0 if fmod(_t, 0.6) < 0.3 else 0.0), dir, col)
		PixelKit.plate(self, edge - dir * 52.0 + Vector2(0, -12), text, col)

	## A 13-cell arrow head on the 4 px grid, turned to face `dir`.
	func _arrow(tip: Vector2, dir: Vector2, col: Color) -> void:
		var side := dir.orthogonal()
		var c := (tip - dir * 16.0).snapped(Vector2(4, 4))
		for pass_n in 2:
			for y in range(-8, 9):
				for x in range(-8, 9):
					var q := Vector2(x, y)
					var along := q.dot(dir) + 4.0        # 0 = back, 9 = tip
					var wide := absf(q.dot(side))
					var grow := 1.3 if pass_n == 0 else 0.0
					if along >= -grow and along <= 9.0 + grow and wide <= (9.0 - along) * 0.75 + grow:
						draw_rect(Rect2(c + q * 4.0, Vector2(4, 4)), Color(0.06, 0.03, 0.05) if pass_n == 0 else col)

# ---------------------------------------------------------------- screen overlay (pixel art, 4 px grid)
class Overlay extends Control:
	var kind := ""
	var t := 0.0
	var left := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _h(i: int, salt: int) -> float:
		return fposmod(sin(float(i) * 12.9898 + float(salt) * 78.233) * 43758.5453, 1.0)

	func _px(x: float, y: float, s: float, c: Color) -> void:
		draw_rect(Rect2(Vector2(x, y).snapped(Vector2(4, 4)), Vector2(s, s)), c)

	func _draw() -> void:
		if kind == "":
			return
		var sz := size
		match kind:
			"Marsquake":
				# dust and grit shaken from the ceiling
				for i in 70:
					var sp := 120.0 + _h(i, 1) * 200.0
					var y := fmod(_h(i, 2) * sz.y + t * sp, sz.y + 40.0) - 20.0
					var c := Color(0.62, 0.4, 0.24, 0.7) if i % 3 else Color(0.85, 0.62, 0.4, 0.8)
					_px(_h(i, 3) * sz.x, y, 4.0 if i % 4 else 8.0, c)
				# cracks creeping in from the corners
				var k := clampf(t / 1.5, 0.0, 1.0)
				for corner in 4:
					var o := Vector2(0 if corner % 2 == 0 else sz.x, 0 if corner < 2 else sz.y)
					var dir := Vector2(1 if corner % 2 == 0 else -1, 1 if corner < 2 else -1)
					var p := o
					for j in int(10 * k):
						p += Vector2(dir.x * (8 + _h(j + corner * 20, 4) * 12), dir.y * (4 + _h(j + corner * 20, 5) * 12))
						_px(p.x, p.y, 4.0, Color(0.05, 0.04, 0.03, 0.85))
			"Power Surge":
				# arcs crackling along the screen edges, faster as it builds
				var flick := 0.5 + 0.5 * sin(t * 40.0)
				for e in 4:
					var n := 22
					var prev := Vector2.ZERO
					for i in n:
						var u := float(i) / (n - 1)
						var jit := (_h(i + int(t * 18.0) * 31, e) - 0.5) * 28.0
						var p := Vector2(u * sz.x, 10 + jit) if e == 0 else (Vector2(u * sz.x, sz.y - 10 + jit) if e == 1 else (Vector2(10 + jit, u * sz.y) if e == 2 else Vector2(sz.x - 10 + jit, u * sz.y)))
						if i > 0:
							draw_line(prev, p, Color(0.55, 0.95, 1.0, 0.75 * flick), 3.0)
							draw_line(prev, p, Color(1, 1, 1, 0.9 * flick), 1.0)
						prev = p
			"Frost Front":
				# ice crystals growing in from the corners
				var g := clampf(t / 6.0, 0.15, 1.0)
				for i in 90:
					var corner := i % 4
					var d := _h(i, 7) * 260.0 * g
					var a := _h(i, 8) * PI * 0.5
					var o := Vector2(0 if corner % 2 == 0 else sz.x, 0 if corner < 2 else sz.y)
					var dir := Vector2(cos(a) * (1 if corner % 2 == 0 else -1), sin(a) * (1 if corner < 2 else -1))
					var p := o + dir * d
					var c := Color(0.85, 0.95, 1.0, 0.55 * (1.0 - d / 300.0)) if i % 3 else Color(0.5, 0.75, 1.0, 0.5)
					_px(p.x, p.y, 8.0 if d < 80.0 else 4.0, c)
				for i in 30:
					var y := fmod(_h(i, 9) * sz.y + t * 40.0, sz.y)
					var x := _h(i, 10) * sz.x + sin(t + i) * 20.0
					_px(x, y, 4.0, Color(1, 1, 1, 0.6))

# ---------------------------------------------------------------- out in the world: haze, and what is safe or deadly to stand by
class WorldFx extends Node2D:
	var kind := ""
	var t := 0.0
	var fade := 0.0
	var ending := false

	func _ready() -> void:
		z_index = 70
		if kind == "Perchlorate Haze":
			for i in 3:
				add_child(HazeLayer.make(i))

	func _process(d: float) -> void:
		t += d
		fade = move_toward(fade, 0.0 if ending else 1.0, d)
		modulate.a = fade
		if ending and fade <= 0.0:
			queue_free()
		queue_redraw()

	func _draw() -> void:
		match kind:
			"Power Surge":
				for m in Disasters.live_machines():
					_zone(m, Disasters.SURGE_REACH, Color(1.0, 0.35, 0.3) if fmod(t, 0.3) < 0.18 else Color(1.0, 0.8, 0.35))
			"Ion Static":
				for m in Disasters.live_machines():
					_zone(m, Disasters.ION_REACH, Color(0.45, 0.6, 1.0))
			"Frost Front":
				_shelter("Thermal Control", "WARM HERE", Color(1.0, 0.7, 0.35))
			"Perchlorate Haze":
				_shelter("Life Support", "CLEAN AIR", Color(0.5, 0.95, 1.0))

	func _shelter(id: String, text: String, col: Color) -> void:
		for m in Disasters.live_machines():
			if m.module_name == id:
				_zone(m, Disasters.SHELTER, col)
				var f: Rect2 = m.get_footprint()
				PixelKit.plate(self, Vector2(f.get_center().x, f.position.y - 40.0), text, col)

	## Dashes crawling round a machine at the distance that counts.
	func _zone(m: BaseModule, reach: float, col: Color) -> void:
		var r := m.get_footprint().grow(reach)
		var room := BaseRoom.rect(get_tree())
		if room.size != Vector2.ZERO:
			r = r.intersection(room)
		var per := (r.size.x + r.size.y) * 2.0
		var s := fmod(t * 60.0, 40.0)
		while s < per:
			var at := Vector2.ZERO
			var flat := true
			if s < r.size.x:
				at = r.position + Vector2(s, 0)
			elif s < r.size.x + r.size.y:
				at = Vector2(r.end.x, r.position.y + s - r.size.x)
				flat = false
			elif s < r.size.x * 2.0 + r.size.y:
				at = Vector2(r.end.x - (s - r.size.x - r.size.y), r.end.y)
			else:
				at = Vector2(r.position.x, r.end.y - (s - r.size.x * 2.0 - r.size.y))
				flat = false
			draw_rect(Rect2(at.snapped(Vector2(4, 4)), Vector2(16, 4) if flat else Vector2(4, 16)), Color(col, 0.75))
			s += 40.0

## One sheet of haze. Three of them lie over each other: low fog on the ground (behind you), the main banks, and
## thin fast scud on top, each with its own cloud shapes, height, colour and wind. The shapes are cut out of a noise
## field at world coordinates, so they stay put when you walk and never line up in rows.
class HazeLayer extends Node2D:
	const NOISE := preload("res://sprites/fx/haze_noise.png")
	const SHADER := """
shader_type canvas_item;
uniform sampler2D noise : filter_nearest, repeat_enable;
uniform int layer = 0;
uniform vec2 wind = vec2(20.0, 0.0);
uniform vec3 dark : source_color;
uniform vec3 mid : source_color;
uniform vec3 light : source_color;
uniform float cut = 0.5;
uniform float alpha = 0.3;
varying vec2 wp;
void vertex(){ wp = VERTEX; }
float at(vec2 q){
	vec3 n = texture(noise, (q + 0.5) / 512.0).rgb;
	return layer == 0 ? n.r : layer == 1 ? n.g : n.b;
}
void fragment(){
	vec2 q = floor(wp / 4.0) - floor(wind * TIME / 4.0);
	float d = at(q);
	float up = at(q - vec2(1.0, 3.0));
	float down = at(q + vec2(1.0, 4.0));
	if (d < cut) discard;
	vec3 c = mid;
	float a = alpha;
	if (up < cut) { c = light; a *= 1.35; }               // lit upper edge
	else if (down < cut) { c = dark; a *= 0.8; }          // shaded underside, thinner
	else if (d > cut + 0.2) { c = mix(mid, light, 0.45); a *= 1.2; }   // thick middle
	COLOR = vec4(c, a) * COLOR;
}"""
	## [z, wind, coverage cut, alpha, dark, mid, light]
	const SET := [
		[1, Vector2(9, 2), 0.4, 0.2, Color("5e5a20"), Color("857c2c"), Color("a39a3e")],
		[70, Vector2(24, -3), 0.56, 0.24, Color("847a28"), Color("b8ac42"), Color("dcd270")],
		[72, Vector2(52, 5), 0.72, 0.2, Color("a89c3c"), Color("d2c65c"), Color("f2eb9a")]]
	static var _shader: Shader

	static func make(i: int) -> HazeLayer:
		if _shader == null:
			_shader = Shader.new()
			_shader.code = SHADER
		var h := HazeLayer.new()
		var s: Array = SET[i]
		var m := ShaderMaterial.new()
		m.shader = _shader
		m.set_shader_parameter("noise", NOISE)
		m.set_shader_parameter("layer", i)
		m.set_shader_parameter("wind", s[1])
		m.set_shader_parameter("cut", s[2])
		m.set_shader_parameter("alpha", s[3])
		m.set_shader_parameter("dark", s[4])
		m.set_shader_parameter("mid", s[5])
		m.set_shader_parameter("light", s[6])
		h.material = m
		h.z_as_relative = false
		h.z_index = s[0]
		return h

	func _process(_d: float) -> void:
		queue_redraw()

	func _draw() -> void:
		draw_rect((get_canvas_transform().affine_inverse() * get_viewport_rect()).grow(16.0), Color.WHITE)

## Lightning over the whole screen, whatever you're looking at. One sheet of 4 px cells the size of the view; every
## discharge starts at an edge and is grown cell by cell across it, never the same twice:
##   a live tip charges one free neighbour, leaning along its own heading and shying away from crowded cells;
##   now and then a tip splits and side branches starve; when a leader is done its whole channel flashes back;
##   then cells cool, and the ones with the fewest hot neighbours go out first.
class IonScreen extends Control:
	const SHADER := """
shader_type canvas_item;
uniform float power = 1.0;
uniform float flash = 0.0;
float r(vec2 p){ p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
void fragment(){
	vec2 px = TEXTURE_PIXEL_SIZE;
	float h = texture(TEXTURE, UV).r;
	float a = max(max(texture(TEXTURE, UV + vec2(px.x, 0.0)).r, texture(TEXTURE, UV - vec2(px.x, 0.0)).r), max(texture(TEXTURE, UV + vec2(0.0, px.y)).r, texture(TEXTURE, UV - vec2(0.0, px.y)).r));
	float b = max(max(texture(TEXTURE, UV + px * 2.0).r, texture(TEXTURE, UV - px * 2.0).r), max(texture(TEXTURE, UV + vec2(2.0, -2.0) * px).r, texture(TEXTURE, UV + vec2(-2.0, 2.0) * px).r));
	vec2 cell = floor(UV / px);
	float tick = floor(TIME * 12.0);
	vec4 c = vec4(0.3, 0.42, 1.0, (0.07 + flash * 0.3) * power);                     // the whole view turns blue
	if (r(cell + tick * 7.13) > 0.9965) c = vec4(0.62, 0.75, 1.0, 0.75 * power);     // static, everywhere
	if (b > 0.3) c = vec4(0.36, 0.34, 0.95, 0.24);
	if (a > 0.3) c = vec4(0.42, 0.5, 1.0, 0.5);
	if (h > 0.14) c = vec4(h > 0.72 ? vec3(1.0) : h > 0.42 ? vec3(0.72, 0.88, 1.0) : vec3(0.42, 0.56, 1.0), 1.0);
	COLOR = c;
}"""
	var ending := false
	var _grid := Vector2i(320, 180)
	var _img: Image
	var _tex: ImageTexture
	var _mat := ShaderMaterial.new()
	var _heat := {}          ## Vector2i -> 0..1
	var _tips: Array = []    ## [cell, heading, life, leader's channel or null]
	var _next := 0.0
	var _clock := 0.0
	var _flash := 0.0
	var _power := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_mat.shader = Shader.new()
		_mat.shader.code = SHADER
		material = _mat
		_grid = Vector2i((get_viewport_rect().size / 4.0).ceil())
		_img = Image.create_empty(_grid.x, _grid.y, false, Image.FORMAT_R8)
		_tex = ImageTexture.create_from_image(_img)

	## A new leader from a random edge, aimed roughly at the far side.
	func _strike() -> void:
		var g := Vector2(_grid)
		var from: Vector2 = [Vector2(randf() * g.x, 1), Vector2(randf() * g.x, g.y - 2), Vector2(1, randf() * g.y), Vector2(g.x - 2, randf() * g.y)][randi() % 4]
		var to := g - from + Vector2(randf_range(-0.35, 0.35) * g.x, randf_range(-0.35, 0.35) * g.y)
		_tips.append([Vector2i(from), (to - from).angle(), int(from.distance_to(to) * randf_range(0.8, 1.2)), []])

	func _crowd(c: Vector2i) -> int:
		var n := 0
		for y in range(-1, 2):
			for x in range(-1, 2):
				n += int((x != 0 or y != 0) and _heat.has(c + Vector2i(x, y)))
		return n

	func _grow() -> void:
		var area := Rect2i(Vector2i.ZERO, _grid)
		for tip in _tips.duplicate():
			var best := Vector2i.ZERO
			var score := -INF
			for y in range(-1, 2):
				for x in range(-1, 2):
					var c: Vector2i = tip[0] + Vector2i(x, y)
					if (x == 0 and y == 0) or _heat.has(c) or not area.has_point(c):
						continue
					var v := cos(Vector2(x, y).angle() - tip[1]) * 1.1 + randf() * 1.5 - 0.45 * _crowd(c)
					if v > score:
						score = v
						best = Vector2i(x, y)
			tip[2] -= 1
			var leader: bool = tip[3] != null
			if best == Vector2i.ZERO or tip[2] <= 0:
				_tips.erase(tip)
				if leader:
					for c in tip[3]:
						_heat[c] = 1.0
					_flash = 0.35 if GameSettings.reduce_flashing() else 1.0
					GameAudio.sfx("ion_crack", -9.0, 0.25, 0.12)
				continue
			tip[0] += best
			tip[1] += randfn(0.0, 0.16)   # the heading wanders
			_heat[tip[0]] = 0.7 if leader else 0.45
			if leader:
				tip[3].append(tip[0])
			if randf() < (0.07 if leader else 0.04):
				_tips.append([tip[0], tip[1] + [-1.0, 1.0].pick_random() * randf_range(0.5, 1.2), randi_range(8, 44) if leader else int(tip[2] * 0.5), null])   # a branch of a branch is always shorter, so they die out

	func _process(d: float) -> void:
		_power = move_toward(_power, 0.0 if ending else 1.0, d * 1.5)
		_flash = maxf(0.0, _flash - d * 5.0)
		_next -= d
		if _next <= 0.0 and not ending:
			_next = randf_range(0.12, 0.5)
			_strike()
		_clock += d
		if _clock >= 0.016:
			_clock = 0.0
			for i in 16:
				if not _tips.is_empty():
					_grow()
			for c in _heat.keys():
				_heat[c] -= randf_range(0.02, 0.07) + (0.05 if _heat[c] < 0.4 else 0.0)
				if _heat[c] <= 0.05:
					_heat.erase(c)
			_img.fill(Color.BLACK)
			for c in _heat:
				_img.set_pixelv(c, Color(_heat[c], 0, 0))
			_tex.update(_img)
		_mat.set_shader_parameter("power", _power)
		_mat.set_shader_parameter("flash", _flash)
		queue_redraw()
		if ending:
			_tips.clear()
		if ending and _power <= 0.0:
			queue_free()

	func _draw() -> void:
		draw_texture_rect(_tex, Rect2(Vector2.ZERO, Vector2(_grid) * 4.0), false)
