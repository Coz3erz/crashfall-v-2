extends Node
class_name Disasters
## SECONDARY disasters, run by Hazards. They can happen on their own, or stack on top of a PRIMARY
## hazard (dust storm, solar flare, meteors, outage) from day 3: "when it rains, it pours".
##   Marsquake        3 aftershocks: one machine breaks, cables pop loose, the soil loosens (tillable).
##   Power Surge      3.5 s of flicker, then reactor -35% and 1-2 running machines fry.
##                    Magnetic / "shielded" (Reinforced Plate, Surge Arrestor) machines are spared.
##   Frost Front      warmth drains hard (WARM resists), frost sets crops back, leaves ice.
##   Perchlorate Haze toxic dust: air drains (BREATH / Filter Mask resist), crops may sour.
##   Hull Breach      a crack opens in the floor and vents air until you weld it (hold E or SPACE).
##   Ion Static       holding a cable hurts; unlocked cables pop out every few seconds.
## The Dust Devil is no longer a disaster: it lives outside permanently (scripts/world/Outside.gd).

const KINDS := ["Marsquake", "Power Surge", "Frost Front", "Perchlorate Haze", "Hull Breach", "Ion Static"]
const TINT := {"Marsquake": Color(0.55, 0.3, 0.15, 0.10), "Frost Front": Color(0.55, 0.8, 1.0, 0.14),
	"Power Surge": Color(0.45, 0.9, 1.0, 0.0), "Perchlorate Haze": Color(0.85, 0.8, 0.25, 0.12),
	"Hull Breach": Color(1.0, 0.2, 0.15, 0.0), "Ion Static": Color(0.35, 0.55, 1.0, 0.07)}
const LEN := {"Marsquake": 8.0, "Frost Front": 25.0, "Power Surge": 3.5, "Perchlorate Haze": 25.0,
	"Hull Breach": 45.0, "Ion Static": 20.0}
const WELD_SECONDS := 2.5

var kind := ""
var left := 0.0
var standalone := true
var _tint: ColorRect
var _layer: CanvasLayer
var _over: Overlay
var _world_fx: WorldFx
var _breach: Breach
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
	_pop_cd = 4.0
	_zap_cd = 0.0
	_over.kind = k
	if k == "Perchlorate Haze" or k == "Ion Static":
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
			H._fx.toast(also + "Marsquake! More shocks are coming. Hold on.", H.ORANGE)
			_aftershock()
		"Frost Front":
			H._fx.toast(also + "Frost front! Warmth is draining fast. Heat packs and Ember Peppers help.", H.CYAN)
			var hit := 0
			for p in Field.plots:
				if not p["genes"].is_empty() and not p["genes"].has("WARM") and int(p.get("cover", 0)) <= 0 and int(p["stage"]) > 0 and randf() < 0.4:
					p["stage"] = int(p["stage"]) - 1
					hit += 1
			if hit > 0:
				Notify.push("FROST BIT THE GARDEN", "%d plant(s) got knocked back. Covers keep the cold off." % hit, "warn")
		"Power Surge":
			H._fx.toast(also + "Grid instability! Surge in 3 seconds. Drop any cable you're holding!", H.RED)
		"Perchlorate Haze":
			H._fx.toast(also + "Perchlorate haze! Toxic dust is clogging the air. A Puffleaf or a mask helps.", H.AMBER)
		"Hull Breach":
			H._fx.toast(also + "HULL BREACH! Air is venting. Find the crack and hold %s or SPACE to weld it." % InputSupport.label("interact"), H.RED)
			_open_breach()
		"Ion Static":
			H._fx.toast(also + "Ion static! Don't hold cables. Loose plugs will jump out.", H.CYAN)
	if not alone:
		Journal.trigger("event:stack")

func stop() -> void:
	_gen += 1
	kind = ""
	left = 0.0
	if is_instance_valid(_breach):
		_breach.queue_free()
	_breach = null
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
			Hazards.shake(0.6 + 0.4 * sin(left * 22.0))
			var due := int((LEN[kind] - left) / 2.6)
			if due > _shocks and _shocks < 3:
				_aftershock()
		"Frost Front":
			if Field.k_of("WARM") <= 0.0:
				BaseManager.temp_level = maxf(0.0, BaseManager.temp_level - 2.6 * delta)
			_tint.color.a = TINT[kind].a * (0.85 + 0.15 * sin(left * 2.0))
		"Perchlorate Haze":
			if Field.k_of("BREATH") <= 0.0 and Field.k_of("FILTER") <= 0.0:
				BaseManager.oxygen_level = maxf(0.0, BaseManager.oxygen_level - 2.0 * delta)
		"Power Surge":
			_tint.color = Color(0.45, 0.9, 1.0, 0.18 if fmod(left, 0.4) < 0.2 else 0.0)
		"Hull Breach":
			if is_instance_valid(_breach) and not _breach.sealed:
				BaseManager.oxygen_level = maxf(0.0, BaseManager.oxygen_level - 2.4 * delta)
				_tint.color = Color(1.0, 0.15, 0.1, 0.03 + 0.02 * sin(left * 5.0))
			else:
				left = minf(left, 0.0)
		"Ion Static":
			_pop_cd -= delta
			if _pop_cd <= 0.0:
				_pop_cd = 4.0
				_rip_cable()
			_zap_cd = maxf(0.0, _zap_cd - delta)
			if player != null and "current_wire" in player and player.current_wire != null and _zap_cd <= 0.0:
				_zap_cd = 0.8
				Hazards._damage(3.0, "ZAPPED BY ION STATIC")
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
			else:
				Notify.push("THE BREACH SEALED ITSELF", "Frost plugged the crack, but a lot of air got out.", "warn")
	stop()
	if alone:
		Hazards._finish(k)
	else:
		EventBus.hazard_ended.emit(k)

# ---------------------------------------------------------------- effects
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
	Hazards.shake(22.0 if _shocks == 1 else 14.0)
	GameAudio.sfx("meteor_impact", -8.0, 0.15, 0.0)
	if _shocks == 1:
		var c := _candidates(false)
		if not c.is_empty():
			var m: BaseModule = c[randi() % c.size()]
			BaseManager.break_module_with_fx(m, true)
			Notify.push("QUAKE DAMAGE", "%s shook itself apart." % m.module_name, "danger")
		Hazards._damage(6.0, "CRUSHED IN A MARSQUAKE")
		if Field.has_method("loosen"):
			Field.call("loosen", 150.0)
	else:
		_rip_cable()
	BaseManager.calculate_power()

func _surge_hit() -> void:
	if int(Field.get("arrestor_charges")) > 0:
		Field.set("arrestor_charges", int(Field.get("arrestor_charges")) - 1)
		Notify.push("THE ARRESTOR ATE THE SURGE", "Nothing fried. It's spent now.", "good")
		Hazards.shake(6.0)
		return
	var c := _candidates(true)
	c.shuffle()
	var fried: Array = []
	for i in mini(c.size(), 3):
		var m: BaseModule = c[i]
		BaseManager.break_module_with_fx(m, true)
		fried.append(m.module_name)
	if fried.is_empty():
		Notify.push("POWER SURGE", "Nothing was running, so nothing fried.", "danger")
	else:
		Notify.push("SURGE FRIED " + " + ".join(fried).to_upper(), "Magnetic or shielded machines were spared.", "danger")
	for p in get_tree().get_nodes_in_group("player"):
		if "current_wire" in p and p.current_wire != null:
			Hazards._damage(14.0, "ELECTROCUTED BY A POWER SURGE")
	Hazards.shake(12.0)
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
	GameAudio.sfx("ui_move", -6.0, 0.2, 0.0)
	BaseManager.calculate_power()

func _open_breach() -> void:
	var world := get_tree().current_scene
	if world == null:
		return
	var at := Vector2(560, 380)
	var r := world.get_node_or_null("Reactor") as Node2D
	if r != null:
		at = r.global_position
	var mods := BaseManager.active_modules.filter(func(m): return is_instance_valid(m) and m.module_name != "Solar Panel")
	if not mods.is_empty():
		var m: BaseModule = mods.pick_random()
		at = m.get_center() + Vector2.from_angle(randf() * TAU) * randf_range(70.0, 110.0)
	_breach = Breach.new()
	world.add_child(_breach)
	_breach.global_position = at

# ---------------------------------------------------------------- hull breach crack
class Breach extends Node2D:
	var sealed := false
	var weld := 0.0
	var _t := 0.0
	var _near := false
	var _cracks: Array = []

	func _ready() -> void:
		z_index = 1
		add_to_group("hull_breach")
		var r := RandomNumberGenerator.new()
		r.randomize()
		for i in 5:
			var p := Vector2.ZERO
			var pts := PackedVector2Array([p])
			var a := TAU * i / 5.0 + r.randf_range(-0.3, 0.3)
			for j in r.randi_range(3, 5):
				p += Vector2.from_angle(a + r.randf_range(-0.5, 0.5)) * 8.0
				pts.append(p.snapped(Vector2(4, 4)))
			_cracks.append(pts)

	func _process(d: float) -> void:
		_t += d
		var p := get_tree().get_first_node_in_group("player") as Node2D
		_near = not sealed and p != null and not ("is_outside" in p and p.is_outside) and p.global_position.distance_to(global_position) < 80.0
		_near = _near and not p.is_build_mode and Field.claim(self, p.global_position.distance_to(global_position) - 60.0)   # a leak beats whatever stands next to it
		if _near and (Input.is_action_pressed("interact") or Input.is_physical_key_pressed(KEY_SPACE)):
			weld += d
			if Engine.get_process_frames() % 6 == 0:
				GameAudio.sfx("ui_move", -14.0, 0.3, 0.0)
			if weld >= Disasters.WELD_SECONDS:
				sealed = true
				GameAudio.sfx("repair_done", -4.0)
		else:
			weld = maxf(0.0, weld - d * 0.5)
		queue_redraw()

	func _draw() -> void:
		var out := Color(0.047, 0.055, 0.094)
		for pts in _cracks:
			draw_polyline(pts, out, 4.0)
			if not sealed:
				draw_polyline(pts, Color(1.0, 0.35, 0.2, 0.6 + 0.4 * sin(_t * 8.0)), 2.0)
			else:
				draw_polyline(pts, Color(0.7, 0.72, 0.8), 2.0)
		draw_rect(Rect2(-6, -6, 12, 12), out)
		if not sealed:
			# venting air: pixel puffs streaming up out of the crack
			for i in 7:
				var k := fmod(_t * 1.4 + i / 7.0, 1.0)
				var x := roundf(sin(i * 2.3 + _t * 3.0) * 10.0 * k / 4.0) * 4.0
				var s := 4.0 + roundf(k * 2.0) * 4.0
				draw_rect(Rect2(x - s * 0.5, -10.0 - k * 60.0, s, s), Color(0.85, 0.92, 1.0, 0.55 * (1.0 - k)))
			if _near:
				PixelKit.plate(self, Vector2(0, -84), "HOLD %s / SPACE  WELD" % InputSupport.label("interact"), Color(1.0, 0.6, 0.4), 12)
			if weld > 0.0:
				draw_rect(Rect2(-30, 18, 60, 8), out)
				draw_rect(Rect2(-28, 20, 56.0 * weld / Disasters.WELD_SECONDS, 4), Color(1.0, 0.8, 0.35))
				for i in 4:
					draw_rect(Rect2(Vector2(randf_range(-10, 10), randf_range(-10, 6)).snapped(Vector2(2, 2)), Vector2(2, 2)), Color(1.0, 0.9, 0.5))
		else:
			draw_rect(Rect2(-12, -4, 24, 8), Color(0.55, 0.57, 0.66))
			draw_rect(Rect2(-12, -4, 24, 2), Color(0.8, 0.82, 0.9))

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

# ---------------------------------------------------------------- haze clouds and ion sparks, out in the world
## Sprites at fixed world positions (one per grid cell, picked by hash), so walking moves you past them.
class WorldFx extends Node2D:
	var kind := ""
	var t := 0.0
	var fade := 0.0
	var ending := false
	var _next := 0.0

	func _ready() -> void:
		z_index = 70
		if kind == "Perchlorate Haze":
			for i in 3:
				add_child(HazeLayer.make(i))

	func _process(d: float) -> void:
		t += d
		fade = move_toward(fade, 0.0 if ending else 1.0, d)
		if ending and fade <= 0.0:
			queue_free()
		if kind == "Ion Static":
			_next -= d
			if _next <= 0.0 and not ending:
				_next = randf_range(0.05, 0.45)
				var view := get_canvas_transform().affine_inverse() * get_viewport_rect()
				var b := Bolt.new()
				add_child(b)
				b.position = (view.position + view.size * Vector2(randf(), randf()) - Bolt.GRID * 2.0).snapped(Vector2(4, 4))
			return
		modulate.a = fade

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

## One discharge, grown cell by cell on a coarse grid, never the same twice. Rules, a bit like Life:
##   a live tip charges one free neighbour, leaning along its own heading and shying away from crowded cells;
##   now and then a tip splits; side branches starve; when the leader is done the whole channel flashes back;
##   then cells cool, and the ones with the fewest hot neighbours go out first.
class Bolt extends Node2D:
	const GRID := Vector2(110, 90)
	const SHADER := """
shader_type canvas_item;
void fragment(){
	float h = texture(TEXTURE, UV).r;
	float n = 0.0;
	for (int y = -2; y <= 2; y++) for (int x = -2; x <= 2; x++)
		n = max(n, texture(TEXTURE, UV + vec2(float(x), float(y)) * TEXTURE_PIXEL_SIZE).r * (1.0 - 0.3 * length(vec2(float(x), float(y)))));
	vec3 c = h > 0.72 ? vec3(1.0) : h > 0.42 ? vec3(0.72, 0.88, 1.0) : h > 0.16 ? vec3(0.42, 0.56, 1.0) : vec3(0.36, 0.3, 0.9);
	COLOR = vec4(c, h > 0.16 ? 1.0 : floor(n * 4.0) * 0.09);
}"""
	static var _mat: ShaderMaterial
	var _img := Image.create_empty(110, 90, false, Image.FORMAT_R8)
	var _tex: ImageTexture
	var _heat := {}          ## Vector2i -> 0..1
	var _tips: Array = []    ## [cell, heading, life, main]
	var _main: Array = []
	var _clock := 0.0
	var _flashes := randi_range(1, 3)

	func _ready() -> void:
		if _mat == null:
			_mat = ShaderMaterial.new()
			_mat.shader = Shader.new()
			_mat.shader.code = SHADER
		material = _mat
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_tex = ImageTexture.create_from_image(_img)
		var a := randf() * TAU
		_tips.append([Vector2i(GRID * 0.5 - Vector2.from_angle(a) * 28.0), a, randi_range(34, 74), true])

	func _crowd(c: Vector2i) -> int:
		var n := 0
		for y in range(-1, 2):
			for x in range(-1, 2):
				n += int((x != 0 or y != 0) and _heat.has(c + Vector2i(x, y)))
		return n

	func _grow() -> void:
		for tip in _tips.duplicate():
			var best := Vector2i.ZERO
			var score := -INF
			for y in range(-1, 2):
				for x in range(-1, 2):
					var c: Vector2i = tip[0] + Vector2i(x, y)
					if (x == 0 and y == 0) or _heat.has(c) or not Rect2i(3, 3, 104, 84).has_point(c):
						continue
					var v := cos(Vector2(x, y).angle() - tip[1]) * 1.1 + randf() * 1.5 - 0.45 * _crowd(c)
					if v > score:
						score = v
						best = Vector2i(x, y)
			tip[2] -= 1
			if best == Vector2i.ZERO or tip[2] <= 0:
				_tips.erase(tip)
				continue
			tip[0] += best
			tip[1] += randfn(0.0, 0.22)   # the heading wanders
			_heat[tip[0]] = 0.7 if tip[3] else 0.45
			if tip[3]:
				_main.append(tip[0])
			if randf() < (0.13 if tip[3] else 0.05):
				_tips.append([tip[0], tip[1] + [-1.0, 1.0].pick_random() * randf_range(0.5, 1.2), randi_range(5, 22), false])

	func _process(d: float) -> void:
		_clock += d
		if _clock < 0.016:
			return
		_clock = 0.0
		if not _tips.is_empty():
			for i in 7:
				_grow()
			if _tips.is_empty():
				for c in _main:
					_heat[c] = 1.0
		else:
			for c in _heat.keys():
				_heat[c] -= randf_range(0.02, 0.07) + (0.05 if _crowd(c) < 2 else 0.0)
				if _heat[c] <= 0.05:
					_heat.erase(c)
			if _flashes > 0 and randf() < 0.12:
				_flashes -= 1
				for c in _main:
					if _heat.has(c):
						_heat[c] = 1.0
			if _heat.is_empty():
				queue_free()
		_img.fill(Color.BLACK)
		for c in _heat:
			_img.set_pixelv(c, Color(_heat[c], 0, 0))
		_tex.update(_img)
		queue_redraw()

	func _draw() -> void:
		draw_texture_rect(_tex, Rect2(Vector2.ZERO, GRID * 4.0), false)

