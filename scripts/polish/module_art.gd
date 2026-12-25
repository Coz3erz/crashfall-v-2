extends Node2D
class_name ModuleArt
## Draws a module from its hand-made pixel sprite sheet (sprites/modules/pixel, authored by
## tools/art/modules.py). One art pixel = 4 world units, the same grid as the astronaut.
##
## Layers per module:  <name>.png       8-frame strip, everything unlit
##                     <name>_glow.png  lit LEDs / coils / screens (faded in with power)
##                     <name>_tint.png  greyscale parts coloured at runtime (reactor plasma)
##                     <name>_dmg.png   scorch + cracks shown while broken
## The art is always drawn upright in world space (it is 3/4 view, lit from the top-left),
## even when the module node itself is rotated, like the reactor in game.tscn.

const GHOST_CODE := """shader_type canvas_item;
uniform vec4 tint : source_color = vec4(0.35, 0.85, 1.3, 1.0);
varying vec2 wpos;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}
void fragment() {
	float l = dot(COLOR.rgb, vec3(0.299, 0.587, 0.114));
	float lines = 0.72 + 0.28 * step(0.5, fract(wpos.y * 0.125));
	float sweep = step(0.985, fract(wpos.y * 0.004 - TIME * 0.5));
	vec3 c = tint.rgb * (0.3 + l * 1.1) * lines + tint.rgb * sweep * 0.5;
	COLOR = vec4(c, COLOR.a * 0.85);
}
"""

const PX := 4.0
const FRAMES := 8
const DIR := "res://sprites/modules/pixel/"
const SHEETS := {
	"Solar Panel": ["solar", 3.0],
	"Reactor": ["reactor", 7.0],
	"Life Support": ["life", 12.0],
	"Thermal Control": ["thermal", 6.0],
	"Comms": ["comms", 4.0],
	"Workshop": ["workshop", 6.0],
	"Lab": ["lab", 5.0],
	"Solar Splitter": ["splitter", 4.0],
}
## Light colour per machine, also used by Polish for the coloured floor light.
const LIGHT := {
	"Solar Panel": Color(1.0, 0.85, 0.45),
	"Reactor": Color(0.35, 0.95, 1.0),
	"Life Support": Color(0.4, 1.0, 0.85),
	"Thermal Control": Color(1.0, 0.55, 0.22),
	"Comms": Color(1.0, 0.45, 0.75),
	"Workshop": Color(1.0, 0.62, 0.3),
	"Lab": Color(0.4, 1.0, 0.8),
	"Solar Splitter": Color(1.0, 0.85, 0.4),
}
const CYAN := Color(0.37, 0.92, 1.0)
const HOT := Color(1.0, 0.42, 0.16)

static var _ghost_shader: Shader
static var _tex_cache: Dictionary = {}

var host: BaseModule
var kind: String = ""
var rect := Rect2(0, 0, 256, 256)
var ghost := false
var t := 0.0
var anim := 0.0
var power_k := 0.0
var broken_k := 0.0
var build_k := 1.0
var rng := RandomNumberGenerator.new()
var _blocked := false
var _synced := false
var _phase := 0.0
var _flicker := 1.0
var _was_on := false

var _base: Texture2D
var _glow: Texture2D
var _tint: Texture2D
var _dmg: Texture2D
var _icons: Texture2D
var _fps := 6.0
var _fw := 0
var _fh := 0

static func make_ghost_material() -> ShaderMaterial:
	if _ghost_shader == null:
		_ghost_shader = Shader.new()
		_ghost_shader.code = GHOST_CODE
	var m := ShaderMaterial.new()
	m.shader = _ghost_shader
	return m

static func light_color(module_name: String) -> Color:
	return LIGHT.get(module_name, Color(0.7, 0.85, 1.0))

static func _tex(path: String) -> Texture2D:
	if _tex_cache.has(path):
		return _tex_cache[path]
	var tx: Texture2D = load(path) if ResourceLoader.exists(path) else null
	_tex_cache[path] = tx
	return tx

func _ready() -> void:
	host = get_parent() as BaseModule
	if host == null:
		set_process(false)
		return
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	kind = host.module_name
	ghost = bool(host.get_meta("is_ghost", false))
	_phase = randf() * 10.0
	t = _phase
	anim = randf() * FRAMES
	rng.randomize()
	var col := host.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if col != null and col.shape is RectangleShape2D:
		var sz: Vector2 = (col.shape as RectangleShape2D).size
		rect = Rect2(col.position - sz * 0.5, sz)
	var sheet: Array = SHEETS.get(kind, [])
	if not sheet.is_empty():
		var n: String = sheet[0]
		_fps = sheet[1]
		_base = _tex(DIR + n + ".png")
		_glow = _tex(DIR + n + "_glow.png")
		_tint = _tex(DIR + n + "_tint.png")
		_dmg = _tex(DIR + n + "_dmg.png")
	_icons = _tex(DIR + "status.png")
	if _base != null:
		_fw = int(_base.get_width() / FRAMES)
		_fh = _base.get_height()
	if ghost:
		process_mode = Node.PROCESS_MODE_ALWAYS
		power_k = 1.0
		material = make_ghost_material()
		_sync_ghost()

func _is_active() -> bool:
	if ghost:
		return true
	if host.is_broken or host.is_constructing:
		return false
	if kind == "Solar Panel":
		return true
	if kind == "Reactor":
		return BaseManager.reactor_energy > 0.0
	return host.is_powered

func _process(delta: float) -> void:
	if host == null:
		return
	t += delta
	var on := _is_active()
	power_k = move_toward(power_k, 1.0 if on else 0.0, delta * (2.2 if on else 3.5))
	broken_k = move_toward(broken_k, 1.0 if host.is_broken else 0.0, delta * 6.0)
	build_k = clampf(host.build_progress / 100.0, 0.0, 1.0) if host.is_constructing else 1.0
	# fans / coils spin down instead of stopping dead
	anim += delta * _fps * maxf(power_k, 0.0)
	# lights stutter for a moment when a machine first gets power
	if on and not _was_on and not ghost:
		_flicker = 0.0
	_was_on = on
	if _flicker < 1.0:
		_flicker = minf(1.0, _flicker + delta * 1.6)
	if ghost:
		_sync_ghost()
	queue_redraw()

func _sync_ghost() -> void:
	var m := host.modulate
	var blocked := m.r > m.b * 1.4
	if _synced and blocked == _blocked:
		return
	_synced = true
	_blocked = blocked
	var tint := Color(1.8, 0.35, 0.3) if blocked else Color(0.35, 0.85, 1.3)
	(material as ShaderMaterial).set_shader_parameter("tint", tint)
	for ch in host.get_children():
		if ch is CanvasItem and (ch as CanvasItem).material is ShaderMaterial:
			((ch as CanvasItem).material as ShaderMaterial).set_shader_parameter("tint", tint)

# ---------------------------------------------------------------- drawing helpers
## World-upright transform centred on the footprint, in art pixels.
func _art_space() -> float:
	var wc := host.to_global(rect.get_center())
	var r := host.global_rotation
	var sz := rect.size
	if absf(sin(r)) > 0.7:
		sz = Vector2(sz.y, sz.x)
	var s := PX
	if _fw > 0:
		s = minf(sz.x / float(_fw), sz.y / float(_fh))
		s = maxf(1.0, floorf(s + 0.01)) if s >= 1.0 else s
	var xf := Transform2D(0.0, Vector2(s, s), 0.0, wc)
	draw_set_transform_matrix(get_global_transform().affine_inverse() * xf)
	return s

func _frame() -> int:
	if kind == "Solar Panel":
		# one sun glint every few seconds rather than a constant shimmer
		var cyc := fposmod(t * 0.9, 6.0)
		return int(cyc * 4.0) if cyc < 2.0 else 0
	return int(anim) % FRAMES

func _src(f: int, y0: float = 0.0, h: float = -1.0) -> Rect2:
	return Rect2(f * _fw, y0, _fw, _fh if h < 0.0 else h)

func _dst(y0: float = 0.0, h: float = -1.0) -> Rect2:
	return Rect2(-_fw * 0.5, -_fh * 0.5 + y0, _fw, _fh if h < 0.0 else h)

func _blit(tex: Texture2D, f: int, col: Color = Color.WHITE, off: Vector2 = Vector2.ZERO) -> void:
	if tex == null:
		return
	var d := _dst()
	d.position += off
	draw_texture_rect_region(tex, d, _src(f), col)

func _px_rect(x: float, y: float, w: float, h: float, col: Color) -> void:
	draw_rect(Rect2(-_fw * 0.5 + x, -_fh * 0.5 + y, w, h), col)

## 1-px outline that follows the sprite silhouette.
func _silhouette(f: int, col: Color) -> void:
	for o in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]:
		_blit(_base, f, col, o)

func _icon(idx: int, y_off: float, col: Color = Color.WHITE) -> void:
	if _icons == null:
		return
	var iw := 15.0
	var bob := 1.0 if fmod(t, 1.0) < 0.5 else 0.0
	draw_texture_rect_region(_icons, Rect2(-iw * 0.5, -_fh * 0.5 - 18.0 - bob + y_off, iw, 15.0), Rect2(idx * iw, 0, iw, 15), col)

# ---------------------------------------------------------------- main draw
func _draw() -> void:
	if host == null:
		return
	if _base == null:
		if kind == "Solar Splitter" and not host.is_constructing:
			_draw_splitter()
			return
		draw_rect(rect, Color(0.2, 0.22, 0.28))
		return
	_art_space()
	var f := _frame()
	if ghost:
		_blit(_base, f)
		_draw_blueprint()
		return
	if host.is_constructing:
		_draw_construct(f)
		return
	# contact shadow: the sprite itself, black, nudged down-right
	_blit(_base, f, Color(0, 0, 0, 0.38), Vector2(1, 2))
	if broken_k > 0.02:
		var blink := 1.0 if fmod(t, 0.5) < 0.25 else 0.35
		_silhouette(f, Color(1.0, 0.18, 0.12, broken_k * blink))
	var shake := Vector2.ZERO
	if host.is_broken and fmod(t, 1.7) < 0.12:
		shake = Vector2(float(rng.randi_range(-1, 1)), 0.0)
	var body := Color.WHITE.lerp(Color(0.78, 0.64, 0.62), broken_k)
	_blit(_base, f, body, shake)
	var on := power_k * _flicker_mul()
	if _tint != null:
		_blit(_tint, f, _tint_color(on), shake)
	_draw_gauges(on)
	if _glow != null:
		var g := on
		if host.is_broken:
			g = 0.9 if rng.randf() < 0.06 else 0.0   # dying LEDs spit now and then
		if g > 0.01:
			var k := 1.55 if GameSettings.glow_enabled() else 1.15
			_blit(_glow, f, Color(k, k, k, g), shake)
	if broken_k > 0.02 and _dmg != null:
		draw_texture_rect(_dmg, Rect2(_dst().position + shake, Vector2(_fw, _fh)), false, Color(1, 1, 1, broken_k))
	_draw_state()

func _flicker_mul() -> float:
	if _flicker >= 1.0:
		return 1.0
	# a few hard on/off stutters, then steady (feels like a breaker catching)
	var steps := [0.0, 1.0, 0.0, 0.0, 1.0, 0.3, 1.0, 1.0, 0.6, 1.0]
	return float(steps[mini(int(_flicker * steps.size()), steps.size() - 1)])

func _tint_color(on: float) -> Color:
	if kind == "Reactor":
		var e := clampf(BaseManager.reactor_energy / 100.0, 0.0, 1.0)
		var c := CYAN.lerp(HOT, clampf(1.0 - e * 1.6, 0.0, 1.0))
		var k := 1.0 + 0.45 * on
		return Color(c.r * k, c.g * k, c.b * k, on)
	return Color(1, 1, 1, on)

func _draw_gauges(on: float) -> void:
	match kind:
		"Reactor":
			var e := clampf(BaseManager.reactor_energy / 100.0, 0.0, 1.0)
			var c := CYAN.lerp(HOT, clampf(1.0 - e * 1.6, 0.0, 1.0))
			var n := int(round(21.0 * e))
			for x in [5.0, 22.0]:
				for i in n:
					var y := 41.0 - i
					var seg := 1.0 if i % 3 != 2 else 0.55
					var lit := seg * (0.55 + 0.75 * on)
					_px_rect(x, y, 1, 1, Color(c.r * lit, c.g * lit, c.b * lit))
			if e < 0.25 and fmod(t, 0.6) < 0.3:
				_px_rect(4, 20, 3, 23, Color(1, 0.3, 0.2, 0.25))
				_px_rect(21, 20, 3, 23, Color(1, 0.3, 0.2, 0.25))
		"Thermal Control":
			var g := clampf(BaseManager.temp_level / 100.0, 0.0, 1.0)
			var w := int(round(24.0 * g))
			var c := Color(0.35, 0.75, 1.0).lerp(Color(1.0, 0.55, 0.2), g)
			for i in w:
				var lit := 0.6 + 0.6 * on if i % 4 != 3 else 0.4
				_px_rect(12 + i, 36, 1, 2, Color(c.r * lit, c.g * lit, c.b * lit))

func _draw_state() -> void:
	if host.is_broken:
		_icon(0 if fmod(t, 0.5) < 0.25 else 1, 0.0)
	elif power_k < 0.5 and kind != "Solar Panel" and kind != "Reactor":
		_icon(2 if fmod(t, 0.9) < 0.6 else 3, 0.0, Color(1, 1, 1, 1.0 - power_k * 2.0))
	elif kind == "Reactor" and (BaseManager.reactor_energy <= 0.0 or BaseManager.outage):
		_icon(2 if fmod(t, 0.9) < 0.6 else 3, 0.0)

func _brackets(pad: float, arm: float, col: Color) -> void:
	var x0 := -_fw * 0.5 - pad
	var y0 := -_fh * 0.5 - pad
	var x1 := _fw * 0.5 + pad - 1.0
	var y1 := _fh * 0.5 + pad - 1.0
	for c in [[x0, y0, 1, 1], [x1, y0, -1, 1], [x0, y1, 1, -1], [x1, y1, -1, -1]]:
		var cx: float = c[0]
		var cy: float = c[1]
		draw_rect(Rect2(minf(cx, cx + c[2] * (arm - 1)), cy, arm, 1), col)
		draw_rect(Rect2(cx, minf(cy, cy + c[3] * (arm - 1)), 1, arm), col)

func _draw_construct(f: int) -> void:
	var cut := floorf(_fh * (1.0 - build_k))
	var holo := Color(0.35, 0.9, 1.25, 0.22 + 0.06 * sin(t * 6.0))
	if cut > 0.0:
		draw_texture_rect_region(_base, _dst(0.0, cut), _src(f, 0.0, cut), holo)
		var gy := 4.0
		while gy < cut:
			_px_rect(0, gy, _fw, 1, Color(0.4, 0.95, 1.0, 0.12))
			gy += 4.0
	if cut < _fh:
		_blit(_base, f, Color(0, 0, 0, 0.3), Vector2(1, 2))
		draw_texture_rect_region(_base, _dst(cut, _fh - cut), _src(f, cut, _fh - cut), Color.WHITE)
	# welding line with sparks
	var ly := clampf(cut, 0.0, _fh - 1.0)
	_px_rect(0, ly, _fw, 1, Color(0.75, 1.0, 1.0, 0.95))
	rng.seed = int(t * 14.0)
	for i in 4:
		var sx := float(rng.randi_range(0, _fw - 1))
		_px_rect(sx, ly - float(rng.randi_range(1, 3)), 1, 1, Color(1.0, 0.95, 0.6, 0.9))
	var blink := 0.6 + 0.4 * (1.0 if fmod(t, 0.4) < 0.2 else 0.0)
	_brackets(2.0, 5.0, Color(0.5, 1.0, 1.0, blink))

func _draw_blueprint() -> void:
	var gx := 8.0
	while gx < _fw:
		var gy := 0.0
		while gy < _fh:
			_px_rect(gx, gy, 1, 1, Color(1, 1, 1, 0.35))
			gy += 2.0
		gx += 8.0
	_brackets(2.0, 6.0, Color(1, 1, 1, 0.9))


## Solar Splitter has no sprite sheet: a chunky pixel junction box, one input LED, two output LEDs.
func _draw_splitter() -> void:
	var r := rect.grow(-8.0)
	var out := Color(0.047, 0.055, 0.094)
	draw_rect(r.grow(4.0), out)
	draw_rect(r, Color(0.27, 0.29, 0.38))
	draw_rect(Rect2(r.position, Vector2(r.size.x, 8)), Color(0.45, 0.48, 0.6))
	draw_rect(Rect2(r.position + Vector2(0, r.size.y - 8), Vector2(r.size.x, 8)), Color(0.16, 0.17, 0.24))
	var on := host.is_powered and not host.is_broken
	var blink := fmod(t, 0.5) < 0.25
	var c := r.get_center()
	draw_rect(Rect2(c - Vector2(20, 20), Vector2(40, 40)), out)
	draw_rect(Rect2(c - Vector2(16, 16), Vector2(32, 32)), Color(0.4, 0.9, 1.0, 0.9) if on else Color(0.2, 0.22, 0.28))
	for yy in [r.position.y + r.size.y * 0.25, r.position.y + r.size.y * 0.75]:
		draw_rect(Rect2(Vector2(r.end.x - 20, yy - 6), Vector2(12, 12)), Color(0.48, 1.0, 0.6) if on else Color(1.0, 0.3, 0.25, 0.9 if (host.is_broken and blink) else 0.3))
	draw_rect(Rect2(Vector2(r.position.x + 8, c.y - 6), Vector2(12, 12)), Color(1.0, 0.82, 0.35) if on else Color(0.2, 0.22, 0.28))
