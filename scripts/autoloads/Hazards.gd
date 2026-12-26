# CHANGELOG (2026-11-16): Comms warning 8s; dust storms 65% of hazards; flare breaks go through BaseManager.break_module_with_fx; web builds use the cheap shader paths.
extends Node
## AUTOLOAD "Hazards". Runs Mars hazards in SURVIVE.
##
## Everyday: Dust Storm, Solar Flare.
## Late (from SPECIAL_FROM_DAY, no daily limit, as likely as a flare): Meteorites, Power Outage.
##   Meteorites   -> scripts/hazards/MeteorShower.gd (rings, rocks, craters, fire)
##   Power Outage -> scripts/hazards/Breaker.gd      (outdoor breaker box, 3 s switch minigame)
##
## Adding a hazard: write _start_xxx() that sets _state and emits EventBus.hazard_started("Name")
## (the field journal listens), call _finish("Name") when done, give it a page in
## scripts/journal/JournalEntries.gd (unlock "hazard:Name") and a button in scripts/ui/DevMenu.gd.
@export_group("Hazard Audio")
@export var solar_flare_sfx: AudioStream
@export var solar_flare_volume_db: float = -8.0

signal demo_finished

const FLARE_WARNING_SECONDS := 8.0
const FLARE_DAMAGE := 28.0           ## behind the hull
const FLARE_DAMAGE_OUT := 55.0       ## caught outside
const STORM_DAMAGE := 28.0
const STORM_DAMAGE_OUT := 45.0
const STORM_SCOUR := 6.0             ## per second, for as long as you stay out in it
const STORM_SOLAR_FACTOR := 0.5
const STORM_SECONDS := 24.0
const FLARE_RISE_SECONDS := 1.75
const FLARE_FX_SECONDS := 5.25
const STORM_FROM_DAY := 1
const STORM_CHANCE := 0.65           # storms are now the more common hazard
const COMMS := "Comms"
const SPECIAL_FROM_DAY := 5                    ## meteorites / outages only after day 4
const SPECIAL_CHANCE := [0.4, 0.6, 0.8, 1.0]   ## per hazard roll of the day, until one happens
const METEOR_LEAD_IN := 2.6
const METEOR_DAMAGE := 45.0
const SLOW_SECONDS := 2.5
const BURN_DAMAGE := 24.0
const BURN_SECONDS := 4.0
const SHOCK_DAMAGE := 12.0

const AMBER := Color(1.0, 0.82, 0.35)
const ORANGE := Color(1.0, 0.55, 0.25)
const CYAN := Color(0.45, 0.9, 1.0)
const RED := Color(1.0, 0.4, 0.35)

enum S { IDLE, WARNING, STORM, METEORS, OUTAGE, BUSY }
var slow_left := 0.0                 ## Player.gd halves speed while > 0
var burn_left := 0.0
var burn_reason := "BURNED IN METEORITE FIRE"
const FIRE_ZONE_RADIUS := 70.0   ## nodes in group "fire_zone" ignite the player this close
var breaker: Breaker                 ## registered by the outdoor breaker box
var _hazard_count := 0
var _shower: MeteorShower
# dev console toggles
var dev_god := false
var dev_freeze_clock := false
var dev_no_hazards := false
var _state: S = S.IDLE
var _timer := 0.0
var _next_at := -1.0
var _warn_left := 0.0
var _storm_left := 0.0
var _gen := 0
var _fx: HazardFX
var hurt_fx: HurtFx

var disasters: Disasters

func _ready() -> void:
	_fx = HazardFX.new()
	add_child(_fx)
	hurt_fx = HurtFx.new()
	add_child(hurt_fx)
	disasters = Disasters.new()
	add_child(disasters)
	_build_burn_fx()

# ---------------------------------------------------------------- burning: red vignette + looping fire sound
const BURN_VIGNETTE := """
shader_type canvas_item;
uniform float k = 0.0;
void fragment(){
	vec2 p = (UV - 0.5) * vec2(1.0, 1.15);
	float e = smoothstep(0.22, 0.75, length(p));
	float flick = 0.85 + 0.15 * sin(TIME * 13.0) * sin(TIME * 7.3);
	COLOR = vec4(mix(vec3(1.0, 0.35, 0.05), vec3(0.75, 0.02, 0.0), e), e * 0.75 * k * flick);
}
"""
var _burn_layer: CanvasLayer
var _burn_rect: ColorRect
var _burn_audio: AudioStreamPlayer
var _burn_k := 0.0

func _build_burn_fx() -> void:
	_burn_layer = CanvasLayer.new()
	_burn_layer.layer = 90
	add_child(_burn_layer)
	_burn_rect = ColorRect.new()
	_burn_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_burn_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = BURN_VIGNETTE
	var mat := ShaderMaterial.new()
	mat.shader = sh
	_burn_rect.material = mat
	_burn_rect.visible = false
	_burn_layer.add_child(_burn_rect)
	_burn_audio = AudioStreamPlayer.new()
	_burn_audio.bus = &"SFX"
	var path := "res://sounds/sfx/gen/fire_loop.wav"
	if ResourceLoader.exists(path):
		var st := (load(path) as AudioStream).duplicate() as AudioStream
		if st is AudioStreamWAV:
			(st as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
			(st as AudioStreamWAV).loop_end = int(st.get_length() * (st as AudioStreamWAV).mix_rate)
		_burn_audio.stream = st
	_burn_audio.volume_db = -60.0
	add_child(_burn_audio)

func _tick_burn_fx(delta: float) -> void:
	var on := burn_left > 0.0 and not get_tree().paused
	_burn_k = move_toward(_burn_k, 1.0 if on else 0.0, delta * (4.0 if on else 1.6))   # quick in, soft out
	_burn_rect.visible = _burn_k > 0.01
	(_burn_rect.material as ShaderMaterial).set_shader_parameter("k", _burn_k)
	_burn_audio.volume_db = linear_to_db(maxf(_burn_k, 0.001)) - 4.0
	if _burn_k > 0.01 and not _burn_audio.playing and _burn_audio.stream != null:
		_burn_audio.play()
	elif _burn_k <= 0.01 and _burn_audio.playing:
		_burn_audio.stop()

func _process(delta: float) -> void:
	_tick_burn_fx(delta)
	var surviving: bool = GameManager.current_phase == GameManager.Phase.SURVIVE
	if not surviving:
		if _state != S.IDLE or _next_at >= 0.0:
			clear()
		return
	if _next_at < 0.0:
		if BaseManager.outage:
			_state = S.OUTAGE  # Resume a saved outage, not a new roll.
		_next_at = BaseManager.hazard_interval * randf_range(0.6, 1.0)
		_timer = 0.0
	slow_left = maxf(0.0, slow_left - delta)
	if dev_god:
		BaseManager.health = 100.0
		BaseManager.oxygen_level = 100.0
		BaseManager.temp_level = 100.0
	if burn_left > 0.0:
		var step := minf(delta, burn_left)
		burn_left -= step
		_hurt(BURN_DAMAGE / BURN_SECONDS * step * (0.5 if Journal.lesson("fire_walk") else 1.0), burn_reason, false)
	elif Engine.get_process_frames() % 4 == 0:
		var pl := get_tree().get_first_node_in_group("player") as Node2D
		if pl != null:
			for z in get_tree().get_nodes_in_group("fire_zone"):
				if (z as Node2D).global_position.distance_to(pl.global_position) <= FIRE_ZONE_RADIUS:
					ignite("BURNED BY THE WRECK FIRE")
					break
	match _state:
		S.OUTAGE:
			_tick_outage(delta)
		S.METEORS:
			if not is_instance_valid(_shower) or _shower.finished():
				if is_instance_valid(_shower):
					_shower.queue_free()
				_shower = null
				_finish("Meteorites")
		S.IDLE:
			if not dev_no_hazards:
				_timer += delta
			if _timer >= _next_at:
				_launch()
		S.WARNING:
			_warn_left -= delta
			_fx.set_warning(_warn_left)
			if _warn_left <= 0.0:
				_flare_hit()
		S.STORM:
			_storm_left -= delta
			if _player_outside():
				_hurt(STORM_SCOUR * delta, "SCOURED BY THE DUST STORM", false)
			if _storm_left <= 0.0:
				_end_storm()

# ---------------------------------------------------------------- public
func clear() -> void:
	_gen += 1
	slow_left = 0.0
	burn_left = 0.0
	_hazard_count = 0
	if is_instance_valid(_shower):
		_shower.queue_free()
	_shower = null
	if is_instance_valid(breaker):
		breaker.cancel()
	if _fx != null:
		_fx.warn_label.hide()
	if disasters != null:
		disasters.stop()
	_state = S.IDLE
	_next_at = -1.0
	_timer = 0.0
	BaseManager.solar_efficiency = 1.0
	BaseManager.calculate_power()
	if _fx != null:
		_fx.stop_all()
	if hurt_fx != null:
		hurt_fx.clear()

## Effects only, nothing breaks and nobody gets hurt. Used by the tutorial.
func demo(kind: String) -> void:
	var generation := _gen
	if kind == "storm":
		_fx.start_storm()
		await SceneDelay.timer(self, 7.0, false).timeout
		if generation != _gen:
			return
		_fx.stop_storm()
		await SceneDelay.timer(self, 2.5, false).timeout
	else:
		_fx.play_flare()
		GameAudio.play_flare(solar_flare_sfx, solar_flare_volume_db)
		await SceneDelay.timer(self, FLARE_FX_SECONDS + 0.4, false).timeout
	if generation == _gen:
		demo_finished.emit()

# ---------------------------------------------------------------- scheduling
## PRIMARY hazards: Dust Storm, Solar Flare, Meteorites, Power Outage.
## SECONDARY disasters (scripts/hazards/Disasters.gd) roll on their own from day 2, and from day 3 they
## can also stack on top of a primary one.
func _secondary_pool() -> Array:
	var pool: Array = Disasters.KINDS.duplicate()
	if not GameManager.endless:   # the campaign brings them in a few at a time
		pool = ["Marsquake", "Frost Front", "Hull Breach"]
		if GameManager.current_sol >= 4:
			pool.append_array(["Power Surge", "Perchlorate Haze"])
		if GameManager.current_sol >= 5:
			pool.append("Ion Static")
	if BaseRoom.rect(get_tree()).size == Vector2.ZERO:
		pool.erase("Hull Breach")
	if not BaseManager.has_module("Reactor"):
		pool.erase("Power Surge")
	if get_tree().get_nodes_in_group("wires").is_empty():
		pool.erase("Ion Static")
	return pool

func _start_disaster(kind: String = "") -> void:
	if kind == "":
		var pool := _secondary_pool()
		kind = pool[randi() % pool.size()]
	_state = S.BUSY
	EventBus.hazard_started.emit(kind)
	disasters.start(kind, true)

## Maybe pile a secondary disaster on top of the primary that just started.
func _stack_secondary() -> void:
	if not GameManager.endless or disasters.active():
		return   # stacking is endless-only
	var chance := 0.22 + 0.03 * minf(float(GameManager.depth()) if GameManager.endless else 0.0, 6.0)
	if GameManager.endless:
		chance += 0.1
	if randf() >= chance:
		return
	var gen := _gen
	await SceneDelay.timer(self, randf_range(4.0, 8.0), false).timeout
	if gen != _gen or disasters.active() or GameManager.current_phase != GameManager.Phase.SURVIVE:
		return
	var pool := _secondary_pool()
	pool.erase("Power Surge")   # surges on top of a storm/outage would be unfair
	var kind: String = pool[randi() % pool.size()]
	EventBus.hazard_started.emit(kind)
	disasters.start(kind, false)

func _launch() -> void:
	_hazard_count += 1
	if GameManager.current_sol >= 3 and randf() < (0.4 if GameManager.endless else 0.35):
		_start_disaster()
		return
	_launch_primary()
	_stack_secondary()

func _launch_primary() -> void:
	# From day 5, meteors and outages are as likely as a solar flare, with no per-day limit:
	# storm 40%, flare 20%, meteors 20%, outage 20%.
	if special_allowed():
		var r := randf()
		var can_outage := BaseManager.has_module("Reactor") and is_instance_valid(breaker) and not BaseManager.outage
		if r < 0.2:
			_start_meteors()
			return
		if r < 0.4 and can_outage:
			_start_outage()
			return
		if r < 0.6:
			_start_flare()
			return
		_start_storm()
		return
	var chance := STORM_CHANCE
	if GameManager.has_cond("DUST SEASON"):
		chance = 0.88
	elif GameManager.has_cond("SOLAR MAX"):
		chance = 0.35
	var storm: bool = GameManager.current_sol >= STORM_FROM_DAY and randf() < chance
	if storm:
		_start_storm()
	else:
		_start_flare()

func _finish(hazard_name: String) -> void:
	_state = S.IDLE
	_timer = 0.0
	_next_at = maxf(20.0, BaseManager.hazard_interval * randf_range(0.8, 1.2))
	EventBus.hazard_ended.emit(hazard_name)

func special_allowed() -> bool:
	return GameManager.current_sol >= SPECIAL_FROM_DAY

## Seconds until the next hazard roll (dev console).
func next_in(sec: float) -> void:
	if _state == S.IDLE and _next_at >= 0.0:
		_timer = maxf(0.0, _next_at - sec)

func _restore_grid() -> void:
	BaseManager.outage = false
	for m in BaseManager.active_modules:
		if is_instance_valid(m) and m.module_name == "Reactor":
			m.repair_module()
	BaseManager.calculate_power()

## Dev console launches replace the current event without rolling or using the daily slot.
func debug_hazard(kind: String) -> void:
	if GameManager.current_phase != GameManager.Phase.SURVIVE:
		return
	if BaseManager.outage:
		_restore_grid()
	clear()
	match kind:
		"Solar Flare": _start_flare()
		"Dust Storm": _start_storm()
		"Meteorites": _start_meteors()
		"Marsquake", "Frost Front", "Power Surge", "Perchlorate Haze", "Hull Breach", "Ion Static": _start_disaster(kind)
		"Power Outage": _start_outage()

# ---------------------------------------------------------------- power outage
func _start_outage() -> void:
	_state = S.OUTAGE
	BaseManager.outage = true            # the reactor itself is fine; it just goes dark until the breaker is reset
	BaseManager.calculate_power()
	GameAudio.sfx("outage", -2.0, 0.0, 0.0)
	_fx._shake = 7.0
	_fx.blackout()
	EventBus.hazard_started.emit("Power Outage")
	_fx.toast("POWER OUTAGE! The reactor breaker tripped. Reset the breaker pole right outside the exit.", RED)

## Guidance only; Breaker.gd runs the reset and calls resolve_outage().
func _tick_outage(_delta: float) -> void:
	var label := _fx.warn_label
	if is_instance_valid(breaker) and breaker.busy():
		label.visible = false
		return
	var player := get_tree().get_first_node_in_group("player")
	label.visible = true
	_fx.set_warn_accent(Color(1.0, 0.45, 0.32))
	label.text = "POWER OUTAGE\n" + ("The breaker pole is right of the exit door" if player != null and player.is_outside else "Go outside and reset the breaker")

func resolve_outage() -> void:
	if _state != S.OUTAGE:
		return
	_restore_grid()
	_fx.warn_label.hide()
	_fx.set_warn_accent(Color(1.0, 0.8, 0.3))
	_fx.toast("Breaker reset. The grid is back online.", CYAN)
	_finish("Power Outage")

func shock() -> void:
	_hurt(SHOCK_DAMAGE, "ELECTROCUTED AT THE BREAKER", true)
	_fx._shake = 5.0

# ---------------------------------------------------------------- meteorites
func _start_meteors() -> void:
	var world := get_tree().current_scene
	if world == null:
		return
	_state = S.METEORS
	_shower = MeteorShower.new()
	_shower.lead_in = METEOR_LEAD_IN
	world.add_child(_shower)
	EventBus.hazard_started.emit("Meteorites")
	_fx.meteor_warning(METEOR_LEAD_IN)
	_fx.toast("Meteor shower! Get out of the red rings. Two hits will kill you.", ORANGE)

## Dev console: one rock on the player, outside any shower.
func drop_meteor_on_player() -> void:
	var world := get_tree().current_scene
	var p := get_tree().get_first_node_in_group("player") as Node2D
	if world == null or p == null:
		return
	var one := MeteorShower.new()
	one.remaining = 0
	one.standalone = true
	world.add_child(one)
	one.drop(p.global_position)

func hit_player() -> void:
	slow_left = SLOW_SECONDS
	_hurt(METEOR_DAMAGE, "CRUSHED BY A METEORITE", true)
	_attach_player_fx()

## Burning crater: 10 damage over 4 s. Doesn't stack while already burning.
func ignite(reason := "BURNED IN METEORITE FIRE") -> void:
	if burn_left > 0.0:
		return
	burn_reason = reason
	burn_left = BURN_SECONDS
	GameAudio.sfx("burn", -5.0, 0.08, 0.0)
	hurt_fx.flash(0.6, Color(1.0, 0.4, 0.05))
	_attach_player_fx()

func shake(amount: float) -> void:
	_fx._shake = maxf(_fx._shake, amount)

func _attach_player_fx() -> void:
	var p := get_tree().get_first_node_in_group("player") as Node2D
	if p != null and p.get_node_or_null("HazardPlayerFx") == null:
		var fx := MeteorShower.PlayerFx.new()
		fx.name = "HazardPlayerFx"
		p.add_child(fx)

# ---------------------------------------------------------------- solar flare
func _start_flare() -> void:
	EventBus.hazard_started.emit("Solar Flare")
	if _module_running(COMMS):
		_state = S.WARNING
		_warn_left = FLARE_WARNING_SECONDS
		_fx.show_warning(true)
		_fx.toast("Comms picked up a solar flare. Impact in %d seconds. Unplug your equipment." % int(FLARE_WARNING_SECONDS), AMBER)
	else:
		_flare_hit()

func _flare_hit() -> void:
	var gen := _gen
	_state = S.BUSY
	_fx.show_warning(false)
	_fx.play_flare()
	# Resolve gameplay impact at the visual peak, not at an invisible first frame.
	await SceneDelay.timer(self, FLARE_RISE_SECONDS, false).timeout
	if gen != _gen:
		return
	GameAudio.play_flare(solar_flare_sfx, solar_flare_volume_db)
	var broke := _break_modules(true)
	var dmg := (FLARE_DAMAGE_OUT if _player_outside() else FLARE_DAMAGE) * (0.5 if Journal.lesson("flare_shield") else 1.0)
	_damage(dmg, "SOLAR FLARE RADIATION")
	if broke > 0:
		_fx.toast("Solar flare! -%d health and %d system(s) failed." % [int(dmg), broke], RED)
	else:
		_fx.toast("Solar flare! -%d health. Nothing was plugged in, so no equipment failed." % int(dmg), RED)
	await SceneDelay.timer(self, FLARE_FX_SECONDS - FLARE_RISE_SECONDS, false).timeout
	if gen != _gen:
		return
	_finish("Solar Flare")

# ---------------------------------------------------------------- dust storm
func _start_storm() -> void:
	EventBus.hazard_started.emit("Dust Storm")
	var generation := _gen
	_state = S.BUSY
	_fx.start_storm()
	await SceneDelay.timer(self, 2.5, false).timeout
	if generation != _gen:
		return
	_state = S.STORM
	_storm_left = STORM_SECONDS
	BaseManager.solar_efficiency = STORM_SOLAR_FACTOR
	# Snapshot all wires, including immune solar links and the cable in the player hand.
	# Batched: one power recalculation instead of one per cable.
	BaseManager.begin_batch()
	for cable in get_tree().get_nodes_in_group("wires"):
		if is_instance_valid(cable) and cable.has_method("disconnect_wire"):
			if cable.is_plugged and _magnetic(cable):
				continue   # Magnetic Cables hold through the storm
			cable.disconnect_wire(cable.hand_pos)
	for player in get_tree().get_nodes_in_group("player"):
		player.current_wire = null
	BaseManager.end_batch()
	BaseManager.calculate_power()
	_damage((STORM_DAMAGE_OUT if _player_outside() else STORM_DAMAGE) * (0.6 if Journal.lesson("storm_brace") else 1.0), "CAUGHT IN THE DUST STORM")
	_fx.toast("Dust storm! All cables disconnected and the panels make half. Stay inside, the sand strips the suit.", ORANGE)

func _end_storm() -> void:
	BaseManager.solar_efficiency = 1.0
	BaseManager.calculate_power()
	_fx.stop_storm()
	_fx.toast("The storm passed. Solar output is normal; cables stay disconnected until you reconnect them.", CYAN)
	_finish("Dust Storm")

# ---------------------------------------------------------------- helpers
func _magnetic(cable: Node) -> bool:
	for k in ["target_module", "source_module"]:
		var m: Variant = cable.get(k)
		if m is BaseModule and is_instance_valid(m) and ((m as BaseModule).has_meta("magnetic") or (m as BaseModule).has_meta("clamped")):
			return true
	return false

func _module_running(module_name: String) -> bool:
	for m in BaseManager.active_modules:
		if is_instance_valid(m) and m.module_name == module_name and m.is_powered and not m.is_broken and not m.is_constructing:
			return true
	return false

## only_running = true: modules that are unplugged / off are left alone (flare).
func _break_modules(only_running: bool) -> int:
	var count := 0
	for m in BaseManager.active_modules.duplicate():
		if not is_instance_valid(m) or m.is_broken or m.is_constructing:
			continue
		if m.module_name == "Solar Panel":
			continue
		if only_running and not m.is_powered:
			continue
		if m.has_failure_immunity():
			continue
		BaseManager.break_module_with_fx(m)
		count += 1
	return count

func _player_outside() -> bool:
	var p := get_tree().get_first_node_in_group("player")
	return p != null and "is_outside" in p and p.is_outside

func _damage(amount: float, reason: String) -> void:
	_hurt(amount, reason, true)

## flash = one hit; otherwise it's damage per frame. With CAN'T DIE on you still see and hear it.
func _hurt(amount: float, reason: String, flash: bool) -> void:
	if GameManager.current_phase != GameManager.Phase.SURVIVE or BaseManager.day_failed_sent:
		return
	amount *= Field.damage_mult()   # STEADY crops/brews
	if flash:
		hurt_fx.hit(amount)
	else:
		hurt_fx.drip(amount)
	if dev_god:
		return
	BaseManager.health = maxf(0.0, BaseManager.health - amount)
	if BaseManager.health <= 0.0 and not BaseManager.day_failed_sent:
		BaseManager.day_failed_sent = true
		GameManager.day_failed.emit(reason)

# =====================================================================
class HazardFX extends CanvasLayer:
	const STORM_SHADER := """
shader_type canvas_item;
uniform bool cheap_quality = false;
uniform float intensity = 0.0;
uniform float gust = 0.0;
float h21(vec2 p){ p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float vn(vec2 p){ vec2 i = floor(p); vec2 f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), u.x), mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), u.x), u.y); }
float fbm(vec2 p){ float v = 0.0; float a = 0.5; for (int i = 0; i < 4; i++){ v += a * vn(p); p = p * 2.02 + vec2(5.1, 2.7); a *= 0.5; } return v; }
void fragment(){
	if (cheap_quality) {
		COLOR = vec4(0.60, 0.30, 0.12, intensity * 0.20);
	} else {
	vec2 res = 1.0 / SCREEN_PIXEL_SIZE;
	float asp = res.x / res.y;
	vec2 uv = UV;
	vec2 p = vec2(uv.x * asp, uv.y);
	float t = TIME;
	float g = 0.75 + 0.25 * sin(t * 0.6) + gust * 0.5;
	float haze = fbm(vec2(p.x * 0.9 - t * 0.9 * g, p.y * 1.6 + t * 0.05));
	float st = 0.0;
	for (int i = 0; i < 3; i++){
		float fi = float(i);
		float sp = 2.2 + fi * 1.6;
		vec2 q = vec2(p.x * (0.25 + fi * 0.08) - t * sp * g, p.y * (7.0 + fi * 9.0) + fi * 13.0);
		st += smoothstep(0.52, 0.85, fbm(q)) * (0.55 - fi * 0.12);
	}
	// Continuous, anti-aliased, slowly drifting motes, not square random cells.
	vec2 mote_uv = vec2(p.x * 34.0 - t * 0.75, p.y * 48.0 + t * 0.16);
	float grit = smoothstep(0.79, 0.94, vn(mote_uv)) * 0.12;
	float e = smoothstep(0.25, 1.0, length((uv - 0.5) * vec2(1.0, 1.15)));
	float a = intensity * (0.10 + 0.20 * haze + 0.16 * e);
	a += intensity * st * 0.30 + intensity * grit * 0.5;
	vec3 dust = mix(vec3(0.42, 0.17, 0.06), vec3(0.95, 0.52, 0.20), haze);
	dust = mix(dust, vec3(1.0, 0.72, 0.38), clamp(st * 0.6 + grit, 0.0, 1.0));
	dust *= mix(1.0, 0.55, e);
	COLOR = vec4(dust, clamp(a, 0.0, 0.88));
	}
}
"""
	# Flare look adapted from the opening cutscene's sun shader (same fbm, flare_burst blob + ring, same colour ramp).
	const FLARE_SHADER := """
shader_type canvas_item;
uniform bool cheap_quality = false;
render_mode blend_add;
uniform float age = -1.0;
uniform float strength = 1.0;
uniform float opacity = 0.0;
uniform vec4 core_col : source_color = vec4(1.0, 1.0, 0.98, 1.0);
uniform vec4 mid_col : source_color = vec4(1.0, 0.85, 0.40, 1.0);
uniform vec4 edge_col : source_color = vec4(1.0, 0.58, 0.15, 1.0);
float hash21(vec2 p){ vec3 p3 = fract(vec3(p.xyx) * 0.1031); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.x + p3.y) * p3.z); }
float noise(vec2 p){ vec2 i = floor(p); vec2 f = fract(p); vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x), mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x), u.y); }
float fbm(vec2 p){ float v = 0.0; float a = 0.5; for (int i = 0; i < 4; i++){ v += a * noise(p); p = p * 2.03 + vec2(3.1, 7.3); a *= 0.5; } return v; }
float flare_burst(vec2 p, vec2 c, float a, float w){
	if (a < 0.0) { return 0.0; }
	float d = length(p - c);
	float env = smoothstep(0.0, 0.35, a) * exp(-a * 0.55);
	float rad = 0.16 + a * 0.22;
	float blob = exp(-(d * d) / (rad * rad));
	float ring = exp(-pow((d - a * 0.75) / 0.05, 2.0));
	return (blob * 1.9 + ring * 0.5) * env * w;
}
void fragment(){
	if (cheap_quality) {
		float a = age < 0.0 ? 0.0 : opacity * exp(-max(age, 0.0) * 1.5) * 0.22;
		COLOR = vec4(edge_col.rgb, a);
	} else {
	vec2 res = 1.0 / SCREEN_PIXEL_SIZE;
	float asp = res.x / res.y;
	vec2 p = (UV - 0.5) * 2.0;
	p.x *= asp;
	vec2 sun = vec2(asp * 0.72, -0.72);
	float flash = smoothstep(0.0, 0.05, age) * exp(-age * 1.5);
	float d = length(p - sun);
	float ang = atan(p.y - sun.y, p.x - sun.x);
	float x = exp(-d * 0.85) * flash * 1.7;
	x += pow(abs(sin(ang * 9.0 + fbm(vec2(ang * 3.0, age * 0.6)) * 4.0)), 6.0) * exp(-d * 1.05) * flash * 0.9;
	x += flare_burst(p, sun, age, 1.0);
	x += flare_burst(p, sun + vec2(-0.5, 0.35), age - 0.18, 0.8);
	x += flare_burst(p, sun + vec2(-1.1, 0.75), age - 0.34, 0.6);
	x += flash * 0.50 * (0.7 + 0.5 * fbm(p * 2.0 + age));
	x *= strength;
	vec3 c1 = mix(edge_col.rgb * vec3(0.55, 0.12, 0.05), edge_col.rgb, smoothstep(0.0, 0.55, x));
	c1 = mix(c1, mid_col.rgb, smoothstep(0.50, 1.15, x));
	c1 = mix(c1, core_col.rgb, smoothstep(1.05, 1.90, x));
	COLOR = (age < 0.0) ? vec4(0.0) : vec4(c1 * clamp(x, 0.0, 1.4), opacity);
	}
}
"""
	const EDGE_SHADER := """
shader_type canvas_item;
uniform bool cheap_quality = false;
uniform float pulse = 0.0;
uniform vec4 col : source_color = vec4(1.0, 0.7, 0.2, 1.0);
void fragment(){
	float e = smoothstep(0.35, 1.0, length((UV - 0.5) * 1.35));
	COLOR = vec4(col.rgb, e * pulse * 0.7);
}
"""
	var storm: ColorRect
	var flare: ColorRect
	var corona: ColorRect
	var _flare_tween: Tween
	var _flare_age_tween: Tween
	var edge: ColorRect
	var hurt: ColorRect
	var warn_label: Label
	var warn_panel: PanelContainer
	var _warn_box: StyleBoxFlat
	var _warn_accent := Color(1.0, 0.8, 0.3)
	var toasts: VBoxContainer
	var wind: AudioStreamPlayer
	var sfx: AudioStreamPlayer
	var beep: AudioStreamPlayer
	var _storm_level := 0.0
	var _shake := 0.0
	var _warn_on := false
	var _warn_left := 0.0
	var _last_beep := -1
	var _t := 0.0
	var _storm_tween: Tween
	var suppressed := false   ## set by Polish's warning arbiter: a higher-priority alert is showing

	func _make_rect(code: String) -> ColorRect:
		var r := ColorRect.new()
		r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.color = Color.WHITE
		if code != "":
			var sh := Shader.new()
			sh.code = code
			var mat := ShaderMaterial.new()
			mat.shader = sh
			r.material = mat
		add_child(r)
		return r

	func _ready() -> void:
		layer = 60
		storm = _make_rect(STORM_SHADER)
		(storm.material as ShaderMaterial).set_shader_parameter("intensity", 0.0)
		storm.visible = false
		corona = _make_rect(SolarGas.SHADER)
		corona.visible = false
		flare = _make_rect(FLARE_SHADER)
		flare.visible = false
		edge = _make_rect(EDGE_SHADER)
		edge.visible = false
		hurt = _make_rect("")
		hurt.color = Color(1.0, 0.15, 0.05, 0.0)

		# Warning banner: centred HUD plate (navy body, accent stripe), cream text. The label's
		# visibility is the on/off flag; the plate follows it every frame.
		warn_panel = PanelContainer.new()
		warn_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		warn_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		warn_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
		warn_panel.offset_top = 150
		_warn_box = Polish.alert_plate(_warn_accent)
		warn_panel.add_theme_stylebox_override("panel", _warn_box)
		warn_panel.visible = false
		add_child(warn_panel)
		warn_label = Label.new()
		warn_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		warn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		warn_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		warn_label.add_theme_font_override("font", GameFont.get_font())
		warn_label.add_theme_font_size_override("font_size", 22)
		warn_label.add_theme_constant_override("line_spacing", 6)
		warn_label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.84))
		warn_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
		warn_label.add_theme_constant_override("shadow_offset_x", 2)
		warn_label.add_theme_constant_override("shadow_offset_y", 2)
		warn_label.visible = false
		warn_panel.add_child(warn_label)

		toasts = VBoxContainer.new()
		toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
		toasts.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
		toasts.grow_horizontal = Control.GROW_DIRECTION_BOTH
		toasts.grow_vertical = Control.GROW_DIRECTION_BEGIN
		toasts.offset_bottom = -70
		toasts.alignment = BoxContainer.ALIGNMENT_END
		add_child(toasts)

		wind = AudioStreamPlayer.new()
		wind.bus = &"Ambient"
		wind.stream = SynthSfx.wind_wav()
		wind.volume_db = -60.0
		add_child(wind)
		sfx = AudioStreamPlayer.new()
		sfx.bus = &"SFX"
		sfx.stream = SynthSfx.flare_wav()
		sfx.volume_db = -3.0
		add_child(sfx)
		beep = AudioStreamPlayer.new()
		beep.bus = &"SFX"
		beep.stream = SynthSfx.beep_wav()
		beep.volume_db = -8.0
		add_child(beep)
		if AudioServer.get_bus_index("SFX") != -1:
			sfx.bus = &"SFX"
			beep.bus = &"SFX"
		GameSettings.quality_changed.connect(_apply_quality)
		_apply_quality()

	func _apply_quality() -> void:
		# Web builds always use the cheap shader paths (full-screen fbm is too heavy for WebGL2 on most laptops).
		var cheap := GameSettings.reduced_detail() or GameSettings.mobile_quality() or OS.has_feature("web")
		(storm.material as ShaderMaterial).set_shader_parameter("cheap_quality", cheap)
		(flare.material as ShaderMaterial).set_shader_parameter("cheap_quality", cheap)
		(corona.material as ShaderMaterial).set_shader_parameter("flat_quality", GameSettings.ultra_enabled())
		(corona.material as ShaderMaterial).set_shader_parameter("noise_octaves", 2 if cheap else 5)

	func _process(delta: float) -> void:
		_t += delta
		if corona.visible:
			(corona.material as ShaderMaterial).set_shader_parameter("time", _t)
		var amount := (_storm_level * 2.2 + _shake) * GameSettings.shake_scale()
		_shake = maxf(0.0, _shake - delta * 22.0)
		var cam := get_viewport().get_camera_2d()
		if cam != null:
			cam.offset = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * amount if amount > 0.05 else Vector2.ZERO
		if storm.visible:
			(storm.material as ShaderMaterial).set_shader_parameter("gust", maxf(0.0, sin(_t * 0.8) * sin(_t * 0.37 + 1.0)))
		if _warn_on:
			var p := 0.5 + 0.5 * sin(_t * 7.0)
			_warn_box.border_color = _warn_accent.lerp(_warn_accent.darkened(0.6), 1.0 - p)
			(edge.material as ShaderMaterial).set_shader_parameter("pulse", 0.35 + 0.65 * p)
		warn_panel.visible = warn_label.visible and not suppressed
		if warn_panel.visible and not _warn_on:   # outage banner: slow accent pulse
			_warn_box.border_color = _warn_accent.lerp(_warn_accent.darkened(0.5), 0.5 + 0.5 * sin(_t * 3.0))
		if hurt.color.a > 0.0:
			hurt.color.a = maxf(0.0, hurt.color.a - delta * 1.6)
		_tick_meteor_warning(delta)

	# ---------------- storm
	func start_storm() -> void:
		storm.visible = true
		if _storm_tween != null:
			_storm_tween.kill()
		_storm_tween = create_tween().set_parallel(true)
		_storm_tween.tween_method(func(v: float) -> void:
			_storm_level = v
			(storm.material as ShaderMaterial).set_shader_parameter("intensity", v), _storm_level, 1.0, 2.5)
		wind.play()
		_storm_tween.tween_property(wind, "volume_db", -4.0, 2.5)

	func stop_storm() -> void:
		if _storm_tween != null:
			_storm_tween.kill()
		_storm_tween = create_tween().set_parallel(true)
		_storm_tween.tween_method(func(v: float) -> void:
			_storm_level = v
			(storm.material as ShaderMaterial).set_shader_parameter("intensity", v), _storm_level, 0.0, 3.0)
		_storm_tween.tween_property(wind, "volume_db", -60.0, 3.0)
		_storm_tween.chain().tween_callback(func() -> void:
			storm.visible = false
			wind.stop())

	# ---------------- flare
	func play_flare() -> void:
		if is_instance_valid(_flare_tween):
			_flare_tween.kill()
		corona.visible = true
		(corona.material as ShaderMaterial).set_shader_parameter("opacity", 0.0)
		var gas := corona.material as ShaderMaterial
		gas.set_shader_parameter("sun_aspect", Vector2.ONE)
		gas.set_shader_parameter("outer_uv", 1.95)
		gas.set_shader_parameter("time", 0.0)
		gas.set_shader_parameter("near_col", Color(1.0, 0.78, 0.32))
		gas.set_shader_parameter("mid_col", Color(1.0, 0.48, 0.12))
		gas.set_shader_parameter("far_col", Color(0.95, 0.28, 0.06))
		_t = 0.0
		_flare_tween = create_tween()
		_flare_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_flare_tween.tween_method(_set_flare_opacity, 0.0, 0.75, 1.75)
		_flare_tween.tween_interval(1.75)
		_flare_tween.tween_method(_set_flare_opacity, 0.75, 0.0, 1.75)
		_flare_tween.tween_callback(corona.hide)
		var mat := flare.material as ShaderMaterial
		mat.set_shader_parameter("strength", 1.0)
		mat.set_shader_parameter("core_col", Color(1.0, 1.0, 0.98))
		mat.set_shader_parameter("mid_col", Color(1.0, 0.85, 0.40))
		mat.set_shader_parameter("edge_col", Color(1.0, 0.58, 0.15))
		flare.visible = true
		# The hazard owner plays its exported/fallback flare sound once.
		_shake = 16.0
		if is_instance_valid(_flare_age_tween):
			_flare_age_tween.kill()
		mat.set_shader_parameter("age", 0.0)
		_flare_age_tween = create_tween()
		_flare_age_tween.tween_method(func(v: float) -> void: mat.set_shader_parameter("age", v), 0.0, 1.5, 5.25)
		_flare_age_tween.tween_callback(func() -> void:
			mat.set_shader_parameter("age", -1.0)
			flare.visible = false)

	func _set_flare_opacity(value: float) -> void:
		(corona.material as ShaderMaterial).set_shader_parameter("opacity", value)
		(flare.material as ShaderMaterial).set_shader_parameter("opacity", value)

	func set_warn_accent(col: Color) -> void:
		_warn_accent = col
		if _warn_box != null:
			_warn_box.border_color = col

	func show_warning(on: bool) -> void:
		_warn_on = on
		warn_label.visible = on
		edge.visible = on
		_last_beep = -1

	func set_warning(left: float) -> void:
		var s := maxi(0, int(ceil(left)))
		warn_label.text = "SOLAR FLARE IN %d" % s
		if s != _last_beep:
			_last_beep = s
			beep.pitch_scale = 1.0 + (8 - s) * 0.05
			beep.play()

	## Lights die: a short dark dip over the whole screen.
	func blackout() -> void:
		hurt.color = Color(0.0, 0.0, 0.02, 0.85)

	var _meteor_left := 0.0
	var _meteor_beep := 0.0
	func meteor_warning(sec: float) -> void:
		_meteor_left = sec
		_meteor_beep = 0.0
		(edge.material as ShaderMaterial).set_shader_parameter("col", Color(1.0, 0.22, 0.12))
		set_warn_accent(Color(1.0, 0.45, 0.32))
		warn_label.text = "METEOR SHOWER INBOUND"
		show_warning(true)

	func _tick_meteor_warning(delta: float) -> void:
		if _meteor_left <= 0.0:
			return
		_meteor_left -= delta
		_meteor_beep -= delta
		if _meteor_beep <= 0.0 and _meteor_left > 0.3:
			_meteor_beep = 0.9
			GameAudio.sfx("meteor_alarm", -6.0, 0.0, 0.0)
		if _meteor_left <= 0.0:
			_end_meteor_warning()

	func _end_meteor_warning() -> void:
		_meteor_left = 0.0
		show_warning(false)
		(edge.material as ShaderMaterial).set_shader_parameter("col", Color(1.0, 0.7, 0.2))
		set_warn_accent(Color(1.0, 0.8, 0.3))

	func stop_all() -> void:
		_end_meteor_warning()
		if is_instance_valid(_flare_age_tween):
			_flare_age_tween.kill()
		_set_flare_opacity(0.0)
		if is_instance_valid(_flare_tween):
			_flare_tween.kill()
		corona.hide()
		hurt.color.a = 0.0
		for toast_panel in toasts.get_children():
			toast_panel.queue_free()
		show_warning(false)
		if _storm_tween != null:
			_storm_tween.kill()
		_storm_level = 0.0
		_shake = 0.0
		storm.visible = false
		(storm.material as ShaderMaterial).set_shader_parameter("intensity", 0.0)
		flare.visible = false
		(flare.material as ShaderMaterial).set_shader_parameter("age", -1.0)
		wind.stop()
		var cam := get_viewport().get_camera_2d()
		if cam != null:
			cam.offset = Vector2.ZERO

	## Hazard messages go to the shared Notify feed. "Title! Body" / "Title. Body" splits into a card.
	func toast(msg: String, col: Color) -> void:
		var kind := "info"
		if col == RED:
			kind = "danger"
		elif col == ORANGE or col == AMBER:
			kind = "warn"
		elif col == CYAN:
			kind = "good"
		var cut := -1
		for ch in ["!", "."]:
			var i := msg.find(ch)
			if i > 0 and (cut < 0 or i < cut):
				cut = i
		var title := msg.substr(0, cut).to_upper() if cut > 0 else msg.to_upper()
		var body := msg.substr(cut + 1).strip_edges() if cut > 0 else ""
		Notify.push(title, body, kind)

	func _old_toast(msg: String, col: Color) -> void:
		var p := PanelContainer.new()
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_theme_stylebox_override("panel", Polish.alert_plate(col))
		p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var l := Label.new()
		l.text = msg
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = minf(680.0, get_viewport().get_visible_rect().size.x - 84.0)
		l.add_theme_font_override("font", GameFont.get_font())
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", 16)
		l.add_theme_color_override("font_color", Color(1.0, 0.95, 0.84))
		l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
		l.add_theme_constant_override("shadow_offset_x", 2)
		l.add_theme_constant_override("shadow_offset_y", 2)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_child(l)
		toasts.add_child(p)
		p.modulate.a = 0.0
		var tw := p.create_tween()
		tw.tween_property(p, "modulate:a", 1.0, 0.18)
		tw.tween_interval(4.5)
		tw.tween_property(p, "modulate:a", 0.0, 0.5)
		tw.tween_callback(p.queue_free)
