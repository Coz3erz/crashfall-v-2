# CHANGELOG (2026-11-16): Build-mode stutter fix. Scenes are cached and preloaded on a thread, and one hidden ghost per module is pooled instead of instantiating/freeing it every time build mode opens.
# Previous: Rotate indicators removed from build hint panel + hint rows.
# Rotate functions + input handler kept (rotate_port action still triggers _rotate_aimed_port).
extends CharacterBody2D

@export_group("Movement")
@export var speed: float = 300.0
@export var acceleration: float = 2600.0
@export var friction: float = 3400.0

@export_group("Animation")
@export var all_idles: bool = false

@export_group("Wires")
@export var grab_range: float = 120.0
@export var plug_range: float = 64.0
@export var pickup_range: float = 60.0

@export_group("Build")
@export var build_gap: float = 24.0
@export var build_grid: float = 32.0
@export var player_radius: float = 18.0
@export var ghost_glide: float = 22.0
@export var reactor_block_radius: float = 340.0
@export var exit_block_margin: float = 64.0
@export var wire_crawl_speed: float = 30.0
@export var wire_stretch_range: float = 260.0
@export var build_radius: float = 300.0

@export_group("Juice")
@export var camera_lookahead: float = 46.0

@export_group("Footstep Audio")
@export var metal_footstep_sfx: AudioStream
@export var mars_footstep_sfx: AudioStream
@export var footstep_interval: float = 0.34
@export var footstep_volume_db: float = -8.0

const TEAR_SECONDS := 3.0      ## holding the hammer on a machine this long takes it down
const TEAR_REACH := 170.0
const DIG_SWING := 0.27         ## seconds per swing of the hoe; TillSpot.STEPS swings make a bed
const DIG_REACH := 170.0
const DIR_ACTIONS: Dictionary = {"up": "ui_up", "down": "ui_down", "left": "ui_left", "right": "ui_right"}
const DIR_VECS: Dictionary = {"up": Vector2.UP, "down": Vector2.DOWN, "left": Vector2.LEFT, "right": Vector2.RIGHT}
const C_CYAN := Color(0.3, 0.85, 1.0)
const C_GREEN := Color(0.4, 1.0, 0.55)
const C_RED := Color(1.0, 0.3, 0.25)
const C_AMBER := Color(1.0, 0.85, 0.3)

@onready var anim_player: AnimationPlayer = get_node_or_null("AnimationPlayer")
@onready var player_camera: Camera2D = get_node_or_null("PlayerCamera")
@onready var sprite: Sprite2D = get_node_or_null("Sprite2D")

var is_active: bool = false
var input_locked: bool = false
## Cutscene walking (door transitions): while input is locked, the astronaut keeps walking this way.
var scripted_dir := Vector2.ZERO
## If set (not INF), the cutscene walk heads for this world point instead (door centre), ignoring held keys/momentum.
var scripted_target := Vector2.INF
var _cam_frozen := false
var is_outside: bool = false
var current_wire: Node2D = null
var facing_dir: String = "down"
var facing_vec: Vector2 = Vector2.DOWN
var held_dirs: Array[String] = []
var is_build_mode: bool = false
var hoe_mode: bool = false       ## the hoe is out: aim, hold to dig
var tool_out: bool:              ## either tool: aiming controls are on, Esc / right click puts it away
	get: return is_build_mode or hoe_mode
var till_spot: TillSpot = null
var till_why := ""               ## why you can't dig where you're aiming ("" = you can)
var till_fill := -1              ## aiming at this (empty) bed: digging fills it in again
var _dig := 0.0                  ## seconds dug at till_at
var _dig_swing := 0
var _digging := false
var _till_at := Vector2.ZERO
var build_options: Array[Dictionary] = []
var selected_module_index: int = 0
var ghost_module: Node2D = null
var can_place: bool = false

var _last_vertical := "down"
var _move_vel := Vector2.ZERO
var _t := 0.0
var _font: Font
var _footstep_timer: float = 0.0
var _footstep_player: AudioStreamPlayer
var _default_metal_stream: AudioStreamWAV
var _default_mars_stream: AudioStreamWAV
var _sq := Vector2.ONE
var _sq_vel := Vector2.ZERO
var _walk_t := 0.0
var _trauma := 0.0
var _sprite_base_scale := Vector2.ONE
var _sprite_base_pos := Vector2.ZERO
var _sprite_half_h := 24.0
var _cam_base := Vector2.ZERO
var _dust: CPUParticles2D
var _cam_zoom := Vector2.ONE
var _zoom_kick := 0.0
var _ghost_zone := 250.0
var _hint_panel: PanelContainer
var _hint_box: VBoxContainer
var _hint_key_cache := ""
var _hint_kind := ""
var _hint_row_state: Array = []
var _hint_marks: Array = []
var _hints_node: Hints
var _ghost_origin := Vector2.ZERO
var _ghost_half := Vector2(64, 64)
var _ghost_center_off := Vector2.ZERO
var _ghost_test_shape: Shape2D = null
var _ghost_flash := 0.0
var _hud: CanvasLayer
var build_bar: BuildBar
var _toast: Label
var _receiver_shape := CircleShape2D.new()
var _receiver_query := PhysicsShapeQueryParameters2D.new()
var _ghost_query := PhysicsShapeQueryParameters2D.new()
var _outside_area: Area2D
var _outside_checked := false

## The ONE thing E would act on out of what this script handles (broken machine, bench, cable). World objects
## (journal, crate, plots...) compete for the same spot through Field.claim, so only one prompt ever shows.
var focus := {}                ## {kind, node, d}
var focus_node: Node = null    ## set only while this script holds the claim
var tear_target: BaseModule = null
var _tear := 0.0
var _hold_armed := false       ## the key that opened the hammer has to be let go first
var _hit_cd := 0.0

# Build-mode stutter fix: cached scenes + pooled hidden ghosts.
var _scene_cache: Dictionary = {}   # scene_path -> PackedScene
var _ghost_pool: Dictionary = {}    # item id -> {node, half, center_off, shape}
var _prewarm_timer := 0.0
var _prewarm_key := ""

func _ready() -> void:
	add_to_group("player")
	visible = false
	set_physics_process(false)
	_font = GameFont.get_font()
	if sprite != null:
		_sprite_base_scale = sprite.scale
		_sprite_base_pos = sprite.position
		if sprite.texture != null:
			_sprite_half_h = float(sprite.texture.get_height()) / maxf(1.0, float(sprite.vframes)) * 0.5 * absf(sprite.scale.y)
	if player_camera != null:
		_cam_base = player_camera.position
		_cam_zoom = player_camera.zoom
	get_tree().tree_changed.connect(_invalidate_scene_cache)
	_make_dust()
	_make_build_hud()
	_make_hint_panel()
	_setup_footstep_audio()
	_hints_node = Hints.new()
	_hints_node.p = self
	add_child(_hints_node)

func _invalidate_scene_cache() -> void:
	_outside_checked = false

func _exit_tree() -> void:
	_free_ghost_pool()
	if is_instance_valid(_hud):
		_hud.queue_free()

## `quiet` = save restore: no spawn burst / ring / squash.
func enable_player(quiet := false) -> void:
	is_active = true
	visible = true
	if _hint_panel != null:
		_hint_panel.visible = true
	set_physics_process(true)
	position = Vector2(320, 600)
	velocity = Vector2.ZERO
	_move_vel = Vector2.ZERO
	if player_camera != null:
		player_camera.enabled = true
	if not quiet:
		_pop(-0.3)
		Fx.burst(get_parent(), global_position, Color(0.5, 1.4, 1.8, 0.9), 26, 60.0, 180.0, 0.7, 0.04, 0.1, true)
		Ring.spawn(get_parent(), global_position, Color(0.4, 1.3, 1.6), 90.0, 0.55)
	_prewarm_build_assets()

func set_input_locked(locked: bool) -> void:
	input_locked = locked
	if locked:
		velocity = Vector2.ZERO
		_move_vel = Vector2.ZERO
		held_dirs.clear()
		cancel_tool()
		if current_wire != null and is_instance_valid(current_wire):
			if not current_wire.is_plugged:
				current_wire.drop(global_position)
			current_wire = null
		_update_animation(Vector2.ZERO)

func set_outside_mode(outside: bool, bounds: Rect2) -> void:
	is_outside = outside
	if outside != hoe_mode:
		cancel_tool()   # the hammer only works inside, the hoe only outside
	if _dust != null:
		_dust.color = Color(0.92, 0.55, 0.35, 0.65) if outside else Color(0.85, 0.82, 0.75, 0.55)
	if player_camera == null:
		return
	if false and outside and bounds.size != Vector2.ZERO:   # the plain is infinite now: no camera limits
		player_camera.limit_left = int(bounds.position.x)
		player_camera.limit_top = int(bounds.position.y)
		player_camera.limit_right = int(bounds.end.x)
		player_camera.limit_bottom = int(bounds.end.y)
		player_camera.reset_smoothing()
	else:
		player_camera.limit_left = -10000000
		player_camera.limit_top = -10000000
		player_camera.limit_right = 10000000
		player_camera.limit_bottom = 10000000
		player_camera.reset_smoothing()

func _setup_footstep_audio() -> void:
	_footstep_player = AudioStreamPlayer.new()
	_footstep_player.bus = &"SFX"
	_footstep_player.volume_db = footstep_volume_db
	add_child(_footstep_player)
	_default_metal_stream = _generate_metal_step_wav()
	_default_mars_stream = _generate_mars_step_wav()

func _update_footsteps(delta: float, input_dir: Vector2) -> void:
	if input_dir == Vector2.ZERO or _move_vel.length_squared() < 100.0:
		_footstep_timer = footstep_interval * 0.85
		return
	_footstep_timer += delta
	if _footstep_timer >= footstep_interval:
		_footstep_timer = 0.0
		if _footstep_player != null:
			_footstep_player.volume_db = footstep_volume_db
			if is_outside:
				_footstep_player.stream = mars_footstep_sfx if mars_footstep_sfx != null else _default_mars_stream
				_footstep_player.pitch_scale = randf_range(0.88, 1.08)
			else:
				_footstep_player.stream = metal_footstep_sfx if metal_footstep_sfx != null else _default_metal_stream
				_footstep_player.pitch_scale = randf_range(0.94, 1.12)
			_footstep_player.play()

func _generate_metal_step_wav() -> AudioStreamWAV:
	var mix_rate: int = 22050
	var duration: float = 0.09
	var samples: int = int(mix_rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	for i in range(samples):
		var t: float = float(i) / float(mix_rate)
		var env: float = exp(-t * 48.0)
		var clank: float = sin(t * TAU * 185.0) * 0.55 + sin(t * TAU * 420.0) * 0.3 + sin(t * TAU * 890.0) * 0.15
		var noise: float = randf_range(-0.35, 0.35) * exp(-t * 85.0)
		var sample: float = clampf((clank + noise) * env, -1.0, 1.0)
		var pcm: int = int(sample * 32767.0)
		data[i * 2] = pcm & 0xFF
		data[i * 2 + 1] = (pcm >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = mix_rate
	wav.stereo = false
	wav.data = data
	return wav

func _generate_mars_step_wav() -> AudioStreamWAV:
	var mix_rate: int = 22050
	var duration: float = 0.14
	var samples: int = int(mix_rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var lp: float = 0.0
	for i in range(samples):
		var t: float = float(i) / float(mix_rate)
		var env: float = sin(clampf(t / duration, 0.0, 1.0) * PI) * exp(-t * 14.0)
		var raw: float = randf_range(-1.0, 1.0)
		lp += 0.24 * (raw - lp)
		var thud: float = sin(t * TAU * 90.0) * exp(-t * 35.0) * 0.35
		var sample: float = clampf((lp * 0.9 + thud) * env, -1.0, 1.0)
		var pcm: int = int(sample * 32767.0)
		data[i * 2] = pcm & 0xFF
		data[i * 2 + 1] = (pcm >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = mix_rate
	wav.stereo = false
	wav.data = data
	return wav

func _physics_process(delta: float) -> void:
	if not is_active:
		return
	if input_locked:
		if scripted_target != Vector2.INF:
			var to := scripted_target - global_position
			scripted_dir = to.normalized() if to.length() > 6.0 else Vector2.ZERO
		if scripted_dir != Vector2.ZERO:
			var d := scripted_dir.normalized()
			facing_dir = ("right" if d.x > 0.0 else "left") if absf(d.x) > absf(d.y) else ("down" if d.y > 0.0 else "up")
			facing_vec = DIR_VECS[facing_dir]
			if facing_dir == "up" or facing_dir == "down":
				_last_vertical = facing_dir
			_move_vel = _move_vel.move_toward(d * speed * 0.6, acceleration * delta)
		else:
			_move_vel = _move_vel.move_toward(Vector2.ZERO, friction * delta)
		velocity = _move_vel
		move_and_slide()
		_update_animation(scripted_dir)
		return
	var input_dir: Vector2 = Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	_update_facing()
	if _digging:
		input_dir = Vector2.ZERO   # both hands on the hoe
	var rate := acceleration if input_dir != Vector2.ZERO else friction
	_move_vel = _move_vel.move_toward(input_dir * speed * Field.speed_mult() * (0.5 if Hazards.slow_left > 0.0 else 1.0), rate * delta)
	velocity = _move_vel
	if is_outside:
		velocity += Field.outside_pull(global_position)   # the dust devil drags you in
	if current_wire != null and is_instance_valid(current_wire) and "socket_pos" in current_wire:
		var away: Vector2 = global_position - current_wire.socket_pos
		var over: float = maxf(current_wire.get_total_rope_length(), away.length()) - current_wire.max_length
		if over > 0.0 and away.length() > 1.0:
			var k := 1.0 - exp(-over / wire_stretch_range * 2.2)
			var f := lerpf(1.0, wire_crawl_speed / speed, k)
			var dir := away.normalized()
			var comp := velocity.dot(dir)
			if comp > 0.0:
				velocity -= dir * comp * (1.0 - f)
	if current_wire != null and is_instance_valid(current_wire) and current_wire.has_method("apply_tension_to_player"):
		var did_snap: bool = current_wire.apply_tension_to_player(self, delta)
		if did_snap:
			if not current_wire.is_plugged:
				current_wire.drop(global_position)
			current_wire = null
			_pop(-0.18)
			shake(0.25)
	var before_move := global_position
	move_and_slide()
	if global_position.distance_squared_to(before_move) > 0.01:
		EventBus.player_moved.emit(self)
	_update_animation(input_dir)
	_update_footsteps(delta, input_dir)
	if is_build_mode:
		_update_build_ghost(delta)
	elif hoe_mode:
		_tick_hoe(delta)

func _process(delta: float) -> void:
	_t += delta
	if current_wire != null and (not is_instance_valid(current_wire) or not is_instance_valid(current_wire.source_node)):
		if is_instance_valid(current_wire) and not current_wire.is_plugged:
			current_wire.drop(global_position)
		current_wire = null
	var d := minf(delta, 0.05)
	_update_squash(d)
	_update_camera(d)
	_update_hints()
	if is_build_mode:
		if not Field.holding("Hammer"):
			_exit_build_mode()   # picked another hotbar slot
	elif hoe_mode:
		if not Field.holding("Hoe"):
			_exit_hoe_mode()
	elif is_active and not input_locked:
		# Quietly warm up build assets (one ghost per tick) so pressing build never hitches.
		_prewarm_timer -= delta
		if _prewarm_timer <= 0.0:
			_prewarm_timer = 0.5
			var inv_key := str(GameManager.inventory)
			if inv_key != _prewarm_key or not GameSettings.baseline_enabled():
				if _prewarm_build_assets():
					_prewarm_key = inv_key   # everything owned is warm; idle until inventory changes

func _update_facing() -> void:
	for i in range(held_dirs.size() - 1, -1, -1):
		if not Input.is_action_pressed(DIR_ACTIONS[held_dirs[i]]):
			held_dirs.remove_at(i)
	for dname: String in DIR_ACTIONS.keys():
		var action: String = DIR_ACTIONS[dname]
		if Input.is_action_just_pressed(action):
			held_dirs.erase(dname)
			held_dirs.append(dname)
		elif Input.is_action_pressed(action) and not held_dirs.has(dname):
			held_dirs.append(dname)
	if not held_dirs.is_empty():
		var nd: String = held_dirs.back()
		if nd != facing_dir:
			_pop(0.07)
			Fx.burst(get_parent(), global_position + Vector2(0, _sprite_half_h * 0.8), Color(0.7, 0.75, 0.85, 0.35), 4, 10.0, 40.0, 0.35, 0.1, 0.22)
		facing_dir = nd
	facing_vec = DIR_VECS[facing_dir]
	if facing_dir == "up" or facing_dir == "down":
		_last_vertical = facing_dir

func _update_animation(input_dir: Vector2) -> void:
	if anim_player == null:
		return
	var moving := input_dir != Vector2.ZERO
	var anim_name := ""
	if moving:
		anim_name = "walk_" + facing_dir
		anim_player.speed_scale = clampf(_move_vel.length() / speed * 1.1, 0.6, 1.2)
	else:
		var d := facing_dir
		if not all_idles and (d == "left" or d == "right"):
			d = _last_vertical
		anim_name = "idle_" + d
		anim_player.speed_scale = 1.0
		if not anim_player.has_animation(anim_name):
			anim_name = "idle_down"
	if anim_player.has_animation(anim_name) and anim_player.current_animation != anim_name:
		anim_player.play(anim_name)

func _pop(amount: float) -> void:
	_sq_vel += Vector2(amount, -amount) * 15.0

func shake(amount: float) -> void:
	_trauma = minf(1.0, _trauma + amount)
	_zoom_kick = minf(0.1, _zoom_kick + amount * 0.1)

func _update_squash(d: float) -> void:
	_sq_vel += (Vector2.ONE - _sq) * 220.0 * d
	_sq_vel *= maxf(0.0, 1.0 - 14.0 * d)
	_sq += _sq_vel * d
	var spd := _move_vel.length() / speed
	var moving := spd > 0.1
	if moving:
		_walk_t += d * 14.0 * spd
	var bob := sin(_walk_t) * 0.035 * spd if moving else 0.0
	var sc := Vector2(_sq.x - bob, _sq.y + bob)
	if sprite != null:
		sprite.scale = _sprite_base_scale * sc
		sprite.position = _sprite_base_pos + Vector2(0.0, (1.0 - sc.y) * _sprite_half_h)
		sprite.rotation = lerp_angle(sprite.rotation, clampf(_move_vel.x / speed, -1.0, 1.0) * 0.07, 1.0 - exp(-12.0 * d))
	if _dust != null:
		_dust.emitting = GameSettings.particles_enabled() and is_active and not input_locked and spd > 0.5
		_dust.position = Vector2(0.0, _sprite_half_h * 0.85)
		if moving:
			_dust.direction = -_move_vel.normalized()

## Pin the camera where it is in the world (the astronaut walks on without it). Call again after a
## teleport to pin it at the new spot. unfreeze lets position smoothing glide it back onto the player.
func freeze_camera() -> void:
	if player_camera == null:
		return
	var gp := player_camera.get_screen_center_position()   # where the view actually is (incl. smoothing)
	_cam_frozen = true
	player_camera.top_level = true
	player_camera.global_position = gp
	player_camera.reset_smoothing()

func freeze_camera_at_self() -> void:
	if player_camera == null:
		return
	_cam_frozen = true
	player_camera.top_level = true
	player_camera.global_position = global_position + _cam_base
	player_camera.reset_smoothing()

func unfreeze_camera() -> void:
	if player_camera == null or not _cam_frozen:
		return
	_cam_frozen = false
	player_camera.top_level = false
	player_camera.position = _cam_base

func _update_camera(d: float) -> void:
	if player_camera == null or _cam_frozen:
		return
	var look := facing_vec * camera_lookahead * clampf(_move_vel.length() / speed + 0.25, 0.0, 1.0)
	player_camera.position = player_camera.position.lerp(_cam_base + look, 1.0 - exp(-4.0 * d))
	_zoom_kick = lerpf(_zoom_kick, 0.0, 1.0 - exp(-8.0 * d))
	player_camera.zoom = _cam_zoom * (1.0 + _zoom_kick)
	if _trauma > 0.0:
		_trauma = maxf(0.0, _trauma - 1.8 * d)
		var s := _trauma * _trauma * 14.0 * GameSettings.shake_scale()
		player_camera.offset = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * s
	elif player_camera.offset != Vector2.ZERO and _trauma <= 0.0:
		player_camera.offset = player_camera.offset.lerp(Vector2.ZERO, 0.5)

func _make_dust() -> void:
	_dust = CPUParticles2D.new()
	_dust.texture = Fx.tex()
	_dust.amount = 18
	_dust.lifetime = 0.5
	_dust.local_coords = false
	_dust.show_behind_parent = true
	_dust.emitting = false
	_dust.gravity = Vector2.ZERO
	_dust.spread = 22.0
	_dust.initial_velocity_min = 30.0
	_dust.initial_velocity_max = 70.0
	_dust.damping_min = 40.0
	_dust.damping_max = 70.0
	_dust.scale_amount_min = 0.1
	_dust.scale_amount_max = 0.26
	_dust.color = Color(0.85, 0.82, 0.75, 0.55)
	var cv := Curve.new()
	cv.add_point(Vector2(0, 0.6))
	cv.add_point(Vector2(1, 1.6))
	_dust.scale_amount_curve = cv
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	_dust.color_ramp = g
	add_child(_dust)

func _unhandled_input(event: InputEvent) -> void:
	if not is_active or input_locked:
		return
	if InputSupport.device_kind == "touch" and event is InputEventMouseButton and event.device == -1:
		return
	if tool_out and event is InputEventJoypadButton and event.is_action_pressed("ui_cancel"):
		cancel_tool()
		get_viewport().set_input_as_handled()
		return
	if hoe_mode:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
			cancel_tool()
			get_viewport().set_input_as_handled()
		elif event.is_action("interact"):
			get_viewport().set_input_as_handled()   # holding it is read in _tick_hoe
		return
	if event.is_action_pressed("interact"):
		if is_build_mode:
			if tear_target == null:
				_attempt_place()
		else:
			_try_interact()
		get_viewport().set_input_as_handled()
		return
	if is_build_mode:
		if event.is_action_pressed("cycle_module"):
			_cycle_ghost(1)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("rotate_port"):
			_rotate_aimed_port()
			get_viewport().set_input_as_handled()
			return
		if event is InputEventMouseButton and event.pressed:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				_cycle_ghost(-1)
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_cycle_ghost(1)
			elif event.button_index == MOUSE_BUTTON_LEFT and WirePort.hover_count == 0 and tear_target == null:
				_attempt_place()
			elif event.button_index == MOUSE_BUTTON_RIGHT and WirePort.hover_count == 0:
				_exit_build_mode()

# rotate function kept - called by rotate_port action and gamepad X
func _rotate_aimed_port() -> void:
	var target: Node2D = null
	var distance := 90.0
	var aim := global_position + InputSupport.aim_direction * 230.0 if InputSupport.device_kind in ["gamepad", "touch"] else get_global_mouse_position()
	for module in BaseManager.active_modules:
		if not is_instance_valid(module):
			continue
		for child in module.get_children():
			if child is WirePort and child._interactive():
				var d: float = child.global_position.distance_to(aim)
				if d < distance:
					distance = d
					target = child
	if target != null:
		target.rotate_side(1)

## Using the Hammer (Field._use_item): takes the plans out, or puts them away.
func use_hammer() -> void:
	if is_build_mode:
		_exit_build_mode()
		return
	if is_outside:
		_flash_hint("Can't build out here. Go inside.", C_RED)
		_pop(0.08)
		return
	if is_instance_valid(current_wire) and not current_wire.is_plugged:
		current_wire.drop(global_position)
	current_wire = null
	_refresh_build_options()
	is_build_mode = true
	_hold_armed = false
	_tear = 0.0
	GameAudio.sfx("tool_out", -9.0)
	_spawn_ghost()
	_pop(-0.12)

## Puts away whichever tool is out. False if there was nothing to put away (PauseMenu asks this on Esc).
func cancel_tool() -> bool:
	if is_build_mode:
		_exit_build_mode()
		return true
	if hoe_mode:
		_exit_hoe_mode()
		return true
	return false

# ---------------------------------------------------------------- the hoe
## Using the Hoe (Field._use_item): out, or away again.
func use_hoe() -> void:
	if hoe_mode:
		_exit_hoe_mode()
		return
	if not is_outside:
		_flash_hint("Nothing to dig in here. Go outside.", C_RED)
		_pop(0.08)
		return
	if is_instance_valid(current_wire) and not current_wire.is_plugged:
		current_wire.drop(global_position)
	current_wire = null
	hoe_mode = true
	_hold_armed = false
	_dig = 0.0
	_dig_swing = 0
	till_spot = TillSpot.new()
	get_parent().add_child(till_spot)
	_tick_hoe(0.0)
	GameAudio.sfx("tool_out", -9.0)
	_pop(-0.12)

func _exit_hoe_mode() -> void:
	GameAudio.sfx("tool_away", -10.0)
	hoe_mode = false
	_digging = false
	if is_instance_valid(till_spot):
		if _dig_swing > 0 and till_fill < 0:
			_dirt_burst(_till_at, 12)   # a half-dug bed just falls in again
		till_spot.queue_free()
	till_spot = null
	till_fill = -1
	_pop(0.06)

## Sparks anywhere in the world, for scripts that can't reach Fx.
func sparks(at: Vector2, col: Color, n: int, power := 220.0) -> void:
	Fx.burst(get_parent(), at, col, n, power * 0.3, power, 0.45, 0.04, 0.09, true, Vector2(0, 420))

func _dirt_burst(at: Vector2, n: int) -> void:
	if not GameSettings.particles_enabled():
		return
	var d := DirtBurst.new()
	d.amount = n
	get_parent().add_child(d)
	d.global_position = at

func _tick_hoe(delta: float) -> void:
	var holding: bool = Input.is_action_pressed("interact") or (InputSupport.device_kind == "keyboard" and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
	if not holding:
		_hold_armed = true
	var aim := global_position + (_aim_point() - global_position).limit_length(DIG_REACH)
	# Once you've started, the spot stays put. Let go and aim somewhere else to leave it.
	if _dig > 0.0 and not holding and aim.distance_to(_till_at) > 90.0:
		if till_fill < 0:
			_dirt_burst(_till_at, 8)
		_dig = 0.0
		_dig_swing = 0
	if _dig <= 0.0:
		till_fill = Field.bed_at(aim)
		_till_at = Field.plot_pos(till_fill) if till_fill >= 0 else aim.snapped(Vector2(8, 8))
		till_why = Field.till_block(_till_at, till_fill, self)
	_digging = holding and _hold_armed and till_why == ""
	if holding and _hold_armed and till_why != "":
		_hold_armed = false
		GameAudio.sfx("unpowered", -10.0, 0.03, 0.2)
		_sq_vel.x += 3.0
	if _digging:
		var to := _till_at - global_position
		if to.length() > 8.0:
			facing_dir = ("right" if to.x > 0.0 else "left") if absf(to.x) > absf(to.y) else ("down" if to.y > 0.0 else "up")
			facing_vec = DIR_VECS[facing_dir]
		_dig += delta
		if int(_dig / DIG_SWING) > _dig_swing:
			_dig_swing += 1
			# the blade works along each furrow, left to right, back row first
			var i := (_dig_swing - 1) % TillSpot.STEPS
			var bite := _till_at + Vector2(-40.0 + (i % 3) * 40.0, -12.0 + (i / 3) * 18.0 + 12.0)
			GameAudio.sfx("till", -4.0, 0.12, 0.05)
			_dirt_burst(bite, 7)
			_pop(0.08)
			shake(0.08)
			if _dig_swing >= TillSpot.STEPS:
				_finish_dig()
	if is_instance_valid(till_spot):
		till_spot.show_as(_till_at, _dig_swing, till_why != "", till_fill >= 0, true)
		if till_fill >= 0:
			Field.fill_step(till_fill, _dig_swing)

func _finish_dig() -> void:
	var at := _till_at
	if till_fill >= 0:
		Field.remove_plot(till_fill)
	else:
		Field.add_plot(at)
	_dirt_burst(at, 18)
	GameAudio.sfx("till_done", -4.0)
	shake(0.2)
	_dig = 0.0
	_dig_swing = 0
	till_fill = -1
	_digging = false
	_hold_armed = false
	_exit_hoe_mode()

func machine_title(id: String) -> String:
	var it := ShopCatalog.by_id(id)
	return it.name if it != null else id

func _aim_point() -> Vector2:
	if InputSupport.device_kind in ["gamepad", "touch"]:
		return global_position + InputSupport.aim_direction * 170.0
	return get_global_mouse_position()

## Machine under the cursor, close enough to hit. The reactor is part of the building.
func _find_tear_target() -> BaseModule:
	var at := _aim_point()
	for m in GameSettings.group_nodes("modules"):
		if is_instance_valid(m) and m is BaseModule and m.module_name != "Reactor" and not m.is_queued_for_deletion() \
				and m.get_footprint().has_point(at) and m.edge_distance(global_position) <= TEAR_REACH:
			return m
	return null

func _tick_tear_down(delta: float) -> void:
	# Once you're swinging the target is locked: the camera shake must not slide it out from under the cursor.
	var locked: bool = _tear > 0.0 and is_instance_valid(tear_target) and Input.is_action_pressed("interact") and tear_target.edge_distance(global_position) <= TEAR_REACH
	if not locked:
		var was := tear_target
		tear_target = _find_tear_target()
		if tear_target != was:
			_tear = 0.0
	var holding: bool = Input.is_action_pressed("interact") or (InputSupport.device_kind == "keyboard" and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and WirePort.hover_count == 0)
	if not holding:
		_hold_armed = true
	if tear_target == null or not holding or not _hold_armed:
		_tear = maxf(0.0, _tear - delta * 4.0)
		_hit_cd = 0.0
		return
	_tear += delta
	_hit_cd -= delta
	if _hit_cd <= 0.0:
		_hit_cd = 0.42
		var f := tear_target.get_footprint()
		GameAudio.sfx("hammer_hit", -5.0, 0.1, 0.1)
		Fx.burst(get_parent(), global_position.clamp(f.position, f.end), Color(1.6, 1.1, 0.5, 1.0), 10, 80.0, 240.0, 0.4, 0.04, 0.09, true, Vector2(0, 420))
		_pop(0.1)
		shake(0.14)
	if _tear >= TEAR_SECONDS:
		_hold_armed = false
		_tear = 0.0
		tear_down(tear_target)

## Takes a machine down: its cables come off, the machine goes back in your pocket.
func tear_down(m: BaseModule) -> void:
	var id := m.module_name
	var at := m.get_center()
	BaseManager.begin_batch()
	for w in get_tree().get_nodes_in_group("wires"):
		if w.source_module == m:
			w.disconnect_wire(w.hand_pos)
			w.queue_free()
		elif w.target_module == m:
			w.disconnect_wire(w.hand_pos)
	BaseManager.active_modules.erase(m)
	m.remove_from_group("modules")
	m.queue_free()
	GameSettings.invalidate_group_cache()
	tear_target = null
	BaseManager._batch_dirty = true
	BaseManager.end_batch()
	if not TestMode.infinite_on():
		GameManager.add_to_inventory(id)
	GameAudio.sfx("tear_down", -3.0)
	Fx.burst(get_parent(), at, Color(0.75, 0.78, 0.85, 0.55), 24, 40.0, 170.0, 0.9, 0.3, 0.7)
	shake(0.4)
	_flash_hint("%s taken down" % machine_title(id), C_GREEN)
	_refresh_build_options()
	_spawn_ghost()
	SaveManager.request_checkpoint("tear_down")

func _exit_build_mode() -> void:
	if is_build_mode:
		GameAudio.sfx("tool_away", -10.0)
	is_build_mode = false
	tear_target = null
	_tear = 0.0
	_clear_ghost()
	_pop(0.06)
	queue_redraw()

# ---------------------------------------------------------------- scene cache + ghost pool
## Returns the PackedScene for a path. Uses the cache, then a finished threaded load, then a blocking load as a last resort.
func _get_scene(path: String) -> PackedScene:
	if _scene_cache.has(path):
		return _scene_cache[path]
	var status := ResourceLoader.load_threaded_get_status(path)
	var res: Resource = null
	if status == ResourceLoader.THREAD_LOAD_LOADED:
		res = ResourceLoader.load_threaded_get(path)
	elif status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return null # not ready yet, a later refresh/prewarm picks it up
	else:
		res = load(path)
	if res is PackedScene:
		_scene_cache[path] = res
		return res
	return null

func _refresh_build_options() -> void:
	var prev_id := ""
	if selected_module_index < build_options.size():
		prev_id = build_options[selected_module_index]["id"]
	build_options.clear()
	selected_module_index = 0
	for it in ShopCatalog.items():
		if not it.is_placeable() or GameManager.get_item_count(it.id) <= 0:
			continue
		var scene := _get_scene(it.scene_path)
		if scene != null:
			build_options.append({"id": it.id, "scene": scene})
			if it.id == prev_id:
				selected_module_index = build_options.size() - 1

## Kicks off background loads for every buildable scene, and builds at most ONE pooled ghost per call.
## Returns true when nothing is left to warm.
func _prewarm_build_assets() -> bool:
	for it in ShopCatalog.items():
		if it.is_placeable() and not _scene_cache.has(it.scene_path):
			ResourceLoader.load_threaded_request(it.scene_path)
	for it in ShopCatalog.items():
		var id: String = it.id
		var path := it.scene_path
		if path == "" or GameManager.get_item_count(id) <= 0:
			continue
		if _ghost_pool.has(id) and is_instance_valid(_ghost_pool[id]["node"]):
			continue
		var scene := _get_scene(path)
		if scene != null:
			_get_pooled_ghost(id, scene)
		return false
	return true

func _cycle_ghost(dir: int) -> void:
	if build_options.size() < 2:
		return
	selected_module_index = posmod(selected_module_index + dir, build_options.size())
	GameAudio.sfx("ui_move", -12.0)
	_spawn_ghost()
	_pop(0.06)

func _clear_ghost() -> void:
	# Hide instead of free: the ghost stays pooled for the next time build mode opens.
	if is_instance_valid(ghost_module):
		ghost_module.visible = false
	ghost_module = null
	_ghost_test_shape = null

func _free_ghost_pool() -> void:
	for id in _ghost_pool:
		var n = _ghost_pool[id]["node"]
		if is_instance_valid(n):
			n.queue_free()
	_ghost_pool.clear()

func _get_pooled_ghost(id: String, scene: PackedScene) -> Dictionary:
	if _ghost_pool.has(id):
		var e: Dictionary = _ghost_pool[id]
		if is_instance_valid(e["node"]) and e["node"].get_parent() == get_parent():
			return e
		_ghost_pool.erase(id)
	var g = scene.instantiate()
	g.set_meta("is_ghost", true)
	g.set("is_constructing", true)
	g.process_mode = Node.PROCESS_MODE_DISABLED
	g.z_index = 20
	g.visible = false
	get_parent().add_child(g)
	# A pooled ghost lives for a long time, so make sure it never shows up as a real module.
	BaseManager.active_modules.erase(g)
	_neutralize_ghost(g)
	var half := Vector2(64, 64)
	var off := Vector2.ZERO
	var shape: Shape2D = null
	var col := g.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if col != null and col.shape != null:
		off = col.position
		if col.shape is RectangleShape2D:
			var sz: Vector2 = (col.shape as RectangleShape2D).size
			half = sz * 0.5
			var ts := RectangleShape2D.new()
			ts.size = sz - Vector2(6, 6)
			shape = ts
		else:
			shape = col.shape
			half = Vector2(48, 48)
	var entry := {"node": g, "half": half, "center_off": off, "shape": shape}
	_ghost_pool[id] = entry
	return entry

func _spawn_ghost() -> void:
	_clear_ghost()
	if build_options.is_empty():
		return
	var option: Dictionary = build_options[selected_module_index]
	var e := _get_pooled_ghost(option["id"], option["scene"])
	ghost_module = e["node"]
	_ghost_half = e["half"]
	_ghost_center_off = e["center_off"]
	_ghost_test_shape = e["shape"]
	_ghost_zone = _ghost_half.length() + BaseModule.ZONE_PAD
	ghost_module.visible = true
	_update_build_ghost(0.0, true)
	ghost_module.modulate.a = 0.0

func _neutralize_ghost(n: Node) -> void:
	if n is WirePort or (n is CanvasItem and (n.has_method("can_spawn_wire") or n.has_method("get_receiver_position"))):
		n.visible = false
		n.set_process(false)
		n.set_process_input(false)
	if n is CollisionObject2D:
		(n as CollisionObject2D).collision_layer = 0
		(n as CollisionObject2D).collision_mask = 0
	if n is Area2D:
		(n as Area2D).monitoring = false
		(n as Area2D).monitorable = false
	for grp in n.get_groups():
		if not str(grp).begins_with("_"):
			n.remove_from_group(grp)
	for c in n.get_children():
		_neutralize_ghost(c)
	GameSettings.invalidate_group_cache()

static func _snap_out(v: float, dir: float, grid: float) -> float:
	if dir > 0.0:
		return ceilf(v / grid) * grid
	if dir < 0.0:
		return floorf(v / grid) * grid
	return roundf(v / grid) * grid

func _update_build_ghost(delta: float, snap_now: bool = false) -> void:
	if delta > 0.0:
		_tick_tear_down(delta)
	if not is_instance_valid(ghost_module):
		return
	ghost_module.visible = tear_target == null
	var to_mouse := get_global_mouse_position() - global_position
	if InputSupport.device_kind in ["gamepad", "touch"]:
		to_mouse = InputSupport.aim_direction * _ghost_reach()
	var reach := _ghost_reach()
	if to_mouse.length() > reach:
		to_mouse = to_mouse.normalized() * reach
	var center := global_position + to_mouse
	var origin := center - _ghost_center_off
	_ghost_origin = origin
	if snap_now or ghost_module.global_position.distance_to(origin) > 700.0:
		ghost_module.global_position = origin
	else:
		ghost_module.global_position = ghost_module.global_position.lerp(origin, 1.0 - exp(-ghost_glide * delta))
	can_place = not is_outside
	if can_place and _ghost_test_shape != null:
		var q := _ghost_query if GameSettings.baseline_enabled() else PhysicsShapeQueryParameters2D.new()
		q.shape = _ghost_test_shape
		q.transform = Transform2D(0.0, origin + _ghost_center_off)
		q.collide_with_bodies = true
		q.collide_with_areas = false
		q.exclude = [get_rid()]
		can_place = get_world_2d().direct_space_state.intersect_shape(q, 1).is_empty()
	if can_place:
		var mine := Rect2(center - _ghost_half, _ghost_half * 2.0).grow(-3.0)
		for mm in GameSettings.group_nodes("modules"):
			if is_instance_valid(mm) and mm is BaseModule and mine.intersects((mm as BaseModule).get_footprint()):
				can_place = false
				break
	if can_place:
		can_place = _reactor_clearance_ok(center)
	if can_place:
		var rc := Rect2(center - _ghost_half, _ghost_half * 2.0)
		var cp := Vector2(clampf(global_position.x, rc.position.x, rc.end.x), clampf(global_position.y, rc.position.y, rc.end.y))
		if cp.distance_to(global_position) < player_radius + 6.0:
			can_place = false
	var pulse := 0.5 + 0.5 * sin(_t * 6.0)
	var a := lerpf(ghost_module.modulate.a, 0.5 + 0.2 * pulse, 0.25)
	_ghost_flash = maxf(0.0, _ghost_flash - delta)
	if _ghost_flash > 0.0:
		ghost_module.modulate = Color(2.2, 0.35, 0.35, 0.85)
	elif can_place:
		ghost_module.modulate = Color(0.55, 1.0, 1.3, a)
	else:
		ghost_module.modulate = Color(1.4, 0.3, 0.3, a)

func _draw() -> void:
	pass

func _deny() -> void:
	GameAudio.sfx("unpowered", -10.0, 0.03, 0.2)
	_ghost_flash = 0.25
	_sq_vel.x += 3.5 * (1.0 if randf() > 0.5 else -1.0)
	shake(0.18)
	_flash_hint("Can't build there - something's in the way!", C_RED)

func _reactor_node() -> BaseModule:
	for candidate in GameSettings.group_nodes("modules"):
		if candidate is BaseModule and candidate.module_name == "Reactor":
			return candidate
	return null

func _exit_rect() -> Rect2:
	var scene := get_tree().current_scene
	if scene == null:
		return Rect2()
	if not _outside_checked or not GameSettings.baseline_enabled():
		_outside_area = scene.find_child("outside", true, false) as Area2D
		_outside_checked = true
	var area := _outside_area
	if area == null:
		return Rect2()
	var cs := area.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if cs == null or cs.shape == null:
		return Rect2()
	var sz: Vector2 = cs.shape.get_rect().size * cs.global_scale.abs()
	return Rect2(cs.global_position - sz * 0.5, sz)

func _reactor_clearance_ok(center: Vector2) -> bool:
	var footprint := Rect2(center - _ghost_half, _ghost_half * 2.0)
	var r := _reactor_node()
	if r != null:
		var rc := r.get_center()
		var cp := Vector2(clampf(rc.x, footprint.position.x, footprint.end.x), clampf(rc.y, footprint.position.y, footprint.end.y))
		if cp.distance_to(rc) < reactor_block_radius:
			return false
	var ex := _exit_rect()
	if ex.size != Vector2.ZERO and footprint.intersects(ex.grow(exit_block_margin), true):
		return false
	return true

func _attempt_place() -> void:
	if is_outside or not is_instance_valid(ghost_module) or build_options.is_empty():
		return
	_update_build_ghost(0.0)
	if not can_place or not _reactor_clearance_ok(_ghost_origin + _ghost_center_off):
		_deny()
		return
	var option: Dictionary = build_options[selected_module_index]
	var item_name: String = option["id"]
	if not GameManager.remove_from_inventory(item_name):
		_deny()
		return
	var parent_node := get_parent()
	var m = option["scene"].instantiate()
	m.set("is_constructing", true)
	var p2d := parent_node as Node2D
	m.position = p2d.to_local(_ghost_origin) if p2d != null else _ghost_origin
	parent_node.add_child(m)
	m.start_construction()
	GameAudio.sfx("place", -6.0)
	EventBus.module_placed.emit(m)
	var fx := ConstructionFX.new()
	fx.setup(m, self, _ghost_center_off, _ghost_half)
	parent_node.add_child(fx)
	var c := _ghost_origin + _ghost_center_off
	Fx.burst(parent_node, c, Color(0.75, 0.78, 0.85, 0.55), 22, 40.0, 150.0, 0.9, 0.3, 0.7)
	Fx.burst(parent_node, c, Color(1.6, 1.2, 0.5, 1.0), 16, 80.0, 220.0, 0.5, 0.04, 0.09, true, Vector2(0, 260))
	Ring.spawn(parent_node, c, Color(0.4, 1.3, 1.6), maxf(_ghost_half.x, _ghost_half.y) * 1.5, 0.5)
	_pop(0.2)
	shake(0.35)
	_flash_hint("Building %s - stay inside the circle!" % item_name, C_GREEN)
	_refresh_build_options()
	_exit_build_mode()

func _lbl(size: int, col: Color) -> Label:
	var l := Label.new()
	var ls := LabelSettings.new()
	ls.font = _font
	ls.font_size = size
	ls.font_color = col
	ls.outline_size = 3
	ls.outline_color = Color(0, 0, 0, 0.8)
	l.label_settings = ls
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _make_build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.layer = 30   # over the hotbar (29)
	build_bar = BuildBar.new()
	build_bar.p = self
	_hud.add_child(build_bar)
	_toast = _lbl(18, C_AMBER)
	_toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_toast.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_toast.modulate.a = 0.0
	_hud.add_child(_toast)
	add_child.call_deferred(_hud)

func _flash_hint(text: String, col: Color) -> void:
	if _toast == null:
		return
	_toast.text = text
	_toast.offset_bottom = -156.0 - (build_bar.lift() if tool_out else 0.0)
	_toast.offset_top = _toast.offset_bottom
	(_toast.label_settings as LabelSettings).font_color = col
	_toast.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(1.4)
	tw.tween_property(_toast, "modulate:a", 0.0, 0.5)

func _nearest_broken_module() -> BaseModule:
	var best: BaseModule = null
	var bd := INF
	for m in BaseManager.active_modules:
		if is_instance_valid(m) and m.is_broken and not m.requires_external_reset():
			var d: float = m.get_center().distance_to(global_position)
			if d <= m.interact_radius() and d < bd:
				bd = d
				best = m
	return best

## The closest built Workshop / Lab / Chest you're standing at.
func _bench_in_reach() -> BaseModule:
	if is_outside:
		return null
	var best: BaseModule = null
	var bd := INF
	for m in BaseManager.active_modules:
		if not is_instance_valid(m) or m.is_constructing or m.is_broken:
			continue
		if not m.module_name in BaseManager.FURNITURE:
			continue
		if m.get_footprint().grow(44.0).has_point(global_position):
			var d: float = m.edge_distance(global_position)
			if d < bd:
				bd = d
				best = m
	return best

func _closest_of(best: Dictionary, kind: String, node: Node, d: float) -> Dictionary:
	if node == null or (not best.is_empty() and float(best["d"]) <= d):
		return best
	return {"kind": kind, "node": node, "d": d}

## Everything E could do here that this script handles; the nearest one wins. A broken machine counts as a bit
## closer than it is, a cable that's plugged in as a bit further (pulling it is rarely what you want).
func _find_focus() -> Dictionary:
	if tool_out:
		return {}
	if is_instance_valid(current_wire):
		return {"kind": "carry", "node": current_wire, "d": -1000.0}   # hands full: nothing else gets a prompt
	var best := {}
	var m := _nearest_broken_module()
	if m != null:
		best = _closest_of(best, "fix", m, m.edge_distance(global_position) - 40.0)
	m = _bench_in_reach()
	if m != null:
		best = _closest_of(best, "bench", m, m.edge_distance(global_position))
	var w := _find_closest_dropped_wire()
	if w != null:
		best = _closest_of(best, "grab", w, global_position.distance_to(w.hand_pos))
	w = _find_closest_plugged_wire()
	if w != null:
		best = _closest_of(best, "unplug", w, global_position.distance_to(w.hand_pos) + 14.0)
	w = _find_closest_wire_source()
	if w != null:
		best = _closest_of(best, "source", w, global_position.distance_to(w.global_position) + 4.0)
	return best

func _try_interact() -> void:
	if current_wire != null:
		var receiver: Node2D = _find_nearby_receiver(current_wire)
		if receiver != null and _reactor_full(current_wire, receiver):
			var pct := BaseManager.current_power_draw / maxf(BaseManager.total_power, 1.0) * 100.0
			if pct >= 99.5:
				_flash_hint("Reactor is already at 100% power!", C_RED)
			else:
				_flash_hint("Not enough power left for that!", C_RED)
			_sq_vel.x += 3.0 * (1.0 if randf() > 0.5 else -1.0)
			shake(0.15)
			return
		if receiver != null:
			var connecting := current_wire
			current_wire = null
			receiver.accept_wire(connecting)
			if not connecting.is_plugged:
				current_wire = connecting
				return
			var rp: Vector2 = receiver.get_receiver_position() if receiver.has_method("get_receiver_position") else receiver.global_position
			Fx.burst(get_parent(), rp, Color(1.2, 3.0, 3.6, 1.0), 14, 40.0, 140.0, 0.45, 0.04, 0.09, true)
			Ring.spawn(get_parent(), rp, Color(0.4, 1.3, 1.6), 44.0, 0.35)
			_pop(0.14)
			shake(0.12)
		else:
			var refusing := _wrong_receiver_near(current_wire)
			if refusing != null:
				_deny_wire(refusing)
				return
			if not current_wire.is_plugged:
				current_wire.drop(global_position)
			current_wire = null
			_pop(0.08)
		return
	if focus_node == null or not is_instance_valid(focus_node):
		for b in get_tree().get_nodes_in_group("hull_breach"):
			if b._near:
				return   # E is welding
		Field.use_selected(self)   # nothing in reach: E uses what you're holding
		return
	match str(focus.get("kind", "")):
		"fix":
			RepairKit.open_for(self)
		"bench":
			Field.open_bench(focus_node)
		"grab":
			current_wire = focus_node
			current_wire.pick_up(global_position)
			_grab_fx()
		"unplug":
			var w := focus_node as Node2D
			if is_instance_valid(w.plugged_receiver) and w.plugged_receiver.has_method("remove_wire"):
				w.plugged_receiver.remove_wire(w)
			current_wire = w
			current_wire.pick_up(global_position)
			_grab_fx()
		"source":
			var new_wire: Node2D = focus_node.spawn_wire()
			if new_wire != null:
				current_wire = new_wire
				current_wire.pick_up(global_position)
				_grab_fx()

func _grab_fx() -> void:
	_pop(-0.14)
	Fx.burst(get_parent(), global_position + facing_vec * 20.0, Color(1.4, 1.4, 1.6, 0.9), 8, 30.0, 90.0, 0.3, 0.03, 0.06, true)

func _get_all_wires() -> Array[Node]:
	return GameSettings.group_nodes("wires")

func _find_closest_dropped_wire() -> Node2D:
	var closest_wire: Node2D = null
	var min_dist: float = pickup_range
	for node in _get_all_wires():
		if node is Node2D and node.has_method("pick_up") and not node.is_held and not node.is_plugged:
			var dist: float = global_position.distance_to(node.hand_pos)
			if dist <= min_dist:
				min_dist = dist
				closest_wire = node
	return closest_wire

func _find_closest_plugged_wire() -> Node2D:
	var closest_wire: Node2D = null
	var min_dist: float = pickup_range
	for node in _get_all_wires():
		if node is Node2D and node.has_method("pick_up") and not node.is_held and node.is_plugged:
			var dist: float = global_position.distance_to(node.hand_pos)
			if dist <= min_dist:
				min_dist = dist
				closest_wire = node
	return closest_wire

func _find_closest_wire_source() -> Node2D:
	var closest_source: Node2D = null
	var min_dist: float = grab_range
	for node in GameSettings.group_nodes("wire_sources"):
		if node is Node2D and node.has_method("spawn_wire") and node.has_method("can_spawn_wire"):
			if not node.can_spawn_wire():
				continue
			var dist: float = global_position.distance_to(node.global_position)
			if dist <= min_dist:
				min_dist = dist
				closest_source = node
	return closest_source

func _find_nearby_receiver(w: Node2D = null) -> Node2D:
	var closest_receiver: Node2D = null
	var min_dist: float = plug_range
	for node in GameSettings.group_nodes("wire_receivers"):
		if node is Node2D and node.has_method("can_accept_wire") and node.can_accept_wire(w):
			var target_pos: Vector2 = node.get_receiver_position() if node.has_method("get_receiver_position") else node.global_position
			var dist: float = global_position.distance_to(target_pos)
			if dist <= min_dist:
				min_dist = dist
				closest_receiver = node
	if closest_receiver != null:
		return closest_receiver
	var shape: CircleShape2D = _receiver_shape if GameSettings.baseline_enabled() else CircleShape2D.new()
	shape.radius = plug_range
	var query: PhysicsShapeQueryParameters2D = _receiver_query if GameSettings.baseline_enabled() else PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.transform = Transform2D(0.0, global_position)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	query.collision_mask = 1
	var hits: Array[Dictionary] = get_world_2d().direct_space_state.intersect_shape(query, 16)
	for hit in hits:
		var area: Object = hit.get("collider")
		if area is Area2D and area.name == "InteractArea":
			var module: Node = area.get_parent()
			if module is BaseModule:
				for child in module.get_children():
					if child is Node2D and child.is_in_group("wire_receivers") and child.can_accept_wire(w):
						var target_pos: Vector2 = child.get_receiver_position()
						var dist: float = global_position.distance_to(target_pos)
						if dist < min_dist:
							min_dist = dist
							closest_receiver = child
	return closest_receiver

func _has_buildables() -> bool:
	for it in ShopCatalog.items():
		if it.is_placeable() and GameManager.get_item_count(it.id) > 0:
			return true
	return false

func _ghost_reach() -> float:
	return minf(build_radius, _ghost_zone - 40.0)

func _reactor_full(w: Node2D, r: Node2D) -> bool:
	var src: Variant = w.get("source_module")
	if not (src is BaseModule) or (src as BaseModule).module_name != "Reactor":
		return false
	if BaseManager.total_power <= 0.0:
		return false
	var tm: Variant = r.get("target_module")
	var need: float = (tm as BaseModule).power_draw if tm is BaseModule else 0.0
	return BaseManager.current_power_draw + need > BaseManager.total_power + 0.01

func _wrong_receiver_near(w: Node2D) -> Node2D:
	for node in GameSettings.group_nodes("wire_receivers"):
		if node is Node2D and node.has_method("accepts_wire") and not node.accepts_wire(w):
			var rp: Vector2 = node.get_receiver_position() if node.has_method("get_receiver_position") else node.global_position
			if global_position.distance_to(rp) <= plug_range:
				return node
	return null

func _deny_wire(r: Node2D) -> void:
	GameAudio.sfx("unpowered", -10.0, 0.03, 0.2)
	var names := ""
	if "accepted_sources" in r:
		names = " or ".join(r.accepted_sources)
	if names != "":
		_flash_hint("Only %s wires fit here!" % names, C_AMBER)
	else:
		_flash_hint("That wire doesn't fit here!", C_AMBER)
	_sq_vel.x += 3.0 * (1.0 if randf() > 0.5 else -1.0)
	shake(0.15)

func _make_hint_panel() -> void:
	_hint_panel = PanelContainer.new()
	_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.08, 0.16, 0.82)
	sb.set_corner_radius_all(14)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	_hint_panel.add_theme_stylebox_override("panel", sb)
	_hint_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_hint_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint_panel.offset_left = 20
	_hint_panel.offset_right = 20
	_hint_panel.offset_top = -20
	_hint_panel.offset_bottom = -20
	_hint_panel.visible = false
	_hint_box = VBoxContainer.new()
	_hint_box.add_theme_constant_override("separation", 6)
	_hint_panel.add_child(_hint_box)
	_hud.add_child(_hint_panel)

func _set_hint_rows(rows: Array) -> void:
	if _hint_box == null:
		return
	var key := ""
	for r in rows:
		key += str(r[0]) + "|" + str(r[1]) + ";"
	if key == _hint_key_cache:
		return
	_hint_key_cache = key
	for c in _hint_box.get_children():
		c.queue_free()
	for r in rows:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var chip := PanelContainer.new()
		var cs := StyleBoxFlat.new()
		cs.bg_color = Color(0.98, 0.86, 0.4)
		cs.set_corner_radius_all(7)
		cs.content_margin_left = 9
		cs.content_margin_right = 9
		cs.content_margin_top = 2
		cs.content_margin_bottom = 2
		chip.add_theme_stylebox_override("panel", cs)
		var kl := _lbl(15, Color(0.18, 0.12, 0.0))
		(kl.label_settings as LabelSettings).outline_size = 0
		kl.text = str(r[0])
		chip.add_child(kl)
		var tl := _lbl(17, Color(0.94, 0.96, 1.0))
		tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		tl.text = str(r[1])
		row.add_child(chip)
		row.add_child(tl)
		_hint_box.add_child(row)

func cancel_label() -> String:
	match InputSupport.device_kind:
		"gamepad": return "B"
		"touch": return "Cancel"
	return "Esc"

func _compute_hint_rows() -> Array:
	var rows: Array = []
	if is_build_mode:
		if tear_target != null:
			rows.append(["Hold " + InputSupport.label("interact"), "Take it down"])
		else:
			rows.append([InputSupport.label("interact"), "Place it"])
		if build_options.size() > 1:
			rows.append([InputSupport.label("cycle_module"), "Pick another"])
		# rotate_port row removed - rotate is no longer advertised
		rows.append([cancel_label(), "Put the hammer away"])
		return rows
	if hoe_mode:
		rows.append(["Hold " + InputSupport.label("interact"), "Dig"])
		rows.append([cancel_label(), "Put the hoe away"])
		return rows
	rows.append([InputSupport.movement_label(), "Walk"])
	var e_text := "Grab a wire"
	match _hint_kind:
		"plug":
			e_text = "Plug the wire in"
		"drop":
			e_text = "Drop the wire"
		"fix":
			e_text = "Repair it"
		"grab":
			e_text = "Grab the wire"
	if _hint_kind == "" and Field.holding("Hammer"):
		e_text = "Take out the hammer"
	rows.append([InputSupport.label("interact"), e_text])
	return rows

func _update_hints() -> void:
	if _hint_panel != null:
		_hint_panel.offset_bottom = -20
	if not is_active or input_locked or GameSettings.group_nodes("shop_ui").any(func(n): return n.is_visible_in_tree()):
		if _hint_panel != null:
			_hint_panel.hide()
		_hint_marks.clear()
		focus_node = null
		return
	_hint_marks.clear()
	_hint_kind = ""
	focus = _find_focus()
	focus_node = focus["node"] if not focus.is_empty() and Field.claim(self, float(focus["d"])) else null
	if not tool_out:
		if current_wire != null and is_instance_valid(current_wire):
			var r: Node2D = _find_nearby_receiver(current_wire)
			if r != null:
				_hint_kind = "plug"
				var rp: Vector2 = r.get_receiver_position() if r.has_method("get_receiver_position") else r.global_position
				_hint_marks.append({"pos": rp, "col": C_GREEN, "text": InputSupport.label("interact") + "  plug in"})
			else:
				_hint_kind = "drop"
				var bad := _wrong_receiver_near(current_wire)
				if bad != null:
					var bp: Vector2 = bad.get_receiver_position() if bad.has_method("get_receiver_position") else bad.global_position
					_hint_marks.append({"pos": bp, "col": C_RED, "text": "doesn't fit"})
		elif focus_node != null:
			var key := InputSupport.label("interact")
			match str(focus["kind"]):
				"fix":
					_hint_kind = "fix"   # the machine's own repair bar shows the prompt
				"bench":
					_hint_kind = "bench"
					var bm := focus_node as BaseModule
					_hint_marks.append({"pos": bm.get_center() + Vector2(0, -30), "col": C_GREEN, "text": key + "  open " + bm.module_name})
				"grab", "unplug":
					_hint_kind = "grab"
					_hint_marks.append({"pos": focus_node.hand_pos, "col": C_CYAN, "ring": true, "text": key + ("  grab" if focus["kind"] == "grab" else "  unplug")})
				"source":
					_hint_kind = "grab"
					_hint_marks.append({"pos": focus_node.global_position, "col": C_CYAN, "ring": true, "text": key + "  grab wire"})
	if InputSupport.has_touch():
		if _hint_panel != null:
			_hint_panel.hide()
		return
	var show_build := _has_buildables() and not is_outside and not input_locked and (GameManager.current_phase in [GameManager.Phase.BUILD, GameManager.Phase.SURVIVE])
	# The bottom-left controls list is tutorial-only; in the real run the journal covers controls.
	var tut: bool = get_tree().current_scene != null and get_tree().current_scene.scene_file_path.get_file() == "tutorial.tscn"
	_hint_panel.visible = tut and (show_build or _hint_kind != "" or tool_out)
	var row_state: Array = [is_build_mode, hoe_mode, tear_target != null, Field.sel, _hint_kind, build_options.size(), _has_buildables(), is_outside, InputSupport.device_kind, InputSupport.labels_revision]
	if row_state != _hint_row_state or not GameSettings.baseline_enabled():
		_hint_row_state = row_state
		_set_hint_rows(_compute_hint_rows())

func _overlay_draw(c: Node2D) -> void:
	if hoe_mode:
		var key := InputSupport.label("interact").to_upper()
		var tip := _till_at + Vector2(0, -72)
		if _digging:
			# two poses, up and down, so the tool stays on the pixel grid
			var side := -1.0 if _till_at.x < global_position.x else 1.0
			var down := fmod(_dig, DIG_SWING) < DIG_SWING * 0.4
			var hand := (global_position + Vector2(side * 30.0, 2.0 if down else -30.0)).snapped(Vector2(4, 4))
			c.draw_set_transform(hand, 0.0, Vector2(side, 1.0 if not down else -1.0))
			Field.draw_icon(c, "Hoe", Rect2(-24, -24, 48, 48), Color.WHITE, Color.WHITE, 0.0)
			c.draw_set_transform(Vector2.ZERO)
		if _dig > 0.0:
			PixelKit.bar(c, tip + Vector2(0, 8), 96.0, _dig / (DIG_SWING * TillSpot.STEPS), C_AMBER)
		elif till_why != "":
			PixelKit.plate(c, tip, till_why, C_RED)
		else:
			PixelKit.plate(c, tip, "HOLD %s  %s" % [key, "FILL IN" if till_fill >= 0 else "DIG"], C_AMBER if till_fill >= 0 else C_GREEN)
		return
	if not is_build_mode:
		return
	if is_instance_valid(tear_target):
		var f := tear_target.get_footprint().grow(8.0)
		for q in [Rect2(f.position, Vector2(f.size.x, 4)), Rect2(f.position.x, f.end.y - 4, f.size.x, 4), Rect2(f.position, Vector2(4, f.size.y)), Rect2(f.end.x - 4, f.position.y, 4, f.size.y)]:
			c.draw_rect(q, C_RED)
		var top := Vector2(f.get_center().x, f.position.y - 36.0)
		PixelKit.plate(c, top, "HOLD %s  TAKE DOWN" % InputSupport.label("interact").to_upper(), C_RED)
		if _tear > 0.0:
			PixelKit.bar(c, top + Vector2(0, -20), 120.0, _tear / TEAR_SECONDS, C_AMBER)
		return
	if not is_instance_valid(ghost_module):
		return
	var col := C_GREEN if can_place else C_RED
	var keep_out := Color(1.0, 0.35, 0.3, 0.75)
	var rx := _reactor_node()
	if rx != null:
		PixelKit.ring(c, rx.get_center(), reactor_block_radius, keep_out, _t * 6.0, true)
	var ex := _exit_rect()
	if ex.size != Vector2.ZERO:
		var eg := ex.grow(exit_block_margin)
		c.draw_rect(eg, Color(1.0, 0.3, 0.25, 0.08))
		c.draw_rect(eg, keep_out, false, 4.0)
	PixelKit.ring(c, _ghost_origin + _ghost_center_off, _ghost_zone, Color(col, 0.8), _t * 8.0, true)

class Hints extends Node2D:
	var _had_content := false
	var p: Node
	var t := 0.0
	func _ready() -> void:
		top_level = true
		global_position = Vector2.ZERO
		z_as_relative = false
		z_index = 300
	func _process(d: float) -> void:
		t += d
		var has_content: bool = is_instance_valid(p) and (p.tool_out or not p._hint_marks.is_empty())
		if has_content or _had_content or not GameSettings.baseline_enabled():
			queue_redraw()
		_had_content = has_content
	func _draw() -> void:
		if p == null or not is_instance_valid(p):
			return
		p.call("_overlay_draw", self)
		var marks: Array = p.get("_hint_marks")
		# Same plate as the journal / breaker prompts: dark hard-edged plate, coloured rule, bobbing on the 4 px grid.
		var bob := 4.0 if fmod(t, 0.8) < 0.4 else 0.0
		for m in marks:
			var pos: Vector2 = m["pos"]
			var col: Color = m["col"]
			if bool(m.get("ring", false)):
				# grab-range marker: pulsing pixel ring around the cable end / socket
				var pr := 26.0 + 4.0 * (0.5 + 0.5 * sin(t * 6.0))
				PixelKit.ring(self, pos, pr + 4.0, Color(0, 0, 0, 0.45))
				PixelKit.ring(self, pos, pr, col, t * 10.0, true)
			PixelKit.plate(self, pos + Vector2(0, -60.0 - bob), str(m["text"]).to_upper(), col)

## Clods of dirt thrown up by the hoe: square 4 px pixels that fall back down, no blur.
class DirtBurst extends Node2D:
	const COLS := [Color("d08048"), Color("a85a34"), Color("7a3a24"), Color("5e2c1e")]
	var amount := 8
	var _b: Array = []
	var _t := 0.0
	func _ready() -> void:
		z_index = 3
		for i in amount:
			_b.append([Vector2(randf_range(-16, 16), randf_range(-6, 6)), Vector2(randf_range(-110, 110), randf_range(-210, -80)), COLS.pick_random(), [4.0, 4.0, 8.0].pick_random(), randf_range(-4, 14)])
	func _process(d: float) -> void:
		_t += d
		for q in _b:
			if q[0].y < q[4] or q[1].y < 0.0:
				q[1].y += 620.0 * d
				q[0] += q[1] * d
		if _t > 0.75:
			queue_free()
		queue_redraw()
	func _draw() -> void:
		for q in _b:
			var s: float = q[3] if _t < 0.55 else 4.0
			draw_rect(Rect2(q[0].snapped(Vector2(4, 4)), Vector2(s, s)), q[2])

class Fx:
	static var _soft: GradientTexture2D = null
	static func tex() -> GradientTexture2D:
		if _soft == null:
			var g := Gradient.new()
			g.set_color(0, Color(1, 1, 1, 1))
			g.set_color(1, Color(1, 1, 1, 0))
			g.add_point(0.35, Color(1, 1, 1, 0.55))
			_soft = GradientTexture2D.new()
			_soft.gradient = g
			_soft.fill = GradientTexture2D.FILL_RADIAL
			_soft.fill_from = Vector2(0.5, 0.5)
			_soft.fill_to = Vector2(1.0, 0.5)
			_soft.width = 64
			_soft.height = 64
		return _soft

	static func burst(parent: Node, pos: Vector2, col: Color, amount: int, v_min: float, v_max: float, life: float, s_min: float, s_max: float, additive: bool = false, grav: Vector2 = Vector2.ZERO) -> void:
		if parent == null or not parent.is_inside_tree() or not GameSettings.particles_enabled():
			return
		var p := CPUParticles2D.new()
		p.texture = tex()
		p.one_shot = true
		p.explosiveness = 0.95
		p.amount = amount
		p.lifetime = life
		p.spread = 180.0
		p.initial_velocity_min = v_min
		p.initial_velocity_max = v_max
		p.gravity = grav
		p.scale_amount_min = s_min
		p.scale_amount_max = s_max
		p.color = col
		p.local_coords = false
		p.z_index = 70
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		p.color_ramp = g
		if additive:
			var m := CanvasItemMaterial.new()
			m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
			p.material = m
		parent.add_child(p)
		p.global_position = pos
		p.emitting = true
		SceneDelay.timer(p, life + 0.4).timeout.connect(p.queue_free)

class Ring extends Node2D:
	var r := 4.0
	var a := 1.0
	var w := 4.0
	var col := Color(0.4, 1.3, 1.6)
	func _process(_d: float) -> void:
		queue_redraw()
	func _draw() -> void:
		draw_arc(Vector2.ZERO, r, 0.0, TAU, 56, Color(col.r, col.g, col.b, a), w, true)
	static func spawn(parent: Node, pos: Vector2, color: Color, max_r: float, dur: float) -> void:
		if parent == null or not parent.is_inside_tree():
			return
		var ring := Ring.new()
		ring.col = color
		ring.z_index = 80
		var m := CanvasItemMaterial.new()
		m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		ring.material = m
		parent.add_child(ring)
		ring.global_position = pos
		var tw := ring.create_tween().set_parallel(true)
		tw.tween_property(ring, "r", max_r, dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(ring, "a", 0.0, dur)
		tw.tween_property(ring, "w", 1.0, dur)
		tw.chain().tween_callback(ring.queue_free)

class ConstructionFX extends Node2D:
	var target: BaseModule
	var player: Node2D
	var half := Vector2(64, 64)
	var center := Vector2.ZERO
	var smoke: CPUParticles2D
	var sparks: CPUParticles2D
	var shown := 0.0
	var near := true
	var t := 0.0

	func setup(m: Node, p: Node2D, center_off: Vector2, half_size: Vector2) -> void:
		target = m
		player = p
		center = center_off
		half = half_size
		z_index = 90
		global_position = m.global_position + center
		smoke = CPUParticles2D.new()
		smoke.texture = Fx.tex()
		smoke.amount = 26
		smoke.lifetime = 2.2
		smoke.local_coords = false
		smoke.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
		smoke.emission_rect_extents = Vector2(half.x * 0.8, half.y * 0.5)
		smoke.direction = Vector2(0, -1)
		smoke.spread = 25.0
		smoke.initial_velocity_min = 14.0
		smoke.initial_velocity_max = 34.0
		smoke.gravity = Vector2(0, -6)
		smoke.scale_amount_min = 0.5
		smoke.scale_amount_max = 0.9
		var cv := Curve.new()
		cv.add_point(Vector2(0, 0.4))
		cv.add_point(Vector2(1, 1.7))
		smoke.scale_amount_curve = cv
		smoke.color = Color(0.72, 0.75, 0.82, 0.5)
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 0))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.2, Color(1, 1, 1, 1))
		smoke.color_ramp = g
		smoke.emitting = false
		add_child(smoke)
		sparks = CPUParticles2D.new()
		sparks.texture = Fx.tex()
		sparks.amount = 14
		sparks.lifetime = 0.55
		sparks.local_coords = false
		sparks.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
		sparks.emission_rect_extents = half * 0.9
		sparks.direction = Vector2(0, -1)
		sparks.spread = 180.0
		sparks.initial_velocity_min = 40.0
		sparks.initial_velocity_max = 120.0
		sparks.gravity = Vector2(0, 220)
		sparks.scale_amount_min = 0.03
		sparks.scale_amount_max = 0.07
		sparks.color = Color(1.8, 1.2, 0.5, 1.0)
		var g2 := Gradient.new()
		g2.set_color(0, Color(1, 1, 1, 1))
		g2.set_color(1, Color(1, 1, 1, 0))
		sparks.color_ramp = g2
		var mat := CanvasItemMaterial.new()
		mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		sparks.material = mat
		sparks.emitting = false
		add_child(sparks)

	func _process(delta: float) -> void:
		if not is_instance_valid(target):
			queue_free()
			return
		t += delta
		global_position = target.global_position + center
		if not target.is_constructing:
			_finish()
			return
		near = is_instance_valid(player) and target.get_center().distance_to(player.global_position) <= target.interact_radius()
		smoke.emitting = near and GameSettings.particles_enabled()
		sparks.emitting = near and GameSettings.particles_enabled()
		shown = lerpf(shown, clampf(target.build_progress / 100.0, 0.0, 1.0), 1.0 - exp(-16.0 * delta))
		if target.progress_bar != null:
			target.progress_bar.visible = false
		queue_redraw()

	func _finish() -> void:
		var par := get_parent()
		if is_instance_valid(target):
			target.modulate = Color(2.2, 2.2, 2.4, 1.0)
			target.create_tween().tween_property(target, "modulate", Color.WHITE, 0.45)
		Fx.burst(par, global_position, Color(0.8, 0.85, 0.95, 0.6), 26, 60.0, 200.0, 0.9, 0.3, 0.8)
		Fx.burst(par, global_position, Color(0.5, 1.6, 2.0, 1.0), 30, 100.0, 280.0, 0.7, 0.04, 0.1, true)
		Ring.spawn(par, global_position, Color(0.4, 1.4, 1.8), maxf(half.x, half.y) * 1.8, 0.6)
		if is_instance_valid(player):
			player.call("shake", 0.45)
			player.call("_pop", 0.16)
		queue_free()

	func _draw() -> void:
		var zone := target.interact_radius() if is_instance_valid(target) else 250.0
		zone *= 1.0 - pow(1.0 - clampf(t * 4.0, 0.0, 1.0), 3.0)
		var pulse := 0.5 + 0.5 * sin(t * 5.0)
		var ring_col := Color(0.45, 1.0, 0.6, 0.7) if near else Color(1.0, 0.35, 0.3, 0.6 + 0.35 * pulse)
		PixelKit.ring(self, Vector2.ZERO, zone, ring_col, t * 8.0, true)
		var at := Vector2(0.0, -half.y - 60.0)
		PixelKit.plate(self, at, "BUILDING %d%%" % int(shown * 100.0) if near else "COME BACK INTO THE RING", C_GREEN if near else C_RED)
		PixelKit.bar(self, at + Vector2(0, 30), 120.0, shown, C_GREEN if near else C_RED)
