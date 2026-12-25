# CHANGELOG (2026-11-16): Harsher difficulty curve (faster, likelier, multi-machine failures); Life Support fails 2.5x as often; exported machine-break VFX/SFX (break_module_with_fx).
extends Node

const EARTH_PANEL_RATING_KW: float = 116.086660
const BASE_REACTOR_POWER: float = EARTH_PANEL_RATING_KW * MarsData.SOLAR_EFFICIENCY_VS_EARTH

@export_group("Machine Break VFX")
## Master switch for the break effect (VFX + sound + small camera shake).
@export var break_vfx_enabled: bool = true
## Your own effect scene. Spawned at the machine's centre when it breaks.
## Leave empty to use the built-in sparks + smoke burst.
@export var break_vfx_scene: PackedScene
## Seconds before a spawned break_vfx_scene is freed.
@export var break_vfx_lifetime: float = 2.5
@export var break_sfx: AudioStream = preload("res://sounds/sfx/explosion.wav")
@export var break_sfx_volume_db: float = -4.0
@export var break_camera_shake: float = 0.3

var active_modules: Array = []
var total_power: float = 0.0
var current_power_draw: float = 0.0
var reactor_energy: float = 100.0
var oxygen_level: float = 100.0
var temp_level: float = 100.0

var health: float = 100.0
var health_drain: float = 4.0
var o2_drain: float = 5.25
var temp_drain: float = 2.5
var reactor_drain_mult: float = 0.4
var reactor_charge_mult: float = 0.6   ## how much spare solar output refills the reactor battery
var hazard_interval: float = 75.0
var outage := false
var special_used := false
var day_failed_sent: bool = false
var solar_efficiency: float = 1.0      ## dust storms drop this to 0.5
var failure_roll_interval: float = 18.0
var failure_chance: float = 0.11
var life_support_fail_mult: float = 1.2  ## Life Support is this much likelier to fail than other machines
var max_breaks_per_roll: int = 1
var _failure_timer: float = 0.01
var _life_support_commissioned := false
var _thermal_commissioned := false
static var _fx_tex: GradientTexture2D = null
var _batch_depth := 0
var _batch_dirty := false

## Defer calculate_power() during restores / storm disconnect bursts; one recalculation at the end.
func begin_batch() -> void:
	_batch_depth += 1

func end_batch() -> void:
	_batch_depth = maxi(0, _batch_depth - 1)
	if _batch_depth == 0 and _batch_dirty:
		_batch_dirty = false
		calculate_power()

## Every placed module under `world` (including ones still under construction).
func modules_in(world: Node) -> Array:
	var out: Array = []
	for m in get_tree().get_nodes_in_group("modules"):
		if m is BaseModule and is_instance_valid(m) and world.is_ancestor_of(m) and not m.has_meta("is_ghost"):
			out.append(m)
	return out

## Power numbers are display/diagnostic only; authoritative power is recomputed after restore.
func capture_vitals() -> Dictionary:
	return {"energy": reactor_energy, "o2": oxygen_level, "warmth": temp_level, "health": health,
		"ls_commissioned": _life_support_commissioned, "th_commissioned": _thermal_commissioned,
		"outage": outage, "special_used": special_used,
		"draw": current_power_draw, "supply": total_power, "failure_timer": _failure_timer}

func restore_vitals(v: Dictionary) -> void:
	outage = bool(v.get("outage", false))
	special_used = outage or bool(v.get("special_used", false))
	reactor_energy = clampf(float(v.get("energy", reactor_energy)), 0.0, 100.0)
	oxygen_level = clampf(float(v.get("o2", oxygen_level)), 0.0, 100.0)
	temp_level = clampf(float(v.get("warmth", temp_level)), 0.0, 100.0)
	health = clampf(float(v.get("health", health)), 1.0, 100.0)
	_life_support_commissioned = bool(v.get("ls_commissioned", false))
	_thermal_commissioned = bool(v.get("th_commissioned", false))
	_failure_timer = clampf(float(v.get("failure_timer", 0.0)), 0.0, failure_roll_interval)
	calculate_power()

func has_module(module_name: String) -> bool:
	for module in active_modules:
		if is_instance_valid(module) and module.module_name == module_name and not module.is_constructing:
			return true
	return false

func _process(delta: float) -> void:
	if get_node_or_null("/root/GameManager") != null:
		if GameManager.current_phase != GameManager.Phase.SURVIVE:
			return

	_tick_power_and_systems(delta)
	_tick_random_failures(delta)

## Workshop and Lab are hand tools: they run without a cable.
func _needs_no_power(mod: BaseModule) -> bool:
	return mod.module_name in ["Workshop", "Lab"] and not mod.is_broken and not mod.is_constructing

func calculate_power() -> void:
	if _batch_depth > 0:
		_batch_dirty = true
		return
	for i in range(active_modules.size() - 1, -1, -1):
		if not is_instance_valid(active_modules[i]):
			active_modules.remove_at(i)

	var _was_powered: Dictionary = {}
	for mod in active_modules:
		_was_powered[mod] = mod.is_powered

	current_power_draw = 0.0
	total_power = 0.0
	if outage:
		# The breaker also isolates panels wired directly to consumers.
		for mod in active_modules:
			mod.is_powered = _needs_no_power(mod)
		_power_sfx(_was_powered)
		EventBus.power_changed.emit(0.0, 0.0)
		return

	for mod in active_modules:
		if mod.module_name == "Solar Panel":
			mod.is_powered = not mod.is_broken and not mod.is_constructing

	for mod in active_modules:
		if mod.module_name == "Reactor":
			var solar_count: int = mod.get_connected_solar_count()
			if not mod.is_broken and not mod.is_constructing and solar_count > 0 and reactor_energy > 0.0:
				mod.is_powered = true
				total_power += BASE_REACTOR_POWER * float(solar_count) * solar_efficiency   # 1x / 2x / 3x
				var field := get_node_or_null("/root/Field")
				if field != null and field.overclock_left > 0.0:
					total_power *= 1.5
				if GameManager.has_cond("SOLAR MAX"):
					total_power *= 1.25
			else:
				mod.is_powered = false

	# Solar Splitter: fed by the reactor, it powers BOTH outputs while drawing only the larger one.
	var split_children := {}
	for mod in active_modules:
		if mod.module_name != SPLITTER:
			continue
		var kids: Array = []
		for other in active_modules:
			if other != mod and _fed_by(other, mod) and not other.is_broken and not other.is_constructing:
				kids.append(other)
				split_children[other] = true
		mod.is_powered = false
		if mod.is_broken or mod.is_constructing or not mod.is_fed_by_reactor():
			continue
		var need := 0.0
		for k in kids:
			need = maxf(need, k.power_draw)
		if current_power_draw + need <= total_power:
			mod.is_powered = true
			current_power_draw += need
	for mod in active_modules:
		if mod.module_name == "Solar Panel" or mod.module_name == "Reactor" or mod.module_name == SPLITTER:
			continue

		if mod.is_broken or mod.is_constructing:
			mod.is_powered = false
			continue

		if _needs_no_power(mod):
			mod.is_powered = true
		elif split_children.has(mod) and not mod.is_fed_by_reactor():
			mod.is_powered = _splitter_live(mod)
		elif mod.is_fed_by_solar():
			mod.is_powered = solar_efficiency >= 1.0 or mod.power_draw <= BASE_REACTOR_POWER * solar_efficiency
		elif mod.is_fed_by_reactor() and (current_power_draw + mod.power_draw <= total_power):
			mod.is_powered = true
			current_power_draw += mod.power_draw
		else:
			mod.is_powered = false

	_power_sfx(_was_powered)

	if get_node_or_null("/root/EventBus") != null:
		EventBus.power_changed.emit(current_power_draw, total_power)

const SPLITTER := "Solar Splitter"

func _fed_by(mod: Node, src: Node) -> bool:
	for w in mod.connected_wires:
		if is_instance_valid(w) and "source_module" in w and w.source_module == src:
			return true
	return false

func _splitter_live(mod: Node) -> bool:
	for w in mod.connected_wires:
		if is_instance_valid(w) and "source_module" in w and is_instance_valid(w.source_module):
			var s: Node = w.source_module
			if s.module_name == SPLITTER and s.is_powered and not s.is_broken:
				return true
	return false

func _power_sfx(was: Dictionary) -> void:
	var sm = get_node_or_null("/root/SaveManager")
	if (sm != null and sm.restoring) or get_node_or_null("/root/GameAudio") == null:
		return
	var on := false
	var off := false
	for mod in active_modules:
		if not was.has(mod) or mod.is_constructing or (mod.has_meta("is_ghost") and bool(mod.get_meta("is_ghost"))):
			continue
		if mod.is_powered and not was[mod]:
			on = true
		elif not mod.is_powered and was[mod] and not mod.is_broken:
			off = true
	if on:
		GameAudio.sfx("power_on", -10.0, 0.05, 0.25)
	elif off:
		GameAudio.sfx("power_off", -10.0, 0.05, 0.25)

func _solar_count() -> int:
	for mod in active_modules:
		if is_instance_valid(mod) and mod.module_name == "Reactor" and not mod.is_broken and not mod.is_constructing:
			return mod.get_connected_solar_count()
	return 0

func _tick_power_and_systems(delta: float) -> void:
	# The reactor battery always drains while it runs, but SPARE solar output (total - draw)
	# flows back into it. More panels than the base needs keeps the charge topped up.
	if not outage and reactor_energy > 0.0:
		var drain_rate: float = (current_power_draw / 100.0) * reactor_drain_mult
		var spare := maxf(0.0, total_power - current_power_draw)
		var charge_rate: float = (spare / 100.0) * reactor_charge_mult
		reactor_energy = clampf(reactor_energy + (charge_rate - drain_rate) * delta, 0.0, 100.0)
		if reactor_energy <= 0.0:
			calculate_power()
	elif not outage and reactor_energy <= 0.0:
		# Dead battery: the panels still trickle-charge it back up so a flat reactor isn't a dead end.
		var sc := _solar_count()
		if sc > 0:
			reactor_energy = minf(100.0, reactor_energy + (BASE_REACTOR_POWER * float(sc) * solar_efficiency / 100.0) * reactor_charge_mult * delta)
			if reactor_energy > 0.0:
				calculate_power()

	_life_support_commissioned = _life_support_commissioned or has_module("Life Support")
	_thermal_commissioned = _thermal_commissioned or has_module("Thermal Control")
	var life_support_active: bool = false
	var thermal_active: bool = false

	for mod in active_modules:
		if not is_instance_valid(mod) or mod.is_broken or mod.is_constructing or not mod.is_powered:
			continue
		if mod.module_name == "Life Support":
			life_support_active = true
		elif mod.module_name == "Thermal Control":
			thermal_active = true

	# Once the machine has been built, losing it (unpowered, broken, removed) empties the tank in ~20 s.
	const LOST_MODULE_EMPTY_SECONDS := 20.0
	if life_support_active:
		oxygen_level = minf(100.0, oxygen_level + 2.5 * delta)
	else:
		var breath := 0.9 if Journal.lesson("deep_breath") else 1.0
		if _life_support_commissioned:
			oxygen_level = maxf(0.0, oxygen_level - (100.0 / LOST_MODULE_EMPTY_SECONDS) * breath * delta)
		else:
			oxygen_level = maxf(0.0, oxygen_level - o2_drain * (1.0 / 3.0) * delta)

	if thermal_active:
		temp_level = minf(100.0, temp_level + 2.0 * delta)
	else:
		if _thermal_commissioned:
			temp_level = maxf(0.0, temp_level - (100.0 / LOST_MODULE_EMPTY_SECONDS) * delta)
		else:
			temp_level = maxf(0.0, temp_level - temp_drain * (1.0 / 3.0) * delta)

	var reason := ""
	if oxygen_level <= 0.0:
		reason = "OUT OF AIR!"
	elif temp_level <= 0.0:
		reason = "TOO COLD!"
	if reason != "":
		health = maxf(0.0, health - health_drain * delta)
		if get_node_or_null("/root/EventBus") != null:
			EventBus.game_over.emit(reason)
		if health <= 0.0 and not day_failed_sent:
			day_failed_sent = true
			GameManager.day_failed.emit(reason)


func _tick_random_failures(delta: float) -> void:
	if TestMode.no_breakdowns:
		return
	_failure_timer += delta
	if _failure_timer < failure_roll_interval:
		return
	_failure_timer = 0.0

	var candidates: Array[BaseModule] = []
	for mod in active_modules:
		if not is_instance_valid(mod):
			continue
		if mod.is_broken or mod.is_constructing or not mod.is_powered:
			continue
		if mod.has_failure_immunity() or mod.module_name == "Workshop" or mod.module_name == "Lab":
			continue
		candidates.append(mod)

	if candidates.is_empty():
		return

	# Shuffle so list order never decides who breaks first.
	candidates.shuffle()
	var breaks := 0
	for mod in candidates:
		var chance := failure_chance
		if mod.has_meta("fragile"):
			chance *= 2.0   # patched with Spare Parts
		if mod.module_name == "Life Support":
			chance *= life_support_fail_mult
		if randf() < minf(chance, 0.95):
			break_module_with_fx(mod)
			breaks += 1
			if breaks >= max_breaks_per_roll:
				break

func apply_day(day: int) -> void:
	# Endless starts over at day 1: a week like the campaign, then it keeps climbing.
	var n := GameManager.depth() if GameManager.endless else day
	var k := float(clampi(n, 1, 7) - 1)
	failure_roll_interval = maxf(8.0, 20.0 - 2.0 * k)       # d1 20s ... d7 8s
	# Prompt 7: breakage halved so time spent outside (garden) is affordable.
	failure_chance = clampf(0.07 + 0.03 * k, 0.0, 0.9)      # d1 7% ... d7 25%
	max_breaks_per_roll = 1 + int(k / 4.0)                  # d1-4: 1, d5-7: 2
	hazard_interval = maxf(30.0, 100.0 * pow(0.78, k))      # d1 100s ... d7 30s
	o2_drain = 2.6 * (1.0 + 0.16 * k)   # air is a real threat now: 2.6/s on day 1 up to ~5/s on day 7
	temp_drain = 3.4 * (1.0 + 0.18 * k)
	reactor_drain_mult = 0.32 + 0.10 * k
	health_drain = 3.5 + 1.2 * k
	# Endless after its first week: each knob keeps climbing with a hard ceiling so it stays playable.
	var e := float(maxi(0, GameManager.depth() - 7))
	if e > 0.0:
		failure_chance = minf(0.55, failure_chance + 0.015 * e)
		max_breaks_per_roll = mini(5, max_breaks_per_roll + int(e / 5.0))
		hazard_interval = maxf(16.0, hazard_interval * pow(0.95, e))
		o2_drain *= minf(1.6, 1.0 + 0.025 * e)
		temp_drain *= minf(1.6, 1.0 + 0.025 * e)
		reactor_drain_mult = minf(1.6, reactor_drain_mult + 0.03 * e)
		health_drain = minf(14.0, health_drain + 0.4 * e)
	if GameManager.has_cond("COLD SNAP"):
		temp_drain *= 1.4
	if GameManager.has_cond("THIN AIR"):
		o2_drain *= 1.3
	if GameManager.has_cond("CALM DAY"):
		hazard_interval *= 1.4

func reset_for_day(day: int) -> void:
	active_modules.clear()
	_life_support_commissioned = false
	_thermal_commissioned = false
	total_power = 0.0
	current_power_draw = 0.0
	reactor_energy = 100.0
	oxygen_level = 100.0
	temp_level = 100.0
	health = 100.0
	_failure_timer = 0.0
	outage = false
	special_used = false
	day_failed_sent = false
	solar_efficiency = 1.0
	apply_day(day)

# ---------------------------------------------------------------- machine break VFX
## Use this instead of calling module.break_module() directly, so every break
## (random failures and solar flares) plays the same exported effect.
func break_module_with_fx(mod: Node, force_failure := false) -> void:
	if not is_instance_valid(mod):
		return
	mod.break_module(force_failure)
	_play_break_fx(mod)

func _play_break_fx(mod: Node) -> void:
	if not break_vfx_enabled:
		return
	var scene_root := get_tree().current_scene
	if scene_root == null:
		return
	var pos := Vector2.ZERO
	if mod.has_method("get_center"):
		pos = mod.get_center()
	elif mod is Node2D:
		pos = (mod as Node2D).global_position

	if break_vfx_scene != null:
		var fx := break_vfx_scene.instantiate()
		scene_root.add_child(fx)
		if fx is Node2D:
			(fx as Node2D).global_position = pos
			(fx as Node2D).z_index = 85
		_start_particles(fx)
		get_tree().create_timer(break_vfx_lifetime).timeout.connect(func() -> void:
			if is_instance_valid(fx):
				fx.queue_free())
	elif GameSettings.particles_enabled():
		_spawn_default_break_fx(scene_root, pos)

	if break_sfx != null:
		var ap := AudioStreamPlayer.new()
		ap.stream = break_sfx
		ap.volume_db = break_sfx_volume_db
		ap.bus = &"SFX" if AudioServer.get_bus_index("SFX") != -1 else &"Master"
		scene_root.add_child(ap)
		ap.finished.connect(ap.queue_free)
		ap.play()

	if break_camera_shake > 0.0:
		for p in get_tree().get_nodes_in_group("player"):
			if p.has_method("shake"):
				p.call("shake", break_camera_shake)

func _start_particles(n: Node) -> void:
	if n is GPUParticles2D:
		(n as GPUParticles2D).emitting = true
	elif n is CPUParticles2D:
		(n as CPUParticles2D).emitting = true
	for c in n.get_children():
		_start_particles(c)

static func _soft_tex() -> GradientTexture2D:
	if _fx_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.35, Color(1, 1, 1, 0.55))
		_fx_tex = GradientTexture2D.new()
		_fx_tex.gradient = g
		_fx_tex.fill = GradientTexture2D.FILL_RADIAL
		_fx_tex.fill_from = Vector2(0.5, 0.5)
		_fx_tex.fill_to = Vector2(1.0, 0.5)
		_fx_tex.width = 64
		_fx_tex.height = 64
	return _fx_tex

func _spawn_default_break_fx(parent: Node, pos: Vector2) -> void:
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_color(1, Color(1, 1, 1, 0))

	var sparks := CPUParticles2D.new()
	sparks.texture = _soft_tex()
	sparks.one_shot = true
	sparks.explosiveness = 0.95
	sparks.amount = 22
	sparks.lifetime = 0.6
	sparks.spread = 180.0
	sparks.initial_velocity_min = 90.0
	sparks.initial_velocity_max = 260.0
	sparks.gravity = Vector2(0, 320)
	sparks.scale_amount_min = 0.04
	sparks.scale_amount_max = 0.10
	sparks.color = Color(1.8, 1.2, 0.5, 1.0)
	sparks.color_ramp = fade
	sparks.local_coords = false
	sparks.z_index = 85
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	sparks.material = add
	parent.add_child(sparks)
	sparks.global_position = pos
	sparks.emitting = true

	var smoke := CPUParticles2D.new()
	smoke.texture = _soft_tex()
	smoke.one_shot = true
	smoke.explosiveness = 0.6
	smoke.amount = 18
	smoke.lifetime = 1.6
	smoke.direction = Vector2(0, -1)
	smoke.spread = 40.0
	smoke.initial_velocity_min = 20.0
	smoke.initial_velocity_max = 60.0
	smoke.gravity = Vector2(0, -18)
	smoke.scale_amount_min = 0.35
	smoke.scale_amount_max = 0.8
	smoke.color = Color(0.22, 0.22, 0.25, 0.6)
	smoke.color_ramp = fade
	smoke.local_coords = false
	smoke.z_index = 84
	parent.add_child(smoke)
	smoke.global_position = pos
	smoke.emitting = true

	get_tree().create_timer(2.2).timeout.connect(func() -> void:
		if is_instance_valid(sparks):
			sparks.queue_free()
		if is_instance_valid(smoke):
			smoke.queue_free())
