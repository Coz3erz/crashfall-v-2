# CHANGELOG (2026-11-16): 7 days; shop item limits (MAX label, Solar Panel 2, Med Kit 5); web builds render at a fixed viewport size and use cheap shaders / fewer wind particles.
# Previous: Cargo bounce rework. Higher arc, calibrated flight time, forward overshoot, 2 big bounces with horizontal momentum, short ground slide.
extends Node2D

@export_group("Music & Audio")
@export var background_music: AudioStream
@export var music_volume_db: float = -8.0
@export var wind_sfx: AudioStream
@export var wind_volume_db: float = -6.0

@export_group("Transition SFX")
@export var shutter_close_sfx: AudioStream
@export var shutter_open_sfx: AudioStream
@export var card_slam_sfx: AudioStream
@export var card_type_sfx: AudioStream
@export var card_out_sfx: AudioStream
@export var timer_start_sfx: AudioStream
@export var transition_sfx_volume_db: float = -4.0

@export_group("Days")
@export_file("*.tscn") var win_scene: String = ""
@export var total_days: int = 7
@export var day_length: float = 240.0
@export var debug_mode: bool = false

@onready var build_camera: Camera2D = $BuildCamera
@onready var player: CharacterBody2D = $Player
@onready var rover: Node2D = $Rover

var shop_layer: CanvasLayer
var day_loop: DayLoop
var shop_terminal: SupplyShop
var music_player: AudioStreamPlayer

var outside_trigger: Area2D
var outside_mars_area: Area2D
var wind_particles: MarsWindRenderer
var wind_player: AudioStreamPlayer
var mars_bounds_rect: Rect2 = Rect2(-1000, -1000, 2000, 2000)
var is_teleporting: bool = false
var _ignore_outside_trigger: bool = false
var _ignore_mars_trigger: bool = false
var crate: Node2D = null              ## the current SupplyCrate, if one is on the map
var _rover_stable := false            ## true once the ROVER phase has a landed-crate checkpoint
static var _music_cache: AudioStreamWAV   ## synthesized fallback music survives day reloads
static var _wind_cache: AudioStreamWAV

class SupplyCrate extends Node2D:
	signal landed
	signal picked_up

	const INTERACT_RADIUS := 85.0
	const GRAVITY := 560.0            # Mars: floatier arc than Earth
	const BOUNCE_RESTITUTION := 0.32
	const HORIZONTAL_DAMP := 0.6
	const MAX_BOUNCES := 1
	const PX := 4.0                   # one art pixel = 4 world units
	const BOUNCE_THRESHOLD := 95.0

	var player_ref: CharacterBody2D
	var is_airborne: bool = false
	var is_landed: bool = false
	var is_collected: bool = false
	var player_in_range: bool = false
	var time: float = 0.0

	var z_height: float = 0.0
	var vel_z: float = 0.0
	var vel_xy: Vector2 = Vector2.ZERO
	var box_rot: float = 0.0
	var rot_speed: float = 0.0
	var box_scale: Vector2 = Vector2.ONE
	var bounce_count: int = 0
	var dust_rings: Array[Dictionary] = []
	var is_sliding: bool = false
	var _slide_vel: Vector2 = Vector2.ZERO
	var _ft := 0.0
	var _fdur := 1.0
	var _famp := 0.0

	var pickup_sfx: AudioStreamPlayer
	var thud_sfx: AudioStreamPlayer
	static var _pickup_wav: AudioStreamWAV   ## synthesized once per session, not per crate
	static var _thud_wav: AudioStreamWAV

	var body_style: StyleBoxFlat
	var lid_style: StyleBoxFlat
	var core_style: StyleBoxFlat
	var tag_style_near: StyleBoxFlat
	var tag_style_far: StyleBoxFlat

	func _ready() -> void:
		z_index = 18
		_init_styles()
		pickup_sfx = AudioStreamPlayer.new()
		pickup_sfx.bus = &"SFX"
		pickup_sfx.volume_db = -6.0
		if AudioServer.get_bus_index("SFX") != -1:
			pickup_sfx.bus = &"SFX"
		if _pickup_wav == null:
			_pickup_wav = _make_pickup_wav()
		pickup_sfx.stream = _pickup_wav
		add_child(pickup_sfx)

		thud_sfx = AudioStreamPlayer.new()
		thud_sfx.bus = &"SFX"
		thud_sfx.volume_db = -5.0
		if AudioServer.get_bus_index("SFX") != -1:
			thud_sfx.bus = &"SFX"
		if _thud_wav == null:
			_thud_wav = _make_thud_wav()
		thud_sfx.stream = _thud_wav
		add_child(thud_sfx)

	func _init_styles() -> void:
		body_style = StyleBoxFlat.new()
		body_style.bg_color = Color(0.14, 0.17, 0.22)
		body_style.border_color = Color(0.06, 0.08, 0.11)
		body_style.set_border_width_all(2)
		body_style.set_corner_radius_all(6)

		lid_style = StyleBoxFlat.new()
		lid_style.bg_color = Color(0.24, 0.28, 0.35)
		lid_style.border_color = Color(0.38, 0.44, 0.52)
		lid_style.set_border_width_all(1)
		lid_style.set_corner_radius_all(5)

		core_style = StyleBoxFlat.new()
		core_style.bg_color = Color(0.05, 0.12, 0.18)
		core_style.border_color = Color(0.25, 0.85, 1.0)
		core_style.set_border_width_all(1)
		core_style.set_corner_radius_all(3)

		tag_style_near = StyleBoxFlat.new()
		tag_style_near.bg_color = Color(0.04, 0.10, 0.08, 0.96)
		tag_style_near.border_color = Color(0.42, 1.0, 0.55, 0.95)
		tag_style_near.set_border_width_all(2)
		tag_style_near.set_corner_radius_all(8)

		tag_style_far = StyleBoxFlat.new()
		tag_style_far.bg_color = Color(0.04, 0.08, 0.14, 0.92)
		tag_style_far.border_color = Color(1.0, 0.85, 0.32, 0.85)
		tag_style_far.set_border_width_all(2)
		tag_style_far.set_corner_radius_all(8)

	## Restore-only: a crate already sitting on the ground (no flight, no thud).
	func place_landed(pos: Vector2, p: CharacterBody2D) -> void:
		player_ref = p
		global_position = pos
		z_height = 0.0
		is_airborne = false
		is_sliding = false
		is_landed = true
		box_scale = Vector2.ONE
		box_rot = 0.0
		landed.emit()   # releases any launch_from_rover waiter (it then sees a stale generation)

	func launch_from_rover(rover_ground_pos: Vector2, head_height: float, target_pos: Vector2, p: CharacterBody2D) -> void:
		player_ref = p
		global_position = rover_ground_pos
		z_height = -absf(head_height)

		# Stronger upward launch so the arc reads clearly.
		var v0 := 330.0
		vel_z = -v0

		# Compute actual time in air for this launch so horizontal velocity
		# is calibrated, then aim PAST the target so the crate travels forward
		# and settles after bouncing/sliding.
		var g := GRAVITY
		var start_h := absf(z_height)
		var t_land := (v0 + sqrt(v0 * v0 + 2.0 * g * start_h)) / g

		var direction := target_pos - rover_ground_pos
		var dist := direction.length()
		var overshoot := 40.0
		var aimed := target_pos
		if dist > 0.01:
			aimed = target_pos + (direction / dist) * overshoot
		vel_xy = (aimed - rover_ground_pos) / maxf(t_land, 0.01)

		box_rot = 0.0
		rot_speed = 0.0
		_ft = 0.0
		_fdur = t_land
		_famp = 0.55 * (1.0 if direction.x >= 0.0 else -1.0)
		box_scale = Vector2(0.55, 1.25)
		bounce_count = 0
		is_airborne = true
		is_landed = false
		is_sliding = false
		_slide_vel = Vector2.ZERO

		await landed

	func _process(delta: float) -> void:
		time += delta

		for i in range(dust_rings.size() - 1, -1, -1):
			var d: Dictionary = dust_rings[i]
			d["age"] += delta
			if d["age"] >= d["life"]:
				dust_rings.remove_at(i)

		if is_airborne:
			_step_bounce_physics(delta)
		elif is_sliding:
			_step_slide(delta)

		box_scale = box_scale.lerp(Vector2.ONE, 1.0 - exp(-10.0 * delta))
		if not is_airborne:
			box_rot = lerpf(box_rot, 0.0, 1.0 - exp(-8.0 * delta))

		if is_landed and not is_collected and player_ref != null and is_instance_valid(player_ref):
			player_in_range = global_position.distance_to(player_ref.global_position) <= INTERACT_RADIUS
		else:
			player_in_range = false

		queue_redraw()

	func _step_bounce_physics(delta: float) -> void:
		global_position += vel_xy * delta
		vel_z += GRAVITY * delta
		z_height += vel_z * delta
		_ft += delta
		box_rot = _famp * sin(clampf(_ft / maxf(_fdur, 0.01), 0.0, 1.0) * PI)   # tips forward, levels out for touchdown

		if z_height < 0.0:
			var air_stretch := clampf(absf(vel_z) / 550.0, 0.0, 0.24)
			box_scale = box_scale.lerp(Vector2(1.0 - air_stretch * 0.5, 1.0 + air_stretch), 0.35)
		else:
			z_height = 0.0
			bounce_count += 1
			var impact_speed := absf(vel_z)

			if impact_speed > BOUNCE_THRESHOLD and bounce_count <= MAX_BOUNCES:
				# Realistic vertical damping, keep more horizontal momentum.
				vel_z = -impact_speed * BOUNCE_RESTITUTION
				vel_xy *= HORIZONTAL_DAMP
				_ft = 0.0
				_fdur = 2.0 * absf(vel_z) / GRAVITY
				_famp *= -0.35

				var squash := clampf(impact_speed / 500.0, 0.12, 0.34)
				box_scale = Vector2(1.0 + squash, 1.0 - squash * 0.72)
				_spawn_impact_dust(clampf(impact_speed / 440.0, 0.3, 0.9))

				if thud_sfx != null:
					thud_sfx.volume_db = lerpf(-14.0, -3.0, clampf(impact_speed / 500.0, 0.0, 1.0))
					thud_sfx.pitch_scale = randf_range(0.9, 1.05) + float(bounce_count) * 0.1
					thud_sfx.play()
			else:
				# Settle into a short ground slide so motion resolves naturally
				# instead of stopping dead.
				z_height = 0.0
				vel_z = 0.0
				_slide_vel = vel_xy * 0.55
				vel_xy = Vector2.ZERO
				rot_speed = 0.0
				box_scale = Vector2(1.1, 0.9)
				_spawn_impact_dust(0.35)

				if thud_sfx != null:
					thud_sfx.volume_db = -6.0
					thud_sfx.pitch_scale = 0.92
					thud_sfx.play()

				is_airborne = false
				is_sliding = true
				is_landed = true
				landed.emit()

	func _step_slide(delta: float) -> void:
		if _slide_vel.length() < 4.0:
			is_sliding = false
			_slide_vel = Vector2.ZERO
			rot_speed = 0.0
			return

		global_position += _slide_vel * delta
		_slide_vel = _slide_vel.move_toward(Vector2.ZERO, 380.0 * delta)

		rot_speed = move_toward(rot_speed, 0.0, delta * 8.0)
		box_rot = lerpf(box_rot, 0.0, clampf(delta * 6.0, 0.0, 1.0))
		box_scale = box_scale.lerp(Vector2.ONE, 1.0 - exp(-14.0 * delta))

	func _spawn_impact_dust(strength: float) -> void:
		if not GameSettings.particles_enabled():
			return
		for i in range(6):
			var ang := TAU * float(i) / 6.0 + randf_range(-0.3, 0.3)
			dust_rings.append({
				"origin": global_position,
				"dir": Vector2(cos(ang), sin(ang) * 0.65),
				"dist": randf_range(18.0, 34.0) * strength,
				"size": randf_range(5.0, 9.0) * strength,
				"age": 0.0,
				"life": randf_range(0.32, 0.52)
			})

	func _unhandled_input(event: InputEvent) -> void:
		if not is_landed or is_collected or player_ref == null or not is_instance_valid(player_ref):
			return
		if "input_locked" in player_ref and player_ref.input_locked:
			return

		var pressed_e: bool = event.is_action_pressed("interact") or (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_E)
		if pressed_e and global_position.distance_to(player_ref.global_position) <= INTERACT_RADIUS:
			get_viewport().set_input_as_handled()
			_collect()

	func _collect() -> void:
		if is_collected:
			return
		is_collected = true
		GameManager.deliver_pending_supplies()
		SaveManager.request_checkpoint("crate")
		if pickup_sfx != null:
			pickup_sfx.play()
		if player_ref.has_method("_flash_hint"):
			player_ref.call("_flash_hint", "Cargo collected! Walk up into the base to start building!", Color(0.42, 1.0, 0.55))
		if player_ref.has_method("_pop"):
			player_ref.call("_pop", -0.18)
		picked_up.emit()

		var tw := create_tween().set_parallel(true)
		tw.tween_property(self, "scale", Vector2(1.45, 1.45), 0.22)
		tw.tween_property(self, "modulate:a", 0.0, 0.22)
		await tw.finished
		queue_free()

	## Pixel cell helper: draws an art pixel (PX world units) at grid coords.
	func _p(x: float, y: float, w: float, h: float, c: Color) -> void:
		draw_rect(Rect2(x * PX, y * PX, w * PX, h * PX), c)

	func _draw() -> void:
		var pulse := 0.5 + 0.5 * sin(time * 5.5)
		var blink := int(time * 3.0) % 2 == 0
		# dust: square pixel puffs
		for d in (dust_rings if GameSettings.particles_enabled() else []):
			var t01: float = clampf(d["age"] / d["life"], 0.0, 1.0)
			var e: float = 1.0 - pow(1.0 - t01, 2.5)
			var lo: Vector2 = d["origin"] - global_position
			var pp: Vector2 = lo + (d["dir"] as Vector2) * (float(d["dist"]) * e) + Vector2(0, 8)
			var sz: float = snappedf(float(d["size"]) * (0.8 + 0.6 * e), PX)
			draw_rect(Rect2(pp.snapped(Vector2(PX, PX)) - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), Color(0.78, 0.48, 0.32, (1.0 - t01) * 0.6))
		# shadow: stepped pixel ellipse that shrinks with height
		var sh := clampf(1.0 + z_height / 140.0, 0.35, 1.0)
		var sw := snappedf(44.0 * sh * box_scale.x, PX)
		draw_rect(Rect2(-sw * 0.5, 12, sw, PX * 2), Color(0, 0, 0, 0.45 * sh))
		draw_rect(Rect2(-sw * 0.5 + PX, 12 - PX, sw - PX * 2, PX), Color(0, 0, 0, 0.3 * sh))
		draw_rect(Rect2(-sw * 0.5 + PX, 12 + PX * 2, sw - PX * 2, PX), Color(0, 0, 0, 0.3 * sh))
		# pickup marker: dashed pixel square corners
		if is_landed and not is_collected:
			var rc := Color(0.55, 1.0, 0.55) if player_in_range else Color(1.0, 0.72, 0.3)
			rc.a = 0.6 + 0.4 * pulse
			var hs := snappedf(36.0 + (4.0 if player_in_range else 0.0) + (PX if blink else 0.0), PX)
			for sx: float in [-1.0, 1.0]:
				for sy: float in [-1.0, 1.0]:
					var cx := sx * hs
					var cy := sy * hs * 0.7 + 2.0
					draw_rect(Rect2(cx - (PX * 3 if sx > 0 else 0.0), cy, PX * 3, PX), rc)
					draw_rect(Rect2(cx - (PX if sx > 0 else 0.0), cy - (PX * 2 if sy > 0 else 0.0), PX, PX * 3), rc)
		# crate body (11 x 9 art px), rotated/squashed around its base
		draw_set_transform(Vector2(0, 12.0 + snappedf(z_height, PX)), box_rot, box_scale)
		var ox := -5.5
		var oy := -9.0
		var dark := Color(0.16, 0.12, 0.11)
		var steel := Color(0.36, 0.33, 0.33)
		var steel_hi := Color(0.55, 0.5, 0.47)
		var orange := Color(0.86, 0.42, 0.16)
		var orange_hi := Color(1.0, 0.62, 0.3)
		var orange_dk := Color(0.55, 0.24, 0.1)
		_p(ox, oy, 11, 9, dark)                       # outline
		_p(ox + 1, oy + 1, 9, 7, orange)              # panel
		_p(ox + 1, oy + 1, 9, 1, orange_hi)           # top light
		_p(ox + 1, oy + 7, 9, 1, orange_dk)           # bottom shade
		_p(ox + 9, oy + 2, 1, 5, orange_dk)           # right shade
		_p(ox + 1, oy + 4, 9, 1, steel)               # strap
		_p(ox + 5, oy + 1, 1, 7, steel)               # strap
		_p(ox + 5, oy + 4, 1, 1, steel_hi)            # strap buckle
		for c in [Vector2(1, 1), Vector2(9, 1), Vector2(1, 7), Vector2(9, 7)]:
			_p(ox + c.x, oy + c.y, 1, 1, steel_hi)     # corner rivets
		_p(ox + 2, oy + 2, 2, 1, Color(0.95, 0.85, 0.6))   # hazard label
		_p(ox + 7, oy + 2, 1, 1, Color(0.4, 1.0, 0.5) if blink else Color(0.15, 0.4, 0.2))   # status LED
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		# prompt: pixel font on a hard-edged plate
		if is_landed and not is_collected:
			var msg := ("%s  GRAB CARGO" % InputSupport.label("interact")) if player_in_range else ("WALK HERE (%s)" % InputSupport.movement_label())
			var col := Color(0.55, 1.0, 0.7) if player_in_range else Color(1.0, 0.72, 0.3)
			PixelKit.plate(self, Vector2(0, -52.0 - (PX if blink else 0.0)), msg, col)

	func _make_thud_wav() -> AudioStreamWAV:
		var rate := 22050
		var samples := int(rate * 0.12)
		var data := PackedByteArray()
		data.resize(samples * 2)
		var lp := 0.0
		for i in range(samples):
			var t := float(i) / float(rate)
			var env := exp(-t * 36.0)
			var body_boom := sin(t * TAU * lerpf(145.0, 48.0, clampf(t / 0.09, 0.0, 1.0))) * 0.75
			var clank := sin(t * TAU * 380.0) * exp(-t * 75.0) * 0.25
			lp += 0.25 * (randf_range(-0.4, 0.4) - lp)
			var s := (body_boom + clank + lp) * env
			var pcm := int(clampf(s, -1.0, 1.0) * 32767.0)
			data[i * 2] = pcm & 0xFF
			data[i * 2 + 1] = (pcm >> 8) & 0xFF
		var wav := AudioStreamWAV.new()
		wav.format = AudioStreamWAV.FORMAT_16_BITS
		wav.mix_rate = rate
		wav.data = data
		return wav

	func _make_pickup_wav() -> AudioStreamWAV:
		var rate := 22050
		var samples := int(rate * 0.16)
		var data := PackedByteArray()
		data.resize(samples * 2)
		for i in range(samples):
			var t := float(i) / float(rate)
			var freq := 520.0 if t < 0.08 else 780.0
			var env := exp(-fmod(t, 0.08) * 32.0)
			var s := sin(t * TAU * freq) * env * 0.75
			var pcm := int(clampf(s, -1.0, 1.0) * 32767.0)
			data[i * 2] = pcm & 0xFF
			data[i * 2 + 1] = (pcm >> 8) & 0xFF
		var wav := AudioStreamWAV.new()
		wav.format = AudioStreamWAV.FORMAT_16_BITS
		wav.mix_rate = rate
		wav.data = data
		return wav

class MarsWindRenderer extends Node2D:
	var _quality_count := -1

	func _ready() -> void:
		GameSettings.quality_changed.connect(_apply_quality)
		_apply_quality()

	func _apply_quality() -> void:
		setup(bounds)
		visible = GameSettings.particles_enabled()
		set_process(visible)
		queue_redraw()
	var particles: Array[Dictionary] = []
	var time: float = 0.0
	var active: bool = false
	var alpha_fade: float = 0.0
	var bounds: Rect2 = Rect2(-1000, -1000, 2000, 2000)

	func setup(area_bounds: Rect2) -> void:
		bounds = area_bounds
		z_index = 40
		# Web builds use the low particle count (CPU-drawn particles are slow in WASM).
		var low := GameSettings.mobile_quality() or OS.has_feature("web")
		var count := (60 if low else 260) if GameSettings.particles_enabled() else 0
		if count == _quality_count:
			return
		_quality_count = count
		particles.clear()
		for i in range(count):
			particles.append({
				"pos": Vector2(
					randf_range(bounds.position.x, bounds.end.x),
					randf_range(bounds.position.y, bounds.end.y)
				),
				"speed": randf_range(160.0, 340.0),
				"drift": randf_range(-25.0, 25.0),
				"size": randf_range(1.4, 3.4),
				"len": randf_range(14.0, 38.0),
				"alpha": randf_range(0.14, 0.38),
				"phase": randf() * TAU
			})

	func _process(delta: float) -> void:
		var target_a: float = 1.0 if active else 0.0
		if target_a == 0.0 and alpha_fade <= 0.001:
			return
		alpha_fade = move_toward(alpha_fade, target_a, delta * 1.5)
		if alpha_fade <= 0.001:
			# Clear the last retained draw commands when the fade finishes.
			queue_redraw()
			return

		time += delta
		for p in particles:
			var pos: Vector2 = p["pos"]
			var gust: float = 1.0 + 0.3 * sin(time * 1.4 + p["phase"])
			pos.x += p["speed"] * gust * delta
			pos.y += (p["drift"] + sin(time * 2.2 + p["phase"]) * 18.0) * delta

			var pl := get_tree().get_first_node_in_group("player") as Node2D
			if pl != null and "is_outside" in pl and pl.is_outside and not bounds.has_point(pl.global_position):
				bounds.position = pl.global_position - bounds.size * 0.5   # the wind follows you across the plain
			if pos.x > bounds.end.x + 50.0:
				pos.x = bounds.position.x - 50.0
				pos.y = randf_range(bounds.position.y, bounds.end.y)
			if pos.y > bounds.end.y + 30.0:
				pos.y = bounds.position.y - 30.0
			elif pos.y < bounds.position.y - 30.0:
				pos.y = bounds.end.y + 30.0
			p["pos"] = pos
		queue_redraw()

	func _draw() -> void:
		if alpha_fade <= 0.001:
			return
		for p in particles:
			var pos: Vector2 = p["pos"]
			var a: float = p["alpha"] * alpha_fade
			var streak_col := Color(0.88, 0.52, 0.34, a * 0.65)
			var grain_col := Color(0.95, 0.64, 0.44, a)
			draw_line(pos - Vector2(p["len"], 0.0), pos, streak_col, p["size"] * 0.7, true)
			draw_circle(pos, p["size"], grain_col)

func _apply_transition_sfx() -> void:
	day_loop.sfx_volume_db = transition_sfx_volume_db
	day_loop.sfx_card_slam = card_slam_sfx
	day_loop.sfx_type = card_type_sfx
	day_loop.sfx_card_out = card_out_sfx
	day_loop.sfx_timer_start = timer_start_sfx
	var tm = get_node_or_null("/root/Transition")
	if tm != null and "sfx_close" in tm:
		tm.sfx_volume_db = transition_sfx_volume_db
		tm.sfx_close = shutter_close_sfx
		tm.sfx_open = shutter_open_sfx

func _ready() -> void:
	GameAudio.set_menu_music(false)
	# Web: render at the fixed base viewport size and scale up. Full-screen pixel shaders
	# are the main cost in browsers, and this keeps the pixel count constant.
	if OS.has_feature("web"):
		get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	GameManager.total_days = total_days
	GameManager.day_length = day_length
	day_loop = DayLoop.new()
	day_loop.win_scene = win_scene
	day_loop.debug_mode = debug_mode
	_apply_transition_sfx()
	add_child(day_loop)
	GameManager.current_phase = GameManager.Phase.BUILD
	build_camera.enabled = true
	if rover != null:
		rover.visible = false
	_setup_background_music()
	_setup_mars_zones_and_walls()
	_setup_wind_effects()
	_spawn_breaker()
	_spawn_benches()
	if outside_mars_area != null:
		_dress_facility()
		var plain := OutsideWorld.new()
		plain.name = "OutsideWorld"
		plain.origin = _outside_spawn() + Vector2(0.0, 200.0)
		add_child(plain)
		Field.outside = plain
		Field.spawn_garden(self, _outside_spawn())
	var snap: RunSnapshot = SaveManager.pending_resume
	SaveManager.pending_resume = null
	SaveManager.attach_world(self)
	Journal.on_day_start()
	TestMode.apply_view()
	if TestMode.active and TestMode.skip_morning:
		TestMode.quick_start(self)
		return
	if snap != null and snap.phase != "BUILD":
		await _resume_run(snap)
		return
	SaveManager.request_checkpoint("day_start")
	await day_loop.play_intro()
	if day_loop._leaving:
		return
	_build_shop_ui()
	await day_loop.reveal()
	if day_loop._leaving:
		return
	if Journal.died:   # the journal only reports after a death
		Journal.died = false
		Journal.present()

func _exit_tree() -> void:
	SaveManager.detach_world(self)

# ---------------------------------------------------------------- save / resume
## Phase name for SaveManager, or "" when the world is mid-transition and must not be captured.
func checkpoint_phase() -> String:
	if day_loop == null or day_loop.ended or day_loop._leaving:
		return ""
	match GameManager.current_phase:
		GameManager.Phase.BUILD:
			return "BUILD"
		GameManager.Phase.ROVER:
			return "ROVER" if _rover_stable else ""
		GameManager.Phase.SURVIVE:
			return "SURVIVE" if day_loop.running and day_loop.time_left > 0.5 else ""
	return ""

func _outside_spawn() -> Vector2:
	if outside_mars_area != null:
		var mars_rect: Rect2 = _get_area_global_rect(outside_mars_area)
		return Vector2(mars_rect.get_center().x, mars_rect.end.y + 48.0)
	return Vector2(320, 600)

func crate_drop_pos() -> Vector2:
	return _outside_spawn() + Vector2(0.0, 220.0)

## Restore-only player placement: no spawn burst, input stays locked until the reveal ends.
func restore_player(pos: Vector2, outside: bool) -> void:
	build_camera.enabled = false
	_ignore_mars_trigger = true
	_ignore_outside_trigger = true
	player.enable_player(true)
	player.set_input_locked(true)
	player.global_position = pos
	player.set_outside_mode(outside, mars_bounds_rect if outside else Rect2())
	if player.player_camera != null:
		player.player_camera.reset_smoothing()
	wind_particles.active = outside
	if outside:
		wind_player.volume_db = wind_volume_db
		wind_player.play()
	SceneDelay.timer(self, 0.3, false).timeout.connect(func() -> void:
		_ignore_mars_trigger = false
		_ignore_outside_trigger = false)

func _resume_run(snap: RunSnapshot) -> void:
	if snap.phase == "ROVER":
		snap.player_state = {"pos": RunSnapshot.arr(_outside_spawn()), "outside": true}
	SaveManager.restore_run(self, snap)
	if str(snap.delivery_state.get("crate", "none")) == "landed":
		crate = SupplyCrate.new()
		add_child(crate)
		crate.place_landed(RunSnapshot.vec(snap.delivery_state.get("pos"), crate_drop_pos()), player)
		crate.tree_exited.connect(func() -> void: crate = null)
	day_loop.time_left = clampf(snap.time_left, 1.0, GameManager.day_length) if snap.phase == "SURVIVE" else GameManager.day_length
	_rover_stable = true
	await day_loop.play_intro()
	if day_loop._leaving:
		return
	await day_loop.reveal()
	if day_loop._leaving:
		return
	if snap.phase == "SURVIVE":
		var secs := int(ceil(day_loop.time_left))
		await day_loop.banner("WELCOME BACK", "%d:%02d left until sunrise. Pick up where you left off." % [secs / 60, secs % 60], Color(0.4, 0.92, 1.0), 2.0)
	if day_loop._leaving:
		return
	GameManager.current_phase = GameManager.Phase.SURVIVE
	day_loop.start_timer()
	player.set_input_locked(false)
	SaveManager.request_checkpoint("resumed")

## The breaker pole stands just outside, right of the exit door (Power Outage reset).
func _spawn_breaker() -> void:
	if outside_mars_area == null:
		return
	var b := Breaker.new()
	b.name = "BreakerPole"
	add_child(b)
	b.global_position = _outside_spawn() + Vector2(250.0, 20.0)
	b.anchor = _outside_spawn() + Vector2(128.0, -52.0)

## ONE field journal, on the first bench in the base. Its 2x2 tileset bench is erased and replaced by the
## JournalBench sprite (which brings its own collider), so there is never a second book.
const BENCH_LEFT := Vector2i(13, 3)
const BENCH_RIGHT := Vector2i(14, 3)
func _spawn_benches() -> void:
	var tm := get_node_or_null("spacestation_layer_2") as TileMapLayer
	if tm == null:
		return
	var cells := tm.get_used_cells()
	cells.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x < b.x if a.y == b.y else a.y < b.y)
	for c in cells:
		if tm.get_cell_source_id(c) == 2 and tm.get_cell_atlas_coords(c) == BENCH_LEFT \
				and tm.get_cell_atlas_coords(c + Vector2i(1, 0)) == BENCH_RIGHT:
			for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
				if d.y == 0 or tm.get_cell_source_id(c + d) == 2:
					tm.erase_cell(c + d)
			var bench := JournalBench.new()
			add_child(bench)
			bench.global_position = tm.to_global(tm.map_to_local(c)) - Vector2(32.0, 32.0)
			return

func _setup_background_music() -> void:
	music_player = AudioStreamPlayer.new()
	music_player.bus = &"Music"
	music_player.name = "BackgroundMusicPlayer"
	music_player.volume_db = music_volume_db
	if AudioServer.get_bus_index("Music") != -1:
		music_player.bus = &"Music"

	# ONLY two tracks in game, taking turns: the user's ambience + the original title track.
	var tracks: Array = []
	if background_music != null:
		tracks.append(background_music)
	if ResourceLoader.exists(OLD_TRACK):
		tracks.append(load(OLD_TRACK))
	if tracks.size() >= 2:
		var i := [0]
		music_player.stream = _no_loop(tracks[0])
		music_player.finished.connect(func():
			if is_instance_valid(music_player):
				i[0] = (i[0] + 1) % tracks.size()
				music_player.stream = _no_loop(tracks[i[0]])
				music_player.play())
		add_child(music_player)
		music_player.play()
		return
	if background_music != null:
		var st := background_music.duplicate()
		if "loop" in st:
			st.loop = true
		elif st is AudioStreamWAV:
			(st as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
		music_player.stream = st
	else:
		# Fallback is slow to generate (esp. on web). Assign background_music in the Inspector to skip it.
		if _music_cache == null:
			_music_cache = _generate_space_music_loop_wav()
		music_player.stream = _music_cache

	music_player.finished.connect(func():
		if is_instance_valid(music_player):
			music_player.play()
	)
	add_child(music_player)
	music_player.play()

const OLD_TRACK := "res://sounds/music/cozy-music-complete-lite/ogg/late-night-study.ogg"

func _no_loop(s: AudioStream) -> AudioStream:
	var st: AudioStream = s.duplicate()
	if "loop" in st:
		st.loop = false
	return st

func _generate_space_music_loop_wav() -> AudioStreamWAV:
	var mix_rate: int = 22050
	var duration: float = 8.0
	var samples: int = int(mix_rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)

	var freqs := [110.0, 164.81, 220.0, 261.63, 329.63]
	for i in range(samples):
		var t: float = float(i) / float(mix_rate)
		var pad: float = 0.0
		for f_idx in range(freqs.size()):
			var f: float = freqs[f_idx]
			var lfo: float = 0.65 + 0.35 * sin(t * TAU * 0.25 + float(f_idx) * 1.3)
			pad += sin(t * TAU * f) * lfo * (0.22 / float(f_idx + 1))
		var pulse_arp: float = sin(t * TAU * (440.0 if int(t * 2.0) % 2 == 0 else 329.63)) * exp(-fmod(t * 2.0, 1.0) * 6.5) * 0.12
		var sample: float = clampf(pad + pulse_arp, -1.0, 1.0)
		var pcm: int = int(sample * 32767.0)
		data[i * 2] = pcm & 0xFF
		data[i * 2 + 1] = (pcm >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = mix_rate
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = samples
	wav.stereo = false
	wav.data = data
	return wav

func _build_shop_ui() -> void:
	shop_layer = CanvasLayer.new()
	shop_layer.layer = 10
	add_child(shop_layer)

	shop_terminal = SupplyShop.new()
	shop_terminal.deploy_confirmed.connect(_on_confirm_delivery)
	shop_layer.add_child(shop_terminal)

func _on_confirm_delivery() -> void:
	_start_rover_transition()

func _setup_mars_zones_and_walls() -> void:
	outside_trigger = get_node_or_null("outside") as Area2D
	if outside_trigger == null:
		outside_trigger = find_child("outside", true, false) as Area2D

	outside_mars_area = get_node_or_null("outside_mars") as Area2D
	if outside_mars_area == null:
		outside_mars_area = find_child("outside_mars", true, false) as Area2D

	if outside_trigger != null:
		outside_trigger.body_entered.connect(_on_outside_trigger_entered)
		outside_trigger.body_exited.connect(_on_outside_trigger_exited)

	if outside_mars_area != null:
		outside_mars_area.body_entered.connect(_on_outside_mars_entered)
		outside_mars_area.body_exited.connect(_on_outside_mars_exited)
		mars_bounds_rect = _calculate_mars_bounds(outside_mars_area, 1000.0)
		# no invisible walls: the plain outside is infinite (scripts/world/Outside.gd)

func _get_area_global_rect(area: Area2D) -> Rect2:
	var col_shape: CollisionShape2D = area.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if col_shape != null and col_shape.shape != null:
		var shape_rect: Rect2 = col_shape.shape.get_rect()
		var global_center: Vector2 = col_shape.global_position
		var g_scale: Vector2 = col_shape.global_scale.abs()
		var scaled_size: Vector2 = shape_rect.size * g_scale
		return Rect2(global_center - scaled_size * 0.5, scaled_size)
	return Rect2(area.global_position - Vector2(64, 64), Vector2(128, 128))

func _calculate_mars_bounds(area: Area2D, margin: float) -> Rect2:
	var raw_rect: Rect2 = _get_area_global_rect(area)
	var top_left := Vector2(raw_rect.position.x - margin, raw_rect.position.y)
	var total_size := Vector2(raw_rect.size.x + margin * 2.0, raw_rect.size.y + margin)
	return Rect2(top_left, total_size)

func _create_invisible_walls(bounds: Rect2) -> void:
	var wall_body := StaticBody2D.new()
	wall_body.name = "MarsInvisibleWalls"
	wall_body.collision_layer = 1
	wall_body.collision_mask = 1
	add_child(wall_body)

	var thickness: float = 64.0
	var walls_data: Array[Rect2] = [
		Rect2(bounds.position.x - thickness, bounds.position.y - thickness, bounds.size.x + thickness * 2.0, thickness),
		Rect2(bounds.position.x - thickness, bounds.end.y, bounds.size.x + thickness * 2.0, thickness),
		Rect2(bounds.position.x - thickness, bounds.position.y, thickness, bounds.size.y),
		Rect2(bounds.end.x, bounds.position.y, thickness, bounds.size.y)
	]

	for w_rect in walls_data:
		var col := CollisionShape2D.new()
		var rect_shape := RectangleShape2D.new()
		rect_shape.size = w_rect.size
		col.shape = rect_shape
		col.global_position = w_rect.position + w_rect.size * 0.5
		wall_body.add_child(col)

func _setup_wind_effects() -> void:
	wind_particles = MarsWindRenderer.new()
	wind_particles.setup(mars_bounds_rect)
	add_child(wind_particles)

	wind_player = AudioStreamPlayer.new()
	wind_player.bus = &"Ambient"
	wind_player.volume_db = -60.0
	if wind_sfx == null and _wind_cache == null:
		_wind_cache = _generate_wind_loop_wav()
	wind_player.stream = wind_sfx if wind_sfx != null else _wind_cache
	add_child(wind_player)

func _on_outside_trigger_entered(body: Node2D) -> void:
	if body != player or is_teleporting or _ignore_outside_trigger or outside_mars_area == null:
		return
	if "is_outside" in player and player.is_outside:
		return
	_transition_player_to_mars()

func _on_outside_trigger_exited(body: Node2D) -> void:
	if body == player:
		_ignore_outside_trigger = false

func _on_outside_mars_entered(body: Node2D) -> void:
	if body != player or is_teleporting or _ignore_mars_trigger or outside_trigger == null:
		return
	if "is_outside" in player and not player.is_outside:
		return
	_transition_player_inside()

func _on_outside_mars_exited(body: Node2D) -> void:
	if body == player:
		_ignore_mars_trigger = false

## Door transitions: the astronaut walks to the CENTRE of the doorway and through it (held keys and
## sideways momentum are ignored), darkening to a deep purple silhouette as the screen fades. On the
## other side he steps out of the doorway, the colour coming back as the fade lifts. Camera follows normally.
const DOOR_FADE := 0.75
const DOOR_WALK_IN := 0.6
const DOOR_DARK := Color(0.28, 0.16, 0.4)

func _player_sprite() -> CanvasItem:
	return player.get_node_or_null("Sprite2D") as CanvasItem

func _tint_player(to: Color, dur: float) -> void:
	var spr := _player_sprite()
	if spr != null:
		create_tween().tween_property(spr, "modulate", to, dur).set_trans(Tween.TRANS_SINE)

func _door_walk(target: Vector2) -> void:
	player.scripted_target = target
	if player.has_method("set_input_locked"):
		player.set_input_locked(true)

func _door_finish() -> void:
	player.scripted_target = Vector2.INF
	player.scripted_dir = Vector2.ZERO
	var spr := _player_sprite()
	if spr != null:
		spr.modulate = Color.WHITE
	if player.has_method("set_input_locked"):
		player.set_input_locked(false)
	is_teleporting = false

func _transition_player_to_mars() -> void:
	is_teleporting = true
	_ignore_mars_trigger = true
	var door: Rect2 = _get_area_global_rect(outside_trigger)
	_door_walk(Vector2(door.get_center().x, door.end.y + 90.0))   # straight down through the exit
	_tint_player(DOOR_DARK, DOOR_FADE)

	var trans = get_node_or_null("/root/Transition")
	if trans != null:
		await trans.fade_to_black(DOOR_FADE)

	var mars_rect: Rect2 = _get_area_global_rect(outside_mars_area)
	var spawn_pos := Vector2(mars_rect.get_center().x, mars_rect.end.y + 48.0)
	player.global_position = spawn_pos
	if player.has_method("set_outside_mode"):
		player.set_outside_mode(true, mars_bounds_rect)
	if player.player_camera != null:
		player.player_camera.reset_smoothing()
	player.scripted_target = spawn_pos + Vector2(0.0, 70.0)        # step out of the doorway
	_tint_player(Color.WHITE, DOOR_FADE)

	wind_particles.active = true
	if not wind_player.playing:
		wind_player.play()
	var w_tw := create_tween()
	w_tw.tween_property(wind_player, "volume_db", wind_volume_db, 1.0)

	await SceneDelay.timer(self, 0.2, false).timeout
	_ignore_mars_trigger = false

	if trans != null:
		trans.fade_from_black(DOOR_FADE)
	await SceneDelay.timer(self, DOOR_WALK_IN, false).timeout
	_door_finish()

func _transition_player_inside() -> void:
	is_teleporting = true
	_ignore_outside_trigger = true
	var door: Rect2 = _get_area_global_rect(outside_mars_area)
	_door_walk(Vector2(door.get_center().x, door.position.y - 90.0))   # straight up into the door
	_tint_player(DOOR_DARK, DOOR_FADE)

	var trans = get_node_or_null("/root/Transition")
	if trans != null:
		await trans.fade_to_black(DOOR_FADE)

	var inside_rect: Rect2 = _get_area_global_rect(outside_trigger)
	var spawn_pos := Vector2(inside_rect.get_center().x, inside_rect.position.y - 48.0)
	player.global_position = spawn_pos
	if player.has_method("set_outside_mode"):
		player.set_outside_mode(false, Rect2())
	if player.player_camera != null:
		player.player_camera.reset_smoothing()
	player.scripted_target = spawn_pos + Vector2(0.0, -70.0)       # into the base
	_tint_player(Color.WHITE, DOOR_FADE)

	wind_particles.active = false
	var w_tw := create_tween()
	w_tw.tween_property(wind_player, "volume_db", -60.0, 0.8)

	await SceneDelay.timer(self, 0.2, false).timeout
	_ignore_outside_trigger = false

	if trans != null:
		trans.fade_from_black(DOOR_FADE)
	await SceneDelay.timer(self, DOOR_WALK_IN, false).timeout
	_door_finish()

func _generate_wind_loop_wav() -> AudioStreamWAV:
	var mix_rate: int = 22050
	var duration: float = 4.0
	var samples: int = int(mix_rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)

	var lp1: float = 0.0
	var lp2: float = 0.0

	for i in range(samples):
		var t: float = float(i) / float(mix_rate)
		var swell: float = 0.55 + 0.35 * sin(t * TAU * 0.25) + 0.15 * sin(t * TAU * 0.5)
		var white: float = randf_range(-1.0, 1.0)
		lp1 += 0.035 * (white - lp1)
		lp2 += 0.018 * (lp1 - lp2)
		var sample: float = clampf(lp2 * 2.8 * swell, -1.0, 1.0)
		var pcm: int = int(sample * 32767.0)
		data[i * 2] = pcm & 0xFF
		data[i * 2 + 1] = (pcm >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = mix_rate
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = samples
	wav.stereo = false
	wav.data = data
	return wav

var _rover_shadow: Sprite2D
var _rover_dust: CPUParticles2D
var _rover_hum: AudioStreamPlayer2D

## Shadow, wheel dust and motor hum for the rover (built once, lazily).
func _rover_dress() -> void:
	if rover == null or is_instance_valid(_rover_shadow):
		return
	var sp := rover as Sprite2D
	_rover_shadow = Sprite2D.new()
	if sp != null:
		_rover_shadow.texture = sp.texture
		_rover_shadow.hframes = sp.hframes
		_rover_shadow.vframes = sp.vframes
		_rover_shadow.frame = sp.frame
		_rover_shadow.centered = sp.centered
		_rover_shadow.offset = sp.offset
	_rover_shadow.modulate = Color(0, 0, 0, 0.45)
	_rover_shadow.position = Vector2(4, 7)
	_rover_shadow.scale = Vector2(1.0, 0.92)
	_rover_shadow.show_behind_parent = true
	_rover_shadow.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	rover.add_child(_rover_shadow)
	_rover_dust = CPUParticles2D.new()
	_rover_dust.emitting = false
	_rover_dust.amount = 24
	_rover_dust.lifetime = 0.9
	_rover_dust.local_coords = false
	_rover_dust.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_rover_dust.emission_rect_extents = Vector2(18, 4)
	_rover_dust.position = Vector2(0, 14)
	_rover_dust.direction = Vector2(0, 1)
	_rover_dust.spread = 60.0
	_rover_dust.gravity = Vector2(0, -12)
	_rover_dust.initial_velocity_min = 8.0
	_rover_dust.initial_velocity_max = 26.0
	_rover_dust.scale_amount_min = 2.0
	_rover_dust.scale_amount_max = 4.0
	var g := Gradient.new()
	g.set_color(0, Color(0.75, 0.45, 0.3, 0.55))
	g.set_color(1, Color(0.6, 0.35, 0.25, 0.0))
	_rover_dust.color_ramp = g
	_rover_dust.show_behind_parent = true
	rover.add_child(_rover_dust)
	_rover_hum = AudioStreamPlayer2D.new()
	_rover_hum.bus = &"SFX"
	_rover_hum.volume_db = -14.0
	_rover_hum.max_distance = 1400.0
	var st := DayLoop.gen_sfx("rover_hum")
	if st is AudioStreamWAV:
		st = st.duplicate()
		st.loop_mode = AudioStreamWAV.LOOP_FORWARD
		st.loop_end = st.data.size() / 2
	_rover_hum.stream = st
	rover.add_child(_rover_hum)

func _rover_driving(on: bool) -> void:
	_rover_dress()
	if is_instance_valid(_rover_dust):
		_rover_dust.emitting = on and GameSettings.particles_enabled()
	if is_instance_valid(_rover_hum):
		if on and not _rover_hum.playing:
			_rover_hum.play()
		elif not on:
			var tw := create_tween()
			tw.tween_property(_rover_hum, "volume_db", -40.0, 0.5)
			tw.tween_callback(func() -> void:
				_rover_hum.stop()
				_rover_hum.volume_db = -14.0)

func _set_rover_frame(f_idx: int) -> void:
	if is_instance_valid(_rover_shadow):
		_rover_shadow.frame = f_idx
	if rover == null:
		return
	if "frame" in rover:
		rover.set("frame", f_idx)
	else:
		var sp := rover.get_node_or_null("Sprite2D") as Sprite2D
		if sp != null:
			sp.frame = f_idx

func _play_rover_turn_animation() -> void:
	if rover == null:
		return
	var base_scale := rover.scale
	for f_idx in range(0, 5):
		_set_rover_frame(f_idx)
		var tw := create_tween()
		tw.tween_property(rover, "scale", Vector2(base_scale.x * 1.04, base_scale.y * 0.96), 0.05)
		tw.tween_property(rover, "scale", base_scale, 0.06)
		await SceneDelay.timer(self, 0.11, false).timeout

# ---------------------------------------------------------------- rover sequence
## Presentation only. Skipping never changes cargo: the order is staged once, and a
## reachable landed crate exists until it is collected. Every await is guarded by
## _rover_gen so an interrupted path can never reopen shutters or finish twice.
var _rover_gen := 0
var _rover_active := false
var _rover_skipped := false
var _rover_finished := false
var _rover_setup_done := false
var _rover_tweens: Array[Tween] = []
var _rover_skip_ui: RoverSkip

class RoverSkip extends CanvasLayer:
	## Mouse/touch hit-test happens in _input so banners and the shutter cannot swallow it.
	signal skip_requested
	var button: Button
	func _ready() -> void:
		layer = 210   # above the Transition shutter (200)
		button = Button.new()
		button.flat = true
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_override("font", GameFont.get_font())
		button.add_theme_font_size_override("font_size", 18)
		for k in ["font_color", "font_hover_color", "font_pressed_color"]:
			button.add_theme_color_override(k, Color(0.93, 0.9, 0.86, 0.8))
		button.custom_minimum_size = Vector2(150, 48)
		button.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		button.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		button.grow_vertical = Control.GROW_DIRECTION_BEGIN
		button.offset_right = -24
		button.offset_bottom = -20
		button.pressed.connect(func() -> void: skip_requested.emit())
		add_child(button)
		_relabel()
	func _relabel() -> void:
		button.text = "Skip  %s" % InputSupport.label("cycle_module")
	func _process(_d: float) -> void:
		_relabel()
	func _input(event: InputEvent) -> void:
		if get_tree().paused:
			return
		var hit := false
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			hit = button.get_global_rect().has_point(event.position)
		elif event is InputEventScreenTouch and event.pressed:
			hit = button.get_global_rect().has_point(event.position)
		elif event.is_action_pressed("cycle_module") and not event.is_echo():
			hit = true   # Tab / RB
		if hit:
			get_viewport().set_input_as_handled()
			skip_requested.emit()

func _rover_alive(gen: int) -> bool:
	return gen == _rover_gen and not _rover_finished and day_loop != null and not day_loop._leaving and is_inside_tree()

func _rover_tween() -> Tween:
	var tw := create_tween()
	_rover_tweens.append(tw)
	return tw

func _rover_points() -> Dictionary:
	var out := _outside_spawn()
	return {"player": out, "box": out + Vector2(0.0, 220.0), "stop": out + Vector2(0.0, 290.0), "start": out + Vector2(0.0, 560.0)}

## Idempotent: puts the player, wind and camera outside. Shared by the normal and skipped paths.
func _rover_setup() -> void:
	if _rover_setup_done:
		return
	_rover_setup_done = true
	if shop_layer != null:
		shop_layer.queue_free()
		shop_layer = null
		shop_terminal = null
	var pts := _rover_points()
	_ignore_mars_trigger = true
	build_camera.enabled = false
	if player != null:
		player.enable_player()
		player.global_position = pts.player
		player.set_outside_mode(true, mars_bounds_rect)
		player.set_input_locked(true)
	wind_particles.active = true
	if not wind_player.playing:
		wind_player.play()
	create_tween().tween_property(wind_player, "volume_db", wind_volume_db, 1.0)
	SceneDelay.timer(self, 0.15, false).timeout.connect(func() -> void: _ignore_mars_trigger = false)

## The base from outside is one sprite (sprites/mars/facility.png, tools/art/round12.py) plus a second one for the
## lights. The old wall and cable tiles out here are erased, so OutsideWorld paints plain ground there.
const FACILITY_AT := Vector2(22680, -3900)
## Solid parts in sprite pixels: tanks, main block, garage, corridor, airlock back wall, its two sides.
const FACILITY_SOLID := [Rect2(6, 112, 126, 146), Rect2(132, 36, 280, 221), Rect2(412, 60, 123, 197), Rect2(239, 256, 66, 80),
	Rect2(225, 331, 94, 24), Rect2(225, 354, 31, 50), Rect2(288, 354, 31, 50)]

func _dress_facility() -> void:
	for n in ["spacestation", "spacestation_layer_2"]:
		var tm := get_node_or_null(n) as TileMapLayer
		if tm != null:
			for c in tm.get_used_cells():
				if c.x > 300 and tm.get_cell_source_id(c) != OutsideWorld.GROUND_SRC:
					tm.erase_cell(c)
	var solid := StaticBody2D.new()
	solid.name = "FacilityWalls"
	for r: Rect2 in FACILITY_SOLID:
		var col := CollisionShape2D.new()
		var sh := RectangleShape2D.new()
		sh.size = r.size * 4.0
		col.shape = sh
		col.position = FACILITY_AT + r.get_center() * 4.0
		solid.add_child(col)
	add_child(solid)
	for part in ["facility", "facility_glow"]:
		var s := Sprite2D.new()
		s.name = part.to_pascal_case()
		s.texture = load("res://sprites/mars/%s.png" % part)
		s.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		s.centered = false
		s.scale = Vector2(4, 4)
		s.position = FACILITY_AT
		s.z_index = -1
		if part == "facility_glow":
			var m := CanvasItemMaterial.new()
			m.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
			s.material = m
		add_child(s)

func _start_rover_transition() -> void:
	if _rover_active or _rover_finished:
		return
	GameManager.current_phase = GameManager.Phase.ROVER
	var has_supplies: bool = GameManager.stage_for_rover_drop()   # staged exactly once
	_rover_stable = true
	SaveManager.flush_checkpoint()   # one authoritative "order shipped, crate on the ground" point
	_rover_active = true
	_rover_gen += 1
	var gen := _rover_gen
	_rover_skip_ui = RoverSkip.new()
	_rover_skip_ui.skip_requested.connect(_skip_rover)
	add_child(_rover_skip_ui)
	var trans = get_node_or_null("/root/Transition")
	var pts := _rover_points()

	if trans != null:
		await trans.shutter_close(0.6, Color(1.0, 0.82, 0.35))
		if not _rover_alive(gen):
			return
	_rover_setup()
	if rover != null:
		rover.visible = true
		rover.global_position = pts.start
		_set_rover_frame(0)
	await SceneDelay.timer(self, 0.15, false).timeout
	if not _rover_alive(gen):
		return
	if trans != null:
		await trans.shutter_open(0.7, Color(1.0, 0.82, 0.35))
		if not _rover_alive(gen):
			return
	await day_loop.banner("SUPPLIES ARRIVING", "The rover is bringing what you asked for", Color(1.0, 0.82, 0.35), 1.8)
	if not _rover_alive(gen):
		return
	if rover != null:
		var tw_in := _rover_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw_in.tween_property(rover, "global_position", pts.stop, 2.4)
		_rover_driving(true)
		await tw_in.finished
		_rover_driving(false)
		if not _rover_alive(gen):
			return
	if rover != null:   # wind-up before the throw
		var bs := rover.scale
		var wt := create_tween()
		wt.tween_property(rover, "scale", Vector2(bs.x * 1.06, bs.y * 0.92), 0.18)
		wt.tween_property(rover, "scale", Vector2(bs.x * 0.96, bs.y * 1.06), 0.08)
		wt.tween_property(rover, "scale", bs, 0.12)
		await SceneDelay.timer(self, 0.24, false).timeout
	GameAudio.sfx("crate_whoosh", -8.0)
	_spawn_crate()
	var rover_ground_pos: Vector2 = rover.global_position if rover != null else pts.stop
	await crate.launch_from_rover(rover_ground_pos, 32.0, pts.box, player)
	GameAudio.sfx("crate_land", -4.0)
	if not _rover_alive(gen):
		return
	if not has_supplies:
		GameManager.deliver_pending_supplies()
	await SceneDelay.timer(self, 0.25, false).timeout
	if not _rover_alive(gen):
		return
	await _play_rover_turn_animation()
	if not _rover_alive(gen):
		return
	if rover != null:
		var tw_out := _rover_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		tw_out.tween_property(rover, "global_position", pts.start, 2.0)
		_rover_driving(true)
		await tw_out.finished
		_rover_driving(false)
		if not _rover_alive(gen):
			return
		rover.visible = false
		_set_rover_frame(0)
	if trans != null:
		await trans.shutter_close(0.55, Color(1.0, 0.35, 0.3))
		if not _rover_alive(gen):
			return
		await trans.shutter_open(0.6, Color(1.0, 0.35, 0.3))
		if not _rover_alive(gen):
			return
	_finish_rover()

func _spawn_crate() -> void:
	crate = SupplyCrate.new()
	add_child(crate)
	crate.tree_exited.connect(func() -> void: crate = null)   # don't keep a freed reference after pickup

func _pending_cargo() -> bool:
	for k in GameManager.pending_delivery:
		if int(GameManager.pending_delivery[k]) > 0:
			return true
	return false

## Skip the presentation from any point: fade, approach, crate flight, after pickup, or the last banner.
func _skip_rover() -> void:
	if not _rover_active or _rover_skipped or _rover_finished:
		return
	_rover_skipped = true
	_rover_gen += 1   # every in-flight await of the old path now bails out
	for tw in _rover_tweens:
		if tw != null and tw.is_valid():
			tw.kill()
	_rover_tweens.clear()
	if day_loop._banner_active:
		day_loop.request_skip_banner()   # fast-dismiss a card that is on screen
		day_loop._skip_banner_requested = true
	_rover_setup()
	var pts := _rover_points()
	var c: Variant = crate
	var crate_ok: bool = is_instance_valid(c) and not c.is_queued_for_deletion() and not c.is_collected
	if crate_ok and not c.is_landed:
		c.place_landed(pts.box, player)      # mid-flight: set it down where it was heading
	elif not crate_ok and _pending_cargo():
		_spawn_crate()                       # not launched yet: one reachable crate
		crate.place_landed(pts.box, player)
	# already landed: keep it; already collected: nothing to recreate
	var trans = get_node_or_null("/root/Transition")
	if trans != null and trans.shutter_progress > 0.0:
		trans.shutter_open(0.25, Color(1.0, 0.35, 0.3))   # bumps its generation; the old waiter exits
	_finish_rover()

## The single place that ends the sequence: hides the rover, releases locks, enters SURVIVE, starts the timer once.
func _finish_rover() -> void:
	if _rover_finished:
		return
	_rover_finished = true
	_rover_active = false
	if is_instance_valid(_rover_skip_ui):
		_rover_skip_ui.queue_free()
	_rover_skip_ui = null
	if rover != null:
		rover.visible = false
		_set_rover_frame(0)
	_ignore_mars_trigger = false
	GameManager.current_phase = GameManager.Phase.SURVIVE
	day_loop.start_timer()
	if player != null:
		player.set_input_locked(false)
	SaveManager.request_checkpoint("survive_start")
