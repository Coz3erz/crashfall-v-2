extends Node
class_name Disasters
## Five extra Mars disasters, run by Hazards (_start_disaster). Each one is a short timed event with a
## screen tint in the game's palette, a gameplay bite, and something to GATHER afterwards (salvage).
##   Marsquake        shakes the base, knocks one machine offline, rattles scrap + regolith loose.
##   Dust Devil       a pixel whirlwind roams outside: touching it hurts/slows; it rips one cable loose.
##   Frost Front      warmth drains hard (WARM effects resist); frost kills crop growth; leaves ice.
##   Power Surge      3 s warning, then reactor -25% charge and one powered machine fries (magnetic = safe).
##   Perchlorate Haze toxic dust: oxygen drains (BREATH resists); un-STEADY crops may turn BITTER.

const KINDS := ["Marsquake", "Dust Devil", "Frost Front", "Power Surge", "Perchlorate Haze"]
const TINT := {"Marsquake": Color(0.55, 0.3, 0.15, 0.10), "Dust Devil": Color(0.8, 0.45, 0.2, 0.08),
	"Frost Front": Color(0.55, 0.8, 1.0, 0.16), "Power Surge": Color(0.45, 0.9, 1.0, 0.0), "Perchlorate Haze": Color(0.85, 0.8, 0.25, 0.14)}
const LEN := {"Marsquake": 6.0, "Dust Devil": 22.0, "Frost Front": 25.0, "Power Surge": 3.5, "Perchlorate Haze": 25.0}

var kind := ""
var left := 0.0
var _tint: ColorRect
var _layer: CanvasLayer
var _devil: DustDevil
var _gen := 0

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

func active() -> bool:
	return kind != ""

func start(k: String) -> void:
	stop()
	kind = k
	left = LEN[k]
	_gen += 1
	var c: Color = TINT[k]
	create_tween().tween_property(_tint, "color", c, 1.2).from(Color(c, 0.0))
	var H := Hazards
	match k:
		"Marsquake":
			H._fx.toast("Marsquake! Hold on. Something will shake loose.", H.ORANGE)
			_quake_hit()
		"Dust Devil":
			H._fx.toast("Dust devil outside! Stay clear of it. It's tearing at the cable runs.", H.ORANGE)
			_spawn_devil()
			_rip_cable()
		"Frost Front":
			H._fx.toast("Frost front! Warmth is draining fast. Heat packs and WARM brews help.", H.CYAN)
			var hit := 0
			for p in Field.plots:
				if not p["genes"].is_empty() and not p["genes"].has("WARM") and int(p["stage"]) > 0 and randf() < 0.4:
					p["stage"] = int(p["stage"]) - 1
					hit += 1
			if hit > 0:
				Notify.push("FROST BIT THE GARDEN", "%d crop(s) set back. WARM strains survive frost." % hit, "warn")
		"Power Surge":
			H._fx.toast("Grid instability! Surge in 3 seconds. Drop any cable you're holding!", H.RED)
		"Perchlorate Haze":
			H._fx.toast("Perchlorate haze! Toxic dust is clogging the air. BREATH helps.", H.AMBER)
			var sour := 0
			for p in Field.plots:
				if not p["genes"].is_empty() and not p["genes"].has("STEADY") and not p["genes"].has("BITTER") and randf() < 0.25:
					p["genes"][randi() % p["genes"].size()] = "BITTER"
					sour += 1
			if sour > 0:
				Notify.push("THE HAZE SOURED CROPS", "%d crop(s) picked up BITTER." % sour, "warn")

func stop() -> void:
	_gen += 1
	kind = ""
	left = 0.0
	if is_instance_valid(_devil):
		_devil.queue_free()
	_devil = null
	if _tint != null:
		_tint.color = Color(0, 0, 0, 0)

func _process(delta: float) -> void:
	if kind == "":
		return
	if GameManager.current_phase != GameManager.Phase.SURVIVE:
		stop()
		return
	left -= delta
	match kind:
		"Marsquake":
			Hazards.shake(0.35 + 0.25 * sin(left * 20.0))
		"Frost Front":
			if Field.k_of("WARM") <= 0.0:
				BaseManager.temp_level = maxf(0.0, BaseManager.temp_level - 2.6 * delta)
			_tint.color.a = TINT[kind].a * (0.85 + 0.15 * sin(left * 2.0))
		"Perchlorate Haze":
			if Field.k_of("BREATH") <= 0.0:
				BaseManager.oxygen_level = maxf(0.0, BaseManager.oxygen_level - 2.2 * delta)
		"Power Surge":
			_tint.color = Color(0.45, 0.9, 1.0, 0.18 if fmod(left, 0.4) < 0.2 else 0.0)
	if left <= 0.0:
		_end()

func _end() -> void:
	var k := kind
	match k:
		"Marsquake":
			Field.scatter(["Scrap Metal", "Regolith", "Regolith", "Scrap Metal"], randi_range(3, 5), 0.15)
		"Dust Devil":
			var at := _devil.global_position if is_instance_valid(_devil) else Vector2.ZERO
			Field.scatter(["Scrap Metal", "Regolith", "Scrap Metal"], randi_range(2, 4), 0.3)
			if at != Vector2.ZERO:
				for pk in get_tree().get_nodes_in_group("salvage"):
					if randf() < 0.5:
						pk.global_position = at + Vector2(randf_range(-160, 160), randf_range(-120, 120))
		"Frost Front":
			Field.scatter(["Ice Shard"], randi_range(3, 4))
		"Power Surge":
			_surge_hit()
	stop()
	Hazards._finish(k)

# ---------------------------------------------------------------- effects
func _candidates(powered_only: bool) -> Array:
	var out: Array = []
	for m in BaseManager.active_modules:
		if not is_instance_valid(m) or m.is_broken or m.is_constructing:
			continue
		if m.module_name == "Reactor" or m.module_name == "Solar Panel" or m.has_meta("magnetic"):
			continue
		if powered_only and not m.is_powered:
			continue
		out.append(m)
	return out

func _quake_hit() -> void:
	var c := _candidates(false)
	if not c.is_empty():
		var m: BaseModule = c[randi() % c.size()]
		BaseManager.break_module_with_fx(m, true)
		Notify.push("QUAKE DAMAGE", "%s shook itself apart." % m.module_name, "danger")
	Hazards._damage(8.0, "CRUSHED IN A MARSQUAKE")

func _surge_hit() -> void:
	BaseManager.reactor_energy = maxf(0.0, BaseManager.reactor_energy - 25.0)
	var c := _candidates(true)
	if not c.is_empty():
		var m: BaseModule = c[randi() % c.size()]
		BaseManager.break_module_with_fx(m, true)
		Notify.push("SURGE FRIED " + m.module_name.to_upper(), "Reactor lost 25%. Magnetic-locked machines were spared.", "danger")
	for p in get_tree().get_nodes_in_group("player"):
		if "current_wire" in p and p.current_wire != null:
			Hazards._damage(12.0, "ELECTROCUTED BY A POWER SURGE")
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
	BaseManager.calculate_power()

func _spawn_devil() -> void:
	var world := get_tree().current_scene
	if world == null or not world.has_method("crate_drop_pos"):
		return
	_devil = DustDevil.new()
	_devil.home = world.call("crate_drop_pos")
	world.add_child(_devil)
	_devil.global_position = _devil.home + Vector2(randf_range(-500, 500), randf_range(-200, 300))

## A roaming pixel whirlwind. Drawn in stacked, offset dust bands (4 px grid) like the storm sprites.
class DustDevil extends Node2D:
	var home := Vector2.ZERO
	var vel := Vector2.ZERO
	var _t := 0.0
	var _hit_cd := 0.0

	func _ready() -> void:
		z_index = 60
		vel = Vector2.from_angle(randf() * TAU) * 90.0

	func _process(d: float) -> void:
		_t += d
		_hit_cd = maxf(0.0, _hit_cd - d)
		var p := get_tree().get_first_node_in_group("player") as Node2D
		var steer := (home - global_position).limit_length(1.0) * 30.0
		if p != null and p.is_outside and p.global_position.distance_to(global_position) < 600.0:
			steer += (p.global_position - global_position).normalized() * 25.0   # it drifts toward you
		vel = (vel + steer * d + Vector2.from_angle(_t * 1.3) * 40.0 * d).limit_length(130.0)
		global_position += vel * d
		if p != null and p.is_outside and p.global_position.distance_to(global_position + Vector2(0, -40)) < 70.0:
			Hazards.slow_left = maxf(Hazards.slow_left, 0.4)
			if _hit_cd <= 0.0:
				_hit_cd = 0.8
				Hazards._damage(5.0, "SHREDDED BY A DUST DEVIL")
		queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(-40, -6, 80, 12), Color(0, 0, 0, 0.25))
		var cols := [Color(0.62, 0.34, 0.18, 0.85), Color(0.78, 0.45, 0.25, 0.8), Color(0.9, 0.6, 0.35, 0.7)]
		for i in 14:
			var y := -i * 10.0
			var w := 16.0 + i * 5.0
			var off := roundf(sin(_t * 6.0 + i * 0.7) * (4.0 + i * 1.5) / 4.0) * 4.0
			var c: Color = cols[i % 3]
			draw_rect(Rect2(off - w * 0.5, y - 8, w, 8), c)
			if i % 2 == 0:
				var sx := roundf(cos(_t * 9.0 + i) * w * 0.5 / 4.0) * 4.0
				draw_rect(Rect2(off + sx - 4, y - 12, 4, 4), Color(0.95, 0.75, 0.5, 0.9))
