extends Control
## CRASHFALL title screen: a quiet star field, Mars hanging off the right edge,
## the title, and a short list of plain text buttons.

@export var game_title: String = "CRASHFALL"
@export var version_text: String = "v2.0"
@export_file("*.tscn") var play_scene: String = "res://scenes/main scenes/cutscene.tscn"
@export_file("*.tscn") var tutorial_scene: String = "res://scenes/main scenes/tutorial.tscn"
@export var options_scene: String = "res://scenes/main scenes/options.tscn"

const INK := Color(0.93, 0.9, 0.86)        ## warm off-white for text
const DIM := Color(0.62, 0.6, 0.6)
const ACCENT := Color(0.98, 0.45, 0.28)    ## Mars orange

const PLANET_SHADER := """
shader_type canvas_item;
uniform float time = 0.0;
uniform vec3 light_dir = vec3(-0.75, -0.35, 0.55);

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
float fbm(vec2 p) {
	float v = 0.0; float a = 0.5;
	for (int i = 0; i < 5; i++) { v += a * noise(p); p *= 2.03; a *= 0.5; }
	return v;
}
void fragment() {
	// UV spans a square a bit larger than the planet so the atmosphere has room.
	vec2 p = (UV - 0.5) * 2.0 / 0.84;
	float r2 = dot(p, p);
	vec3 L = normalize(light_dir);
	if (r2 > 1.0) {
		// thin atmosphere glow on the lit edge only
		float d = sqrt(r2) - 1.0;
		float lit = clamp(dot(normalize(vec3(p, 0.0)), L) * 0.8 + 0.35, 0.0, 1.0);
		float glow = exp(-d * 22.0) * lit;
		COLOR = vec4(vec3(1.0, 0.55, 0.35) * glow, glow * 0.85);
	} else {
		vec3 n = vec3(p, sqrt(1.0 - r2));
		// slowly spinning surface: longitude shifts with time
		vec2 sp = vec2(atan(n.x, n.z) + time * 0.02, asin(n.y)) * vec2(1.6, 2.2);
		float h = fbm(sp * 2.2);
		float craters = smoothstep(0.62, 0.68, fbm(sp * 6.0 + 9.0)) * 0.25;
		vec3 low = vec3(0.42, 0.14, 0.07);
		vec3 high = vec3(0.86, 0.43, 0.22);
		vec3 col = mix(low, high, smoothstep(0.3, 0.75, h)) - craters * 0.3;
		float cap = smoothstep(0.86, 0.95, abs(n.y) + (h - 0.5) * 0.12);   // polar ice
		col = mix(col, vec3(0.95, 0.9, 0.86), cap * 0.8);
		float diff = clamp(dot(n, L), 0.0, 1.0);
		float shade = smoothstep(-0.05, 0.6, diff);
		vec3 lit = col * (0.04 + 1.05 * shade);
		float rim = pow(1.0 - n.z, 3.0) * clamp(dot(normalize(vec3(p, 0.0)), L) + 0.3, 0.0, 1.0);
		lit += vec3(1.0, 0.5, 0.3) * rim * 0.45;
		float edge = smoothstep(1.0, 0.985, r2);
		COLOR = vec4(lit, edge);
	}
}
"""

var _items: Array[Dictionary] = []
var _hits: Array[Rect2] = []
var _sel := 0
var _hover: Array[float] = []               ## per-item eased highlight 0..1
var _t := 0.0
var _busy := false
var _in_options := false
var _book: Encyclopedia
var _options: Control
var _planet: ColorRect
var _stars: Array[Vector3] = []            ## x, y (0..1), size
var _blip: AudioStreamPlayer
var _font: Font
var _logo_font: Font
var _snap: RunSnapshot
var _endless_snap: RunSnapshot
var _confirm := false
var _confirm_sel := 0                       ## 0 = cancel (safe default)
var _confirm_hits: Array[Rect2] = []
var _confirm_t := 0.0
var _menu_a := 1.0          ## menu fade: 1 = shown, 0 = hidden behind a sub-screen
var _menu_target := 1.0
var _planet_base := Vector2.ZERO
var _endless := false        ## the pending new run is an Endless Mode run

func _ready() -> void:
	TestMode.leave()
	GameAudio.set_menu_music(true)
	set_meta("no_polish", true)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = GameFont.get_font()
	_logo_font = load("res://resources/fonts/Cynatar.otf")
	if _logo_font == null:
		_logo_font = _font
	var rng := RandomNumberGenerator.new()
	rng.seed = 7   # same sky every launch
	for i in 170:
		_stars.append(Vector3(rng.randf(), rng.randf(), rng.randf_range(0.6, 1.9) if rng.randf() < 0.9 else 2.4))
	var sky := ColorRect.new()
	sky.color = Color(0.012, 0.012, 0.025)
	sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sky.show_behind_parent = true
	sky.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(sky)
	_planet = ColorRect.new()
	_planet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = PLANET_SHADER
	mat.shader = sh
	_planet.material = mat
	_planet.show_behind_parent = true   # stars/text/overlay draw on top of it, not under it
	add_child(_planet)
	resized.connect(_layout)
	_layout()
	_blip = AudioStreamPlayer.new()
	_blip.bus = &"SFX"
	_blip.stream = SynthSfx.beep_wav()
	_blip.volume_db = -16.0
	add_child(_blip)
	_build_items()

func _build_items() -> void:
	_items.clear()
	_endless_snap = SaveManager.use_slot(true)
	_snap = SaveManager.use_slot(false)
	if _snap != null:
		_items.append({"label": "Continue", "act": "continue", "note": "Day %d" % _snap.day})
	_items.append({"label": "New Game", "act": "new"})
	var e := {"label": "Endless Mode", "act": "endless"}
	var best := GameManager.best_endless() - GameManager.total_days
	if not GameManager.endless_unlocked() and _endless_snap == null:
		e["locked"] = true
		e["note"] = "Survive all %d days to unlock" % GameManager.total_days
	elif _endless_snap != null:
		e["note"] = "Day %d%s" % [maxi(1, _endless_snap.day - GameManager.total_days), "   Best: day %d" % best if best > 0 else ""]
	elif best > 0:
		e["note"] = "Best: day %d" % best
	_items.append(e)
	_items.append({"label": "How to Play", "act": "how"})
	_items.append({"label": "Journal", "act": "book"})
	_items.append({"label": "Options", "act": "options"})
	if not OS.has_feature("web"):
		_items.append({"label": "Quit", "act": "quit"})
	_hover.resize(_items.size())
	_hover.fill(0.0)
	_sel = 0

func _layout() -> void:
	if _planet == null:
		return
	var vs := size
	var d := maxf(vs.y * 1.25, 520.0)
	# Mostly off the right edge, so it frames the menu instead of competing with it.
	_planet.size = Vector2(d, d)
	_planet_base = Vector2(vs.x - d * 0.52, vs.y * 0.5 - d * 0.42)
	_planet.position = _planet_base

func _process(delta: float) -> void:
	_t += delta
	var sub_open := _in_options or is_instance_valid(_book)
	_menu_target = 0.0 if sub_open else 1.0
	_menu_a = move_toward(_menu_a, _menu_target, delta * 4.5)
	modulate.a = 1.0
	if _planet != null:
		_planet.modulate.a = _menu_a
		var e := 1.0 - _menu_a
		_planet.position = _planet_base + Vector2(-e * 40.0, 0.0)   # same slide as the menu text
	if sub_open and _menu_a <= 0.0:
		return
	for i in _hover.size():
		var target := 1.0 if i == _sel else 0.0
		_hover[i] = lerpf(_hover[i], target, 1.0 - exp(-14.0 * delta))
	if _confirm:
		_confirm_t = minf(1.0, _confirm_t + delta * 5.0)
	(_planet.material as ShaderMaterial).set_shader_parameter("time", _t)
	queue_redraw()

# ------------------------------------------------------------------ drawing
func _draw() -> void:
	if _menu_a <= 0.0:
		return
	var vs := size
	self_modulate.a = _menu_a
	draw_set_transform(Vector2(-(1.0 - _menu_a) * 40.0, 0.0), 0.0, Vector2.ONE)
	# Clip: stars never draw over the planet disc (+ a little for the atmosphere rim).
	var pc := _planet.position + _planet.size * 0.5
	var pr := _planet.size.x * 0.5 * 0.84 + 3.0
	var pr2 := pr * pr
	for s in _stars:
		var sp := Vector2(s.x * vs.x, s.y * vs.y)
		if sp.distance_squared_to(pc) < pr2:
			continue
		var tw := 0.55 + 0.45 * sin(_t * (0.6 + s.z) + s.x * 40.0)
		var c := Color(1.0, 0.96, 0.92, (0.25 + 0.5 * tw) * minf(s.z, 1.4) / 1.4)
		draw_circle(sp, s.z * 0.6, c)

	var intro := clampf(_t / 1.1, 0.0, 1.0)
	intro = 1.0 - pow(1.0 - intro, 3.0)
	var lx := maxf(vs.x * 0.08, 48.0)

	# title
	var tfs := clampi(int(minf(vs.x * 0.11, vs.y * 0.17)), 54, 150)
	var ty := vs.y * 0.3
	draw_string(_logo_font, Vector2(lx + 3, ty + 4), game_title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs, Color(0, 0, 0, 0.6 * intro))
	draw_string(_logo_font, Vector2(lx, ty), game_title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs, Color(INK, intro))

	# buttons
	var fs := clampi(int(vs.y * 0.042), 22, 36)
	var step := fs * 1.75
	var top := ty + tfs * 0.55 + fs
	_hits.clear()
	for i in _items.size():
		var e := clampf((_t - 0.25 - i * 0.07) * 3.0, 0.0, 1.0)
		e = 1.0 - pow(1.0 - e, 3.0)
		var h: float = _hover[i]
		var label: String = _items[i].label
		var y := top + i * step
		var x := lx + h * 14.0 - (1.0 - e) * 24.0
		var tw := _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		_hits.append(Rect2(lx - 16.0, y - fs * 1.05, maxf(tw + 120.0, 260.0), step))
		var col := DIM.lerp(INK, h) if not _items[i].has("locked") else Color(DIM, 1.0).darkened(0.4)
		draw_string(_font, Vector2(x, y), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(col, e))
		if _items[i].has("note"):
			var nfs := int(fs * 0.55)
			draw_string(_font, Vector2(x + tw + 14.0, y - 2.0), _items[i].note, HORIZONTAL_ALIGNMENT_LEFT, -1, nfs, Color(ACCENT, 0.85 * e))
		if h > 0.02:
			_draw_stroke(Vector2(x, y + fs * 0.28), tw * h, Color(ACCENT, h * e), i)

	var vfs := 14
	var vw := _font.get_string_size(version_text, HORIZONTAL_ALIGNMENT_LEFT, -1, vfs).x
	draw_string(_font, Vector2(vs.x - vw - 22.0, vs.y - 18.0), version_text, HORIZONTAL_ALIGNMENT_LEFT, -1, vfs, Color(INK, 0.4))

	if _confirm:
		_draw_confirm(vs, fs)

## A slightly uneven brush-like underline (seeded per item so it doesn't jitter).
func _draw_stroke(from: Vector2, length: float, col: Color, seed_i: int) -> void:
	if length < 2.0:
		return
	var pts := PackedVector2Array()
	var n := 10
	for k in n + 1:
		var f := float(k) / n
		var wob := sin(f * 5.0 + seed_i * 1.7) * 1.2 + sin(f * 13.0 + seed_i) * 0.5
		pts.append(from + Vector2(f * length, wob - f * 1.5))
	draw_polyline(pts, col, 3.0, true)

func _draw_confirm(vs: Vector2, fs: int) -> void:
	var a := _confirm_t
	draw_rect(Rect2(Vector2.ZERO, vs), Color(0.0, 0.0, 0.01, 0.78 * a))
	var cx := vs.x * 0.5
	var y := vs.y * 0.42 + (1.0 - a) * 16.0
	var line1 := "Endless Mode" if _endless else "Start a new game?"
	var line2 := ("You're on day %d. Starting over deletes it." % maxi(1, _endless_snap.day - GameManager.total_days)) if _endless and _endless_snap != null else "Your Day %d save will be replaced." % (_snap.day if _snap != null else 1)
	var w1 := _font.get_string_size(line1, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(_font, Vector2(cx - w1 * 0.5, y), line1, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(INK, a))
	var sfs := int(fs * 0.62)
	var w2 := _font.get_string_size(line2, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs).x
	draw_string(_font, Vector2(cx - w2 * 0.5, y + fs * 1.1), line2, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs, Color(DIM, a))
	_confirm_hits.clear()
	var labels := ["Continue" if _endless else "Cancel", "Start over"]
	var by := y + fs * 2.9
	for i in 2:
		var tw := _font.get_string_size(labels[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var bx := cx - tw - 40.0 if i == 0 else cx + 40.0
		_confirm_hits.append(Rect2(bx - 18.0, by - fs * 1.1, tw + 36.0, fs * 1.7))
		var sel := i == _confirm_sel
		draw_string(_font, Vector2(bx, by), labels[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(INK if sel else DIM, a))
		if sel:
			_draw_stroke(Vector2(bx, by + fs * 0.28), tw, Color(ACCENT, a), 3 + i)

# ------------------------------------------------------------------ input
func _input(event: InputEvent) -> void:
	if _busy or _in_options or is_instance_valid(_book) or not GameAudio._web_audio_unlocked:
		return
	event = InputSupport.menu_event(event)
	if _confirm:
		_confirm_input(event)
		return
	var touch: bool = event is InputEventScreenTouch and event.pressed
	if event is InputEventMouseMotion:
		for i in _hits.size():
			if _hits[i].has_point(event.position) and i != _sel:
				_select(i)
	elif (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) or touch:
		for i in _hits.size():
			if _hits[i].has_point(event.position):
				_sel = i
				_activate()
				return
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_UP, KEY_W:
				_select((_sel - 1 + _items.size()) % _items.size())
			KEY_DOWN, KEY_S:
				_select((_sel + 1) % _items.size())
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				_activate()

func _confirm_input(event: InputEvent) -> void:
	var touch: bool = event is InputEventScreenTouch and event.pressed
	if event is InputEventMouseMotion:
		for i in _confirm_hits.size():
			if _confirm_hits[i].has_point(event.position) and i != _confirm_sel:
				_confirm_sel = i
				_tick(1.1 + 0.2 * i)
	elif (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) or touch:
		for i in _confirm_hits.size():
			if _confirm_hits[i].has_point(event.position):
				_confirm_sel = i
				_confirm_choose()
				return
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_LEFT, KEY_RIGHT, KEY_A, KEY_D, KEY_TAB:
				_confirm_sel = 1 - _confirm_sel
				_tick(1.1 + 0.2 * _confirm_sel)
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				_confirm_choose()
			KEY_ESCAPE, KEY_BACKSPACE:
				_tick(0.9)
				_confirm = false

func _confirm_choose() -> void:
	_tick(1.6 if _confirm_sel == 1 else 0.9)
	_confirm = false
	if _confirm_sel == 1:
		_new_game()
	elif _endless:
		_continue(true)

func _tick(pitch: float) -> void:
	_blip.pitch_scale = pitch
	_blip.play()

func _select(i: int) -> void:
	_sel = i
	_tick(1.1 + 0.06 * i)

func _activate() -> void:
	_tick(1.6)
	match String(_items[_sel].act):
		"continue":
			_continue()
		"new":
			_endless = false
			if _snap != null:
				_confirm = true
				_confirm_sel = 0
				_confirm_t = 0.0
			else:
				_new_game()
		"endless":
			if _items[_sel].has("locked"):
				_tick(0.6)
				return
			_endless = true
			if _endless_snap != null:
				_confirm = true
				_confirm_sel = 0
				_confirm_t = 0.0
			else:
				_new_game()
		"how":
			_replay_tutorial()
		"book":
			_book = Encyclopedia.new()
			add_child(_book)
			_book.closed.connect(func() -> void: _book = null)
		"options":
			_open_options()
		"quit":
			get_tree().quit()

## How to Play replay: sandboxed, returns to this menu, never restarts or writes the saved run.
func _replay_tutorial() -> void:
	if _busy:
		return
	_busy = true
	SaveManager.enter_sandbox()
	SaveManager.tutorial_return = "menu"
	GameAudio.set_menu_music(false)
	Transition.change_scene(tutorial_scene)

func _new_game() -> void:
	if _busy:
		return
	SaveManager.begin_new_run(_endless)
	if not _endless:   # endless keeps everything you wrote down in the campaign
		Journal.reset()   # a new survivor starts a blank notebook
	_start(play_scene)

func _continue(endless := false) -> void:
	if _busy:
		return
	if SaveManager.begin_continue(endless) == null:
		_build_items()   # slot vanished or became unreadable; refresh instead of failing
		return
	_busy = true
	GameAudio.set_menu_music(false)
	Transition.change_scene("res://scenes/main scenes/game.tscn")

func _start(path: String) -> void:
	if _busy:
		return
	_busy = true
	GameAudio.set_menu_music(false)
	GameManager.restart_all()
	if _endless:
		GameManager.start_endless()
		path = "res://scenes/main scenes/game.tscn"   # endless never runs the intro/tutorial
	Transition.change_scene(path)

func _open_options() -> void:
	if _in_options:
		return
	var scene := load(options_scene) as PackedScene
	if scene == null:
		return
	_in_options = true
	queue_redraw()
	_options = scene.instantiate() as Control
	_options.set_meta("no_polish", true)
	_options.set_meta("embedded_options", true)
	_options.tree_exited.connect(_on_options_closed)
	add_child(_options)
	_options.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

## Called by options as it starts fading out, so the menu fades back in at the same time.
func _on_options_closing() -> void:
	_in_options = false

func _on_options_closed() -> void:
	_options = null
	_in_options = false
