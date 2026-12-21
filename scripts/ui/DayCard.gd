extends Control
class_name DayCard
## Pixel-art day / event cards, drawn on the same grid as the game art (320x180 art pixels,
## 4 screen pixels each at 720p). Three looks:
##   "dawn"   - DAY N intro: the sun comes up over the base, the day is scratched onto the sign.
##   "rescue" - the rescue lander touches down next to the base.
##   "banner" - a riveted steel plate with hazard ends slides across the screen.
## Art comes from sprites/ui/day (tools/art/panorama.py). Text uses the Silkscreen pixel font at
## whole multiples of the art pixel so letters sit on the same grid as everything else.

signal typed_char
signal stamped
signal scratched

const DIR := "res://sprites/ui/day/"
const W := 320
const H := 180
const LW := 384
const OX := 32
const SIGN := Vector2i(298, 124)
const CREAM := Color("fff1d6")
const AMBER := Color("f5cf55")
const INK := Color("170e2b")
const OUT := Color("0c0e18")
const CHALK := Color("e8dccd")
const CHALK_SH := Color("2a1d24")
const STEEL := [Color("1b1d2b"), Color("262938"), Color("343849"), Color("454b60"), Color("596277"), Color("737b90"), Color("8b93a6"), Color("a5b0c2")]

const T_TITLE := 0.55
const LETTER := 0.07
const CHAR := 0.028
const T_IN := 0.28
const PRE := 0.35          # rescue: game dithers to black before the scene appears

const DITHER := """shader_type canvas_item;
uniform float k = 0.0;
uniform float px = 4.0;
uniform vec4 tint : source_color = vec4(0.04, 0.03, 0.07, 1.0);
const float B[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
void fragment() {
	ivec2 p = ivec2(mod(floor(FRAGCOORD.xy / px), 4.0));
	float b = (B[p.y * 4 + p.x] + 0.5) / 16.0;
	COLOR = vec4(tint.rgb, step(b, k) * tint.a);
}
"""

static var _dither_shader: Shader

var mode := "banner"
var title := ""
var sub := ""
var col := Color(0.4, 0.9, 1.0)
var day := 1
var total := 7
var show_hint := true
var hint_text := "PRESS ANY KEY TO SKIP"
var duration := 4.0
var t := 0.0
var exit_k := 0.0

var font: Font
var _art: Control
var _back: ColorRect
var _front: ColorRect
var _skies: Array[Texture2D] = []
var _sun: Texture2D
var _far: Texture2D
var _mid: Texture2D
var _near: Texture2D
var _near_glow: Texture2D
var _lander: Texture2D
var _lander_glow: Texture2D
var _plate: ImageTexture
var _plate_key := Vector2i.ZERO
var _stars: Array[Vector3] = []
var _n_typed := 0
var _fired_stamp := false
var _fired_scratch := false
var _ox := 0.0
var _oy := 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	font = GameFont.get_font()
	if _dither_shader == null:
		_dither_shader = Shader.new()
		_dither_shader.code = DITHER
	_back = _dither_rect()
	_art = Control.new()
	_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_art.draw.connect(_draw_art)
	add_child(_art)
	_front = _dither_rect()
	if mode != "banner":
		for n in ["sky_dawn", "sky_mix1", "sky_mix2", "sky_mix3", "sky_day"]:
			_skies.append(load(DIR + n + ".png"))
		_sun = load(DIR + "sun.png")
		_far = load(DIR + "far.png")
		_mid = load(DIR + "mid.png")
		_near = load(DIR + "near.png")
		_near_glow = load(DIR + "near_glow.png")
		_lander = load(DIR + "lander.png")
		_lander_glow = load(DIR + "lander_glow.png")
		var rng := RandomNumberGenerator.new()
		rng.seed = 77 + day
		for i in 46:
			_stars.append(Vector3(rng.randi_range(0, W - 1), rng.randi_range(2, 74), rng.randf() * TAU))
	_update_fx()

func _dither_rect() -> ColorRect:
	var r := ColorRect.new()
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = _dither_shader
	r.material = m
	add_child(r)
	return r

# ---------------------------------------------------------------- timing
func _t_rule() -> float:
	return _t0() + T_TITLE + title.length() * LETTER

func _t_sub() -> float:
	if mode == "banner":
		return T_IN + 0.12
	return _t_rule() + 0.25

func _t_tally() -> float:
	return _t_sub() + sub.length() * CHAR + 0.15

func _t0() -> float:
	return PRE if mode == "rescue" else 0.0

func build_time() -> float:
	match mode:
		"dawn":
			return _t_tally() + 0.5
		"rescue":
			return maxf(_t_sub() + sub.length() * CHAR, _t0() + 2.6) + 0.2
	return _t_sub() + sub.length() * CHAR + 0.1

## Jump to the fully built state (used when the player skips).
func skip_to_end() -> void:
	t = maxf(t, build_time())
	_fired_stamp = true
	_fired_scratch = true
	_n_typed = sub.length()
	_update_fx()
	_art.queue_redraw()

func _process(delta: float) -> void:
	t += delta
	if not _fired_stamp and t >= (T_IN if mode == "banner" else _t0() + T_TITLE):
		_fired_stamp = true
		stamped.emit()
	var n := clampi(int((t - _t_sub()) / CHAR), 0, sub.length()) if t >= _t_sub() else 0
	while _n_typed < n:
		_n_typed += 1
		if sub[_n_typed - 1] != " ":
			typed_char.emit()
	if mode == "dawn" and not _fired_scratch and t >= _t_tally():
		_fired_scratch = true
		scratched.emit()
	_update_fx()
	_art.queue_redraw()

func _update_fx() -> void:
	if _back == null:
		return
	var s := _s()
	var fk := 0.0
	var bk := 0.0
	match mode:
		"dawn":
			fk = 1.0 - clampf(t / 0.45, 0.0, 1.0)
		"rescue":
			fk = clampf(t / PRE, 0.0, 1.0) if t < PRE else 1.0 - clampf((t - PRE) / 0.4, 0.0, 1.0)
		_:
			bk = 0.5 * _ease_out(clampf(t / T_IN, 0.0, 1.0)) * (1.0 - exit_k)
	fk = maxf(fk, exit_k if mode != "banner" else 0.0)
	for r in [_back, _front]:
		(r.material as ShaderMaterial).set_shader_parameter("px", s)
	(_front.material as ShaderMaterial).set_shader_parameter("k", fk)
	(_back.material as ShaderMaterial).set_shader_parameter("k", bk)

# ---------------------------------------------------------------- helpers
func _s() -> float:
	return maxf(1.0, floorf(size.y / float(H)))

static func _ease_out(x: float) -> float:
	return 1.0 - pow(1.0 - x, 4.0)

func _pr(x: float, y: float, c: Color, w: float = 1.0, h: float = 1.0) -> void:
	var s := _s()
	_art.draw_rect(Rect2(_ox + floorf(x) * s, _oy + floorf(y) * s, w * s, h * s), c)

func _layer(tex: Texture2D, drift: float, mod: Color = Color.WHITE) -> void:
	if tex == null:
		return
	var s := _s()
	var lx := _ox + (-OX + floorf(drift)) * s
	_art.draw_texture_rect(tex, Rect2(lx, _oy, LW * s, H * s), false, mod)
	if lx > 0.0:
		_art.draw_texture_rect_region(tex, Rect2(0, _oy, lx, H * s), Rect2(0, 0, 1, H), mod)
	var right := lx + LW * s
	if right < size.x:
		_art.draw_texture_rect_region(tex, Rect2(right, _oy, size.x - right, H * s), Rect2(LW - 1, 0, 1, H), mod)

## Text on the art grid. fpx = art pixels per font pixel. Returns the text width in art px.
func _text(txt: String, cx: float, cap_top: float, fpx: float, c: Color, shadow: Color = INK, accent: Color = Color(0, 0, 0, 0)) -> float:
	var s := _s()
	var fs := int(8.0 * fpx * s)
	var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var x := floorf((_ox + cx * s - w * 0.5) / s) * s
	var base := _oy + (cap_top + 5.0 * fpx) * s
	if accent.a > 0.0:
		_art.draw_string(font, Vector2(x + 2.0 * s, base + 2.0 * s), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, shadow)
		_art.draw_string(font, Vector2(x + s, base + s), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, accent)
	else:
		_art.draw_string(font, Vector2(x + s, base + s), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, shadow)
	_art.draw_string(font, Vector2(x, base), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)
	return w / s

func _fit(txt: String, options: Array, max_art_w: float) -> float:
	var s := _s()
	for f in options:
		var w: float = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, int(8.0 * f * s)).x / s
		if w <= max_art_w:
			return f
	return options[options.size() - 1]

func _art_w() -> float:
	return size.x / _s()

# ---------------------------------------------------------------- draw
func _draw_art() -> void:
	var s := _s()
	_ox = floorf((size.x - W * s) * 0.5)
	_oy = floorf((size.y - H * s) * 0.5)
	if mode == "banner":
		_ox = 0.0
		_draw_banner()
		return
	if mode == "rescue" and t < PRE:
		return
	_draw_panorama()
	_draw_card_text()

func _draw_panorama() -> void:
	var s := _s()
	var lt := t - _t0()
	var p := clampf(lt / maxf(duration - _t0(), 0.1), 0.0, 1.0)
	if mode == "rescue":
		p = 1.0
	var sky_i := clampi(int(p * 5.0), 0, 4)
	if mode == "rescue":
		sky_i = 4
	if _oy > 0.0:
		_art.draw_rect(Rect2(0, 0, size.x, _oy + s), Color("170e2b"))
		_art.draw_rect(Rect2(0, _oy + (H - 1) * s, size.x, size.y - _oy - (H - 1) * s), Color("2d1226"))
	_layer(_skies[sky_i], lt * 0.5)
	# stars fade out pixel by pixel as the sky brightens
	if sky_i <= 2:
		for st in _stars:
			var keep := (int(st.x * 7.0 + st.y) % 3) >= sky_i
			if keep and sin(t * 3.0 + st.z) > -0.6:
				_pr(_ox / s * 0.0 + st.x, st.y, Color("f4e8ff") if int(st.z * 10.0) % 4 else Color("b4d4e2"))
	# sun
	var sx := 236.0
	var sy := 60.0 if mode == "rescue" else floorf(lerpf(118.0, 74.0, 1.0 - pow(1.0 - p, 2.0)))
	if _sun != null:
		_art.draw_texture_rect(_sun, Rect2(_ox + (sx - 30.0) * s, _oy + (sy - 30.0) * s, 61.0 * s, 61.0 * s), false)
	var near_dx := minf(lt * 5.0, 30.0)
	_layer(_far, minf(lt * 1.5, 30.0))
	_layer(_mid, minf(lt * 3.0, 30.0))
	_layer(_near, near_dx)
	var flick := 1.0 if fmod(t * 7.0, 11.0) > 0.6 else 0.7
	_layer(_near_glow, near_dx, Color(1.15, 1.1, 1.0, flick))
	var ndx := -OX + floorf(near_dx)
	if mode == "dawn":
		var k := clampf((t - _t_tally()) / 0.4, 0.0, 1.0) if t >= _t_tally() else 0.0
		_tally(ndx, day - 1, k)
	else:
		_tally(ndx, total, 0.0)
		_draw_lander(ndx, lt)

func _mark_pts(k: int) -> Array[Vector2i]:
	var g := k / 5
	var i := k % 5
	var gx := SIGN.x + 5 + g * 15
	var out: Array[Vector2i] = []
	if i < 4:
		for j in 10:
			var wob := 1 if (j > 6 and (k % 3) == 1) else 0
			out.append(Vector2i(gx + i * 2 + wob, SIGN.y + 3 + j))
	else:
		var x0 := gx - 2
		var y0 := SIGN.y + 11
		var x1 := gx + 8
		var y1 := SIGN.y + 4
		var dx := absi(x1 - x0)
		var dy := -absi(y1 - y0)
		var sxs := 1 if x0 < x1 else -1
		var sys := 1 if y0 < y1 else -1
		var e := dx + dy
		while true:
			out.append(Vector2i(x0, y0))
			if x0 == x1 and y0 == y1:
				break
			var e2 := 2 * e
			if e2 >= dy:
				e += dy
				x0 += sxs
			if e2 <= dx:
				e += dx
				y0 += sys
	return out

func _tally(ndx: float, done: int, cur_k: float) -> void:
	var count := done + (1 if cur_k > 0.0 else 0)
	for k in mini(count, 10):
		var pts := _mark_pts(k)
		var n := pts.size() if k < done else int(ceilf(pts.size() * cur_k))
		for i in n:
			_pr(pts[i].x + ndx, pts[i].y + 1, CHALK_SH)
		for i in n:
			_pr(pts[i].x + ndx, pts[i].y, CHALK)
	# fresh chalk dust while scratching
	if cur_k > 0.0 and cur_k < 1.0:
		var pts := _mark_pts(done)
		var tip: Vector2i = pts[clampi(int(ceilf(pts.size() * cur_k)) - 1, 0, pts.size() - 1)]
		_pr(tip.x + ndx + 1, tip.y - 1, Color(1, 1, 1, 0.8))
		_pr(tip.x + ndx - 1, tip.y + 1, Color(1, 1, 1, 0.5))

func _draw_lander(ndx: float, lt: float) -> void:
	if _lander == null:
		return
	var s := _s()
	var lx := 262.0
	var ground := 147.0
	var land_t := 2.4
	var k := clampf(lt / land_t, 0.0, 1.0)
	var y := floorf(lerpf(-34.0, ground - 22.0, 1.0 - pow(1.0 - k, 3.0)))
	var f := int(t / 0.08) % 2
	var src := Rect2(f * 20, 0, 20, 30)
	var dst := Rect2(_ox + (lx + ndx - 10.0) * s, _oy + y * s, 20.0 * s, 30.0 * s)
	var flame := lt < land_t + 0.35
	if flame:
		_art.draw_texture_rect_region(_lander, dst, src)
		_art.draw_texture_rect_region(_lander_glow, dst, src, Color(1.2, 1.15, 1.0, 1.0))
	else:
		# engine off: draw the hull only (flame rows are the lower part of the sprite)
		_art.draw_texture_rect_region(_lander, Rect2(dst.position, Vector2(20.0 * s, 20.0 * s)), Rect2(f * 20, 0, 20, 20))
		_art.draw_texture_rect_region(_lander, Rect2(dst.position + Vector2(0, 20.0 * s), Vector2(20.0 * s, 3.0 * s)), Rect2(f * 20, 20, 20, 3))
	# touchdown dust kicked out sideways in pixel puffs
	var dt := lt - land_t + 0.15
	if dt > 0.0 and dt < 0.9:
		for i in 6:
			var dir := -1.0 if i % 2 == 0 else 1.0
			var dist := floorf((4.0 + i * 2.0) * (1.0 - pow(1.0 - dt / 0.9, 2.0)) * 2.0)
			var a := 1.0 - dt / 0.9
			_pr(lx + ndx + dir * (6.0 + dist), ground - 1.0 - float(i % 3), Color(0.85, 0.55, 0.42, a), 2.0, 1.0)

func _draw_card_text() -> void:
	var lt := t - _t0()
	# title drops in letter by letter, one pixel step each
	var tf := _fit(title, [3.0, 2.0, 1.0], W - 24.0) if mode == "dawn" else _fit(title, [2.0, 1.0], W - 24.0)
	var cap_top := 22.0 if mode == "dawn" else 18.0
	var shown := clampi(int((lt - T_TITLE) / LETTER) + 1, 0, title.length()) if lt >= T_TITLE else 0
	if shown > 0:
		var s := _s()
		var fs := int(8.0 * tf * s)
		var full_w := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x / s
		var x0 := floorf(160.0 - full_w * 0.5)
		for i in shown:
			var ch := title[i]
			var pre_w := font.get_string_size(title.substr(0, i), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x / s
			var cw := font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x / s
			var age := lt - T_TITLE - i * LETTER
			var drop := -2.0 if age < 0.05 else 0.0
			_text(ch, x0 + pre_w + cw * 0.5, cap_top + drop, tf, CREAM, INK, col.darkened(0.15))
		# rule under the title grows in 2-px steps
		var rk := clampf((lt - (T_TITLE + title.length() * LETTER)) / 0.3, 0.0, 1.0)
		var rw := floorf(full_w * rk / 2.0) * 2.0
		if rw > 0.0:
			var ry := cap_top + 5.0 * tf + 4.0
			_pr(160.0 - rw * 0.5 + 1.0, ry + 1.0, INK, rw, 1.0)
			_pr(160.0 - rw * 0.5, ry, col.lightened(0.2), rw, 1.0)
	if _n_typed > 0:
		var sf := _fit(sub, [1.0, 0.75, 0.5], W - 16.0)
		var sub_top := cap_top + 5.0 * tf + 9.0
		var full := font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, int(8.0 * sf * _s())).x / _s()
		# type left-to-right from where the full line will sit, so it never re-centres
		var part := sub.substr(0, _n_typed)
		var pw := font.get_string_size(part, HORIZONTAL_ALIGNMENT_LEFT, -1, int(8.0 * sf * _s())).x / _s()
		_text(part, 160.0 - full * 0.5 + pw * 0.5, sub_top, sf, AMBER, INK)
		if _n_typed < sub.length() and fmod(t, 0.3) < 0.15:
			_pr(160.0 - full * 0.5 + pw + 1.0, sub_top, AMBER, 1.0, 5.0 * sf)
	_draw_hint(170.0, 1.0)

func _draw_hint(y: float, a: float) -> void:
	if not show_hint or t < build_time() * 0.35:
		return
	if fmod(t, 1.2) > 0.85:
		return
	_text(hint_text, _art_w() * 0.5 - _ox / _s(), y, 0.5, Color(CREAM.r, CREAM.g, CREAM.b, 0.75 * a), Color(INK.r, INK.g, INK.b, 0.75 * a))

# ---------------------------------------------------------------- banner
func _build_plate(aw: int, ph: int) -> void:
	var key := Vector2i(aw, ph)
	if _plate != null and _plate_key == key:
		return
	_plate_key = key
	var img := Image.create(aw, ph, false, Image.FORMAT_RGBA8)
	var hi := col.lightened(0.3)
	var lo := col.darkened(0.4)
	img.fill(STEEL[1])
	for x in aw:
		img.set_pixel(x, 0, OUT)
		img.set_pixel(x, 1, hi)
		img.set_pixel(x, 2, col)
		img.set_pixel(x, 3, OUT)
		img.set_pixel(x, 4, STEEL[3])
		img.set_pixel(x, ph - 5, STEEL[0])
		img.set_pixel(x, ph - 4, OUT)
		img.set_pixel(x, ph - 3, col)
		img.set_pixel(x, ph - 2, lo)
		img.set_pixel(x, ph - 1, OUT)
	# brushed-steel speckle + panel seams with rivets
	for y in range(5, ph - 5):
		for x in aw:
			var hsh := (x * 73 + y * 151) % 97
			if hsh == 0:
				img.set_pixel(x, y, STEEL[2])
			elif hsh == 1:
				img.set_pixel(x, y, STEEL[0])
	var seam := 40
	while seam < aw - 14:
		for y in range(5, ph - 5):
			img.set_pixel(seam, y, STEEL[0])
			img.set_pixel(seam + 1, y, STEEL[2])
		for ry in [6, ph - 8]:
			for rx in [seam - 3, seam + 4]:
				img.set_pixel(rx, ry, STEEL[7])
				img.set_pixel(rx + 1, ry + 1, OUT)
		seam += 40
	# hazard ends
	for y in range(4, ph - 4):
		for x in 12:
			var c := col if ((x + y) / 3) % 2 == 0 else OUT
			img.set_pixel(x, y, c)
			img.set_pixel(aw - 1 - x, y, col if ((x + y) / 3) % 2 == 0 else OUT)
		img.set_pixel(12, y, OUT)
		img.set_pixel(aw - 13, y, OUT)
	_plate = ImageTexture.create_from_image(img)

func _draw_banner() -> void:
	var s := _s()
	var aw := int(ceilf(size.x / s))
	var ah := int(floorf(size.y / s))
	var has_sub := sub != ""
	var ph := 40 if has_sub else 28
	var y0 := float((ah - ph) / 2)
	var k_in := _ease_out(clampf(t / T_IN, 0.0, 1.0))
	var xo := floorf(-(1.0 - k_in) * aw) + floorf(exit_k * exit_k * aw)
	if t >= T_IN and t < T_IN + 0.07:
		y0 += 1.0                                         # thunk as it lands
	_build_plate(aw, ph)
	_art.draw_texture_rect(_plate, Rect2(Vector2(0, (y0 + 1.0) * s) + Vector2(xo * s + s, 0), Vector2(aw * s, ph * s)), false, Color(0, 0, 0, 0.4))
	_art.draw_texture_rect(_plate, Rect2(Vector2(xo * s, y0 * s), Vector2(aw * s, ph * s)), false)
	var cx := aw * 0.5 + xo
	var tf := _fit(title, [2.0, 1.0], aw - 40.0)
	var cap := y0 + (7.0 if has_sub else 8.0)
	_text(title, cx, cap, tf, CREAM, OUT, col.darkened(0.2))
	if has_sub and _n_typed > 0:
		var sf := _fit(sub, [1.0, 0.75, 0.5], aw - 36.0)
		var full := font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, int(8.0 * sf * s)).x / s
		var part := sub.substr(0, _n_typed)
		var pw := font.get_string_size(part, HORIZONTAL_ALIGNMENT_LEFT, -1, int(8.0 * sf * s)).x / s
		_text(part, cx - full * 0.5 + pw * 0.5, cap + 5.0 * tf + 5.0, sf, AMBER, OUT)
	# day pips along the bottom of the plate
	if total > 1 and total <= 12:
		var pw := 5.0
		var gap := 2.0
		var tw := total * pw + (total - 1) * gap
		var px := floorf(cx - tw * 0.5)
		var py := y0 + ph - 8.0
		for i in total:
			var d := i + 1
			var c: Color = STEEL[3]
			if d < day:
				c = col
			elif d == day:
				c = AMBER if fmod(t, 0.8) < 0.5 else AMBER.darkened(0.45)
			_pr(px + i * (pw + gap), py + 1.0, OUT, pw, 2.0)
			_pr(px + i * (pw + gap), py, c, pw, 2.0)
	if exit_k <= 0.0:
		_draw_hint(y0 + ph + 6.0, k_in)
