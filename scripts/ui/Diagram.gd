extends RefCounted
class_name Diagram
## Shared "drawn by hand" helpers for paper UIs (supply sheet, item card, encyclopedia).
## Everything is seeded so nothing jitters between frames.
##
## Shape list format (coords are 0..1 inside the box):
##   {"shape": "rect",   "pos": [x, y], "size": [w, h], "fill": false}
##   {"shape": "circle", "pos": [x, y], "r": 0.1}          (r is a fraction of box width)
##   {"shape": "arc",    "pos": [x, y], "r": 0.2, "from": deg, "to": deg}
##   {"shape": "line",   "from": [x, y], "to": [x, y]}
##   {"shape": "arrow",  "from": [x, y], "to": [x, y]}
##   {"shape": "wave",   "from": [x, y], "to": [x, y], "amp": 0.03, "waves": 3}
##   {"shape": "label",  "pos": [x, y], "text": "O2"}

static func draw(ci: CanvasItem, shapes: Array, box: Rect2, col: Color, font: Font) -> void:
	var w := 2.0
	for sh in shapes:
		if not (sh is Dictionary):
			continue
		match str(sh.get("shape", "")):
			"rect":
				var r := Rect2(_p(box, sh.get("pos")), _v(sh.get("size")) * box.size)
				if bool(sh.get("fill", false)):
					hatch(ci, r, 1.0, Color(col, col.a * 0.55))
				hand_rect(ci, r, col, int(r.position.x + r.position.y), w)
			"circle":
				ci.draw_arc(_p(box, sh.get("pos")), float(sh.get("r", 0.1)) * minf(box.size.x, box.size.y), 0.0, TAU, 40, col, w, true)
			"arc":
				ci.draw_arc(_p(box, sh.get("pos")), float(sh.get("r", 0.2)) * minf(box.size.x, box.size.y),
					deg_to_rad(float(sh.get("from", 0.0))), deg_to_rad(float(sh.get("to", 180.0))), 32, col, w, true)
			"line":
				ci.draw_line(_p(box, sh.get("from")), _p(box, sh.get("to")), col, w, true)
			"arrow":
				var a := _p(box, sh.get("from"))
				var b := _p(box, sh.get("to"))
				ci.draw_line(a, b, col, w, true)
				var d := (b - a).normalized() * 9.0
				ci.draw_line(b, b - d.rotated(0.45), col, w, true)
				ci.draw_line(b, b - d.rotated(-0.45), col, w, true)
			"wave":
				var a := _p(box, sh.get("from"))
				var b := _p(box, sh.get("to"))
				var amp := float(sh.get("amp", 0.03)) * box.size.y
				var waves := float(sh.get("waves", 3.0))
				var n := (b - a).normalized().orthogonal()
				var pts := PackedVector2Array()
				for k in 25:
					var f := k / 24.0
					pts.append(a.lerp(b, f) + n * sin(f * waves * TAU) * amp)
				ci.draw_polyline(pts, col, w, true)
			"label":
				var t := str(sh.get("text", ""))
				var fs := clampi(int(box.size.x * 0.055), 11, 18)
				var tw := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				ci.draw_string(font, _p(box, sh.get("pos")) - Vector2(tw * 0.5, 0.0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)

static func _p(box: Rect2, v: Variant) -> Vector2:
	return box.position + _v(v) * box.size

static func _v(v: Variant) -> Vector2:
	if v is Array and v.size() >= 2:
		return Vector2(float(v[0]), float(v[1]))
	return Vector2.ZERO

## Slightly uneven pen stroke.
static func stroke(ci: CanvasItem, from: Vector2, length: float, col: Color, seed_i: int, width := 2.0) -> void:
	if length < 2.0:
		return
	var pts := PackedVector2Array()
	for k in 9:
		var f := k / 8.0
		pts.append(from + Vector2(f * length, sin(f * 5.0 + seed_i * 1.3) * 1.1 - f * 0.8))
	ci.draw_polyline(pts, col, width, true)

## Rectangle outline drawn as four lines that wobble and overshoot the corners a little.
static func hand_rect(ci: CanvasItem, r: Rect2, col: Color, seed_i: int, width := 2.0) -> void:
	var o := 3.0
	var c := [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for i in 4:
		var a: Vector2 = c[i]
		var b: Vector2 = c[(i + 1) % 4]
		var d := (b - a).normalized()
		var j := sin(seed_i * 3.7 + i * 2.1) * 1.2
		ci.draw_line(a - d * o + d.orthogonal() * j, b + d * o * 0.6 - d.orthogonal() * j, col, width, true)

## Highlighter swipe behind text: ragged ends. `t` 0..1 animates the swipe in.
static func marker(ci: CanvasItem, r: Rect2, col: Color, seed_i: int, t := 1.0) -> void:
	if t <= 0.01:
		return
	var w := r.size.x * t
	var pts := PackedVector2Array()
	var steps := 8
	for k in steps + 1:
		var f := float(k) / steps
		pts.append(r.position + Vector2(f * w, sin(f * 7.0 + seed_i) * 1.5))
	pts.append(r.position + Vector2(w + 3.0, r.size.y * 0.5))
	for k in range(steps, -1, -1):
		var f := float(k) / steps
		pts.append(r.position + Vector2(f * w, r.size.y + sin(f * 6.0 + seed_i * 2.0) * 1.5))
	pts.append(r.position + Vector2(-3.0, r.size.y * 0.5))
	ci.draw_colored_polygon(pts, col)

## Pencil hatching that fills a rect left-to-right up to `fill` (0..1).
static func hatch(ci: CanvasItem, r: Rect2, fill: float, col: Color) -> void:
	var x := r.position.x + 2.0
	var end := r.position.x + r.size.x * clampf(fill, 0.0, 1.0)
	var i := 0
	while x < end - 1.0:
		var lean := 5.0 + sin(i * 1.7) * 1.0
		ci.draw_line(Vector2(minf(x + lean, end), r.position.y + 3.0), Vector2(x, r.end.y - 3.0), col, 1.5, true)
		x += 4.0
		i += 1

## Largest font size (max..min) at which `text` fits in w x h.
static var _fit_cache := {}
static func fit_size(font: Font, text: String, w: float, h: float, max_fs: int, min_fs: int) -> int:
	var key := "%d|%d|%d|%d|%d" % [text.hash(), int(w), int(h), max_fs, min_fs]
	if _fit_cache.has(key):
		return _fit_cache[key]
	var fs := max_fs
	while fs > min_fs and font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, w, fs).y > h:
		fs -= 1
	if _fit_cache.size() > 256:
		_fit_cache.clear()
	_fit_cache[key] = fs
	return fs

## Wrapped text that never spills: shrinks to fit, then clips whole lines as a last resort.
## Returns the height actually used.
static func text_box(ci: CanvasItem, font: Font, text: String, r: Rect2, col: Color, max_fs: int, min_fs: int) -> float:
	var fs := fit_size(font, text, r.size.x, r.size.y, max_fs, min_fs)
	var lh := font.get_height(fs)
	var lines := maxi(1, int(r.size.y / lh))
	ci.draw_multiline_string(font, r.position + Vector2(0, font.get_ascent(fs)), text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x, fs, lines, col)
	return minf(font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x, fs).y, lines * lh)
