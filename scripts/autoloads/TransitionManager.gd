# CHANGELOG (2026-12-09): Shutter is now pixel-art blast doors with synced slam / hiss sounds.
# CHANGELOG (2026-11-15): Persistent blackout across reloads; serialize scene changes; cancel competing fade tweens safely.
extends CanvasLayer
## Plain fade (used by the cutscene - unchanged) + the blast-door wipe used by day/shop/survival.

var overlay: ColorRect
var transitioning: bool = false
var _fade_tween: Tween
var _fade_generation := 0

var shutter: BlastDoors
var shutter_progress: float = 0.0
var _shutter_tween: Tween
var _shutter_generation := 0

## set by game.gd from its "Transition SFX" exports (falls back to the generated door sounds)
var sfx_close: AudioStream
var sfx_open: AudioStream
var sfx_volume_db: float = -4.0
const DEFAULT_CLOSE := "res://sounds/sfx/gen/door_close.wav"
const DEFAULT_OPEN := "res://sounds/sfx/gen/door_open.wav"
## door_close.wav hits its slam this many seconds in; the sound is offset so the slam lands on contact
const SLAM_AT := 0.5

## Two pixel-art blast door halves (sprites/ui/door_*.png, drawn on the 4px grid) that slide
## together, interlock their teeth, shake on impact and blink their warning lamps.
class BlastDoors extends Control:
	var progress := 0.0
	var lamp := Color(1.0, 0.82, 0.35)
	var moving := false
	var shake := 0.0
	var t := 0.0
	var top_tex: Texture2D
	var bot_tex: Texture2D
	const TW := 64.0
	const TH := 100.0
	const TEETH := 4.0
	const FILL := Color(0.204, 0.22, 0.286)      # plate colour above / below the textures on tall screens

	func _ready() -> void:
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		top_tex = load("res://sprites/ui/door_top.png")
		bot_tex = load("res://sprites/ui/door_bottom.png")

	func _process(d: float) -> void:
		t += d
		shake = maxf(0.0, shake - d)
		if visible:
			queue_redraw()

	func _px() -> float:
		return maxf(1.0, floorf(size.y / 180.0))

	func _draw() -> void:
		if progress <= 0.0 or top_tex == null or bot_tex == null:
			return
		var s := _px()
		var h := size.y
		var mid := floorf(h * 0.5 / s) * s
		var jolt := 0.0
		if shake > 0.0:
			jolt = (s if int(t * 40.0) % 2 == 0 else -s) * ceilf(shake * 6.0) * 0.5
		# Closed: the top half's teeth sit in the bottom half's notches, seam centred on screen.
		# Open: both halves are just off screen. Positions snap to whole art pixels.
		var top_bottom := floorf(lerpf(-2.0 * s, mid + TEETH * 0.5 * s, progress) / s) * s + jolt
		var by := floorf(lerpf(h + 2.0 * s, mid - TEETH * 0.5 * s, progress) / s) * s + jolt
		var tile := TW * s
		var cols := int(ceilf(size.x / tile)) + 1
		var x0 := -fposmod(size.x * 0.5, tile)
		# top half
		var ty := top_bottom - TH * s
		if ty > 0.0:
			draw_rect(Rect2(0, 0, size.x, ty + s), FILL)
		for i in cols:
			draw_texture_rect(top_tex, Rect2(x0 + i * tile, ty, tile, TH * s), false)
		draw_rect(Rect2(0, top_bottom, size.x, s * 2.0), Color(0, 0, 0, 0.35))
		# bottom half
		for i in cols:
			draw_texture_rect(bot_tex, Rect2(x0 + i * tile, by, tile, TH * s), false)
		if by + TH * s < h:
			draw_rect(Rect2(0, by + TH * s - s, size.x, h - (by + TH * s) + s), FILL)
		# warning lamps (hard blink while moving, steady when sealed)
		var on := (not moving and progress >= 0.999) or fmod(t, 0.3) < 0.15
		var lc := lamp if on else lamp.darkened(0.7)
		for i in cols:
			var lx := x0 + i * tile
			draw_rect(Rect2(lx + 50.0 * s, ty + 20.0 * s, 2.0 * s, 2.0 * s), lc)
			draw_rect(Rect2(lx + 12.0 * s, by + 60.0 * s, 2.0 * s, 2.0 * s), lc)
			if on:
				draw_rect(Rect2(lx + 50.0 * s, ty + 20.0 * s, s, s), lc.lightened(0.5))
				draw_rect(Rect2(lx + 12.0 * s, by + 60.0 * s, s, s), lc.lightened(0.5))

func _ready() -> void:
	layer = 200
	process_mode = Node.PROCESS_MODE_ALWAYS
	overlay = ColorRect.new()
	overlay.color = Color.BLACK
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.modulate.a = 0.0
	add_child(overlay)

	shutter = BlastDoors.new()
	shutter.visible = false
	add_child(shutter)

func _fade(alpha: float, duration: float) -> void:
	_fade_generation += 1
	var generation := _fade_generation
	if is_instance_valid(_fade_tween):
		_fade_tween.kill()
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_fade_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_fade_tween.tween_property(overlay, "modulate:a", alpha, maxf(duration, 0.001))
	# Do not await a killable tween's finished signal: killed tweens never emit it.
	while generation == _fade_generation and _fade_tween.is_running():
		await get_tree().process_frame
	if generation == _fade_generation and alpha <= 0.0:
		overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE

func fade_to_black(duration: float = 0.5) -> void:
	await _fade(1.0, duration)

func fade_from_black(duration: float = 0.5) -> void:
	if transitioning:
		return # scene-ready callbacks must not reveal a half-loaded scene
	await _fade(0.0, duration)

func change_scene(path: String, duration: float = 0.5) -> void:
	if transitioning:
		return
	if not ResourceLoader.exists(path):
		push_error("Scene does not exist: " + path)
		return
	transitioning = true
	get_tree().paused = false
	await _fade(1.0, duration)
	await SceneDelay.timer(self, 0.2).timeout
	_set_shutter(0.0)
	var err := get_tree().change_scene_to_file(path)
	if err != OK:
		push_error("Scene load failed: " + path)
	else:
		await get_tree().scene_changed
		await get_tree().process_frame
		await get_tree().process_frame
	await _fade(0.0, duration)
	transitioning = false

# ---------------------------------------------------------------- blast doors
func _set_shutter(v: float) -> void:
	shutter_progress = v
	shutter.progress = v
	shutter.visible = v > 0.0
	shutter.queue_redraw()

func _run_shutter(to: float, duration: float, color: Color) -> void:
	_shutter_generation += 1
	var generation := _shutter_generation
	shutter.lamp = color
	if _shutter_tween != null and _shutter_tween.is_valid():
		_shutter_tween.kill()
	shutter.mouse_filter = Control.MOUSE_FILTER_STOP
	shutter.moving = true
	_shutter_tween = create_tween()
	if to >= 1.0:
		_play(sfx_close if sfx_close != null else load(DEFAULT_CLOSE), maxf(0.0, SLAM_AT - duration), maxf(0.0, duration - SLAM_AT))
		# heavy doors: accelerate shut, then a hard stop with a shake
		_shutter_tween.tween_method(_set_shutter, shutter_progress, 1.0, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_shutter_tween.tween_callback(func() -> void: shutter.shake = 0.18)
	else:
		_play(sfx_open if sfx_open != null else load(DEFAULT_OPEN))
		# unlatch jolt, a beat, then slide apart
		var from := shutter_progress
		var crack := maxf(0.0, from - 0.035)
		_shutter_tween.tween_method(_set_shutter, from, crack, duration * 0.12)
		_shutter_tween.tween_interval(duration * 0.12)
		_shutter_tween.tween_method(_set_shutter, crack, 0.0, duration * 0.76).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	while generation == _shutter_generation and _shutter_tween.is_running():
		await get_tree().process_frame
	if generation == _shutter_generation:
		shutter.moving = false
		if to <= 0.0:
			shutter.mouse_filter = Control.MOUSE_FILTER_IGNORE

## Blast doors slam shut (lamps blink in `color`).
func shutter_close(duration: float = 0.6, color: Color = Color(0.4, 0.9, 1.0)) -> void:
	await _run_shutter(1.0, duration, color)

## Blast doors unlatch and slide open.
func shutter_open(duration: float = 0.7, color: Color = Color(0.4, 0.9, 1.0)) -> void:
	await _run_shutter(0.0, duration, color)

func _play(stream: AudioStream, from: float = 0.0, delay: float = 0.0) -> void:
	if stream == null:
		return
	var pl := AudioStreamPlayer.new()
	pl.stream = stream
	pl.volume_db = sfx_volume_db
	pl.bus = &"SFX" if AudioServer.get_bus_index("SFX") != -1 else &"Master"
	add_child(pl)
	pl.finished.connect(pl.queue_free)
	if delay > 0.0:
		get_tree().create_timer(delay, true).timeout.connect(func() -> void:
			if is_instance_valid(pl):
				pl.play(from))
	else:
		pl.play(from)
