extends Control
class_name Encyclopedia
## A small field guide drawn entirely in code: a leather cover that swings open,
## paper pages, and page turns. Add entries to ENTRIES; each entry is one page.
##
##   {"title": "Reactor", "text": "Plain words about it...", "diagram": [
##       {"shape": "rect",   "pos": [0.10, 0.25], "size": [0.30, 0.40]},
##       {"shape": "circle", "pos": [0.75, 0.45], "r": 0.12},
##       {"shape": "arrow",  "from": [0.42, 0.45], "to": [0.60, 0.45]},
##       {"shape": "line",   "from": [0.10, 0.85], "to": [0.90, 0.85]},
##       {"shape": "label",  "pos": [0.75, 0.75], "text": "Panel"}]}
##
## Diagram coordinates are 0..1 inside the diagram box at the top of the page.

signal closed

const ENTRIES: Array = []   # intentionally empty for now

const PAPER := Color(0.93, 0.88, 0.78)
const PAPER_EDGE := Color(0.78, 0.71, 0.58)
const INK := Color(0.22, 0.16, 0.12)
const INK_SOFT := Color(0.45, 0.38, 0.32)
const LEATHER := Color(0.34, 0.11, 0.08)
const GOLD := Color(0.86, 0.68, 0.36)
const FLIP_TIME := 0.55
const OPEN_TIME := 0.8

static var _rustle_wav: AudioStreamWAV

var _pages: Array = []            # page dicts; index 0 is the contents page
var _spread := 0                  # left page = _spread * 2
var _target := 0                  # spread being turned to
var _flip := 0.0                  # 0..1 progress of the current turn (0 = idle)
var _open := 0.0                  # cover: 0 closed .. 1 open
var _closing := false
var _appear := 0.0
var _font: Font
var _title_font: Font
var _rustle: AudioStreamPlayer
var _hits: Array = []             # [Rect2, action:String, arg:int]

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = GameFont.get_font()
	_title_font = load("res://resources/fonts/Cynatar.otf")
	if _title_font == null:
		_title_font = _font
	_pages.append({"kind": "contents"})
	for e in ENTRIES:
		_pages.append({"kind": "entry", "data": e})
	if _pages.size() % 2 == 1:
		_pages.append({"kind": "blank"})
	if _rustle_wav == null:
		_rustle_wav = _make_rustle()
	_rustle = AudioStreamPlayer.new()
	_rustle.bus = &"SFX"
	_rustle.stream = _rustle_wav
	_rustle.volume_db = -10.0
	add_child(_rustle)
	_rustle.play()

func close() -> void:
	if _closing:
		return
	_closing = true
	_rustle.pitch_scale = 0.85
	_rustle.play()

# ------------------------------------------------------------------ animation
func _process(delta: float) -> void:
	_appear = move_toward(_appear, 0.0 if (_closing and _open <= 0.0) else 1.0, delta * 4.0)
	if _closing:
		if _flip > 0.0:
			_flip = 0.0
			_spread = _target
		_open = move_toward(_open, 0.0, delta / OPEN_TIME)
		if _open <= 0.0 and _appear <= 0.0:
			closed.emit()
			queue_free()
	else:
		_open = move_toward(_open, 1.0, delta / OPEN_TIME)
		if _target != _spread:
			_flip += delta / FLIP_TIME
			if _flip >= 1.0:
				_flip = 0.0
				_spread = _target
	queue_redraw()

func _turn_to(spread: int) -> void:
	spread = clampi(spread, 0, _pages.size() / 2 - 1)
	if spread == _spread or _flip > 0.0 or _open < 1.0 or _closing:
		return
	_target = spread
	_flip = 0.001
	_rustle.pitch_scale = randf_range(0.9, 1.15)
	_rustle.play()

static func _ease(x: float) -> float:
	return x * x * (3.0 - 2.0 * x)

# ------------------------------------------------------------------ geometry
func _page_size() -> Vector2:
	var vs := size
	var w := minf(vs.x * 0.4, vs.y * 0.78 / 1.32)
	return Vector2(w, w * 1.32)

# ------------------------------------------------------------------ drawing
func _draw() -> void:
	var vs := size
	var ps := _page_size()
	var a := _ease(_appear)
	draw_rect(Rect2(Vector2.ZERO, vs), Color(0.0, 0.0, 0.01, 0.72 * a))
	var o := _ease(_open)
	# Closed, the book is just the cover, centered; opening slides it so the spine is centered.
	var spine := Vector2(vs.x * 0.5 - ps.x * 0.5 * (1.0 - o), (vs.y - ps.y) * 0.5 + (1.0 - a) * 30.0)
	_hits.clear()
	var mod := Color(1, 1, 1, a)
	draw_set_transform(Vector2.ZERO)
	# back cover under everything
	var back_w := ps.x + ps.x * o
	draw_rect(Rect2(spine + Vector2(-ps.x * o - 6.0, -6.0), Vector2(back_w + 12.0, ps.y + 12.0)), LEATHER.darkened(0.25) * mod)
	if _open < 1.0 or _closing:
		# cover swinging open/closed over the first spread
		_face_at(1, spine, ps, 1, mod)
		_sheet(spine, ps, o * PI, -1, 0, mod)
	elif _flip > 0.0:
		var f := _ease(_flip)
		var s := _spread
		var t := _target
		if t > s:
			_face_at(s * 2, spine, ps, 0, mod)
			_face_at(t * 2 + 1, spine, ps, 1, mod)
			_sheet(spine, ps, f * PI, s * 2 + 1, t * 2, mod)
		else:
			_face_at(t * 2, spine, ps, 0, mod)
			_face_at(s * 2 + 1, spine, ps, 1, mod)
			_sheet(spine, ps, (1.0 - f) * PI, t * 2 + 1, s * 2, mod)
	else:
		_face_at(_spread * 2, spine, ps, 0, mod, true)
		_face_at(_spread * 2 + 1, spine, ps, 1, mod, true)
		_draw_nav(spine, ps, mod)
	draw_set_transform(Vector2.ZERO)
	# close hint, bottom right (same corner as the version tag)
	var txt := "Close  " + ({"gamepad": "B", "touch": ""}.get(InputSupport.device_kind, "Esc") as String)
	var fs := 18
	var tw := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var cp := Vector2(vs.x - tw - 28.0, vs.y - 52.0)   # clear of the v2.0 tag
	draw_string(_font, cp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.93, 0.9, 0.86, 0.75 * a))
	_hits.append([Rect2(cp + Vector2(-14, -fs - 10), Vector2(tw + 28, fs + 24)), "close", 0])

## A page lying flat on side 0 (left) or 1 (right).
func _face_at(face: int, spine: Vector2, ps: Vector2, side: int, mod: Color, interactive := false) -> void:
	if face < 0 or face >= _pages.size():
		return
	var origin := spine + Vector2(-ps.x if side == 0 else 0.0, 0.0)
	draw_set_transform(origin)
	_draw_face(face, ps, side, mod, origin if interactive else Vector2.INF)

## The turning sheet: front face while angle < 90 deg (right side), back face after (left side).
func _sheet(spine: Vector2, ps: Vector2, angle: float, front: int, back: int, mod: Color) -> void:
	var c := cos(angle)
	# soft shadow the sheet casts on the page beneath it
	var sh := (1.0 - absf(c)) * 0.35
	if c >= 0.0:
		draw_set_transform(spine)
		draw_rect(Rect2(Vector2(ps.x * c, 0), Vector2(ps.x * (1.0 - c) * 0.5, ps.y)), Color(0, 0, 0, sh * mod.a))
		draw_set_transform(spine, 0.0, Vector2(maxf(c, 0.002), 1.0))
		_draw_face(front, ps, 1, mod, Vector2.INF)
		draw_rect(Rect2(Vector2.ZERO, ps), Color(0, 0, 0, (1.0 - c) * 0.16 * mod.a))
	else:
		var cc := -c
		draw_set_transform(spine)
		draw_rect(Rect2(Vector2(-ps.x * cc - ps.x * (1.0 - cc) * 0.5, 0), Vector2(ps.x * (1.0 - cc) * 0.5, ps.y)), Color(0, 0, 0, sh * mod.a))
		draw_set_transform(spine - Vector2(ps.x * cc, 0), 0.0, Vector2(maxf(cc, 0.002), 1.0))
		_draw_face(back, ps, 0, mod, Vector2.INF)
		draw_rect(Rect2(Vector2.ZERO, ps), Color(0, 0, 0, (1.0 - cc) * 0.14 * mod.a))

## Draws one face in local page space (0,0)-(ps). face -1 = the front cover.
func _draw_face(face: int, ps: Vector2, side: int, mod: Color, screen_origin: Vector2) -> void:
	if face == -1:
		_draw_cover(ps, mod)
		return
	draw_rect(Rect2(Vector2.ZERO, ps), PAPER * mod)
	# stacked page edges on the outer side and a gutter shadow by the spine
	var outer := 0.0 if side == 0 else ps.x
	for i in 3:
		var x := outer + (2.0 + i * 2.0) * (1.0 if side == 0 else -1.0)
		draw_line(Vector2(x, 4), Vector2(x, ps.y - 4), Color(PAPER_EDGE, 0.5 * mod.a), 1.0)
	var gx := ps.x if side == 0 else 0.0
	for i in 6:
		var w := 4.0 + i * 5.0
		draw_rect(Rect2(Vector2(gx - (w if side == 0 else 0.0), 0), Vector2(w, ps.y)), Color(0.35, 0.25, 0.15, 0.035 * mod.a))
	var page: Dictionary = _pages[face]
	var pad := ps.x * 0.11
	match String(page.kind):
		"contents":
			_draw_contents(ps, pad, mod, screen_origin)
		"entry":
			_draw_entry(page.data, ps, pad, mod)
		_:
			_ornament(Vector2(ps.x * 0.5, ps.y * 0.5), mod)
	if face > 0:
		var n := str(face)
		var nw := _font.get_string_size(n, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		draw_string(_font, Vector2(ps.x * 0.5 - nw * 0.5, ps.y - pad * 0.45), n, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, INK_SOFT * mod)

func _draw_cover(ps: Vector2, mod: Color) -> void:
	draw_rect(Rect2(Vector2.ZERO, ps), LEATHER * mod)
	draw_rect(Rect2(Vector2.ZERO, Vector2(ps.x * 0.06, ps.y)), LEATHER.darkened(0.35) * mod)   # spine fold
	for inset in [ps.x * 0.09, ps.x * 0.11]:
		draw_rect(Rect2(Vector2(inset + ps.x * 0.03, inset), ps - Vector2(inset * 2.0 + ps.x * 0.03, inset * 2.0)), Color(GOLD, 0.7 * mod.a), false, 1.5)
	var c := Vector2(ps.x * 0.53, ps.y * 0.42)
	var r := ps.x * 0.16
	draw_circle(c, r, Color(0.62, 0.24, 0.12, mod.a))
	draw_circle(c + Vector2(-r * 0.3, -r * 0.25), r * 0.35, Color(0.72, 0.32, 0.16, mod.a))
	draw_arc(c, r + 6.0, 0.0, TAU, 48, Color(GOLD, mod.a), 2.0, true)
	draw_arc(c, r * 1.55, -0.6, 0.9, 24, Color(GOLD, 0.6 * mod.a), 1.5, true)   # orbit line
	var title := "ENCYCLOPEDIA"
	var tfs := int(ps.x * 0.085)
	var tw := _title_font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs).x
	draw_string(_title_font, Vector2(ps.x * 0.53 - tw * 0.5, ps.y * 0.72), title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs, GOLD * mod)
	var sub := "Crashfall field guide"
	var sfs := int(ps.x * 0.045)
	var sw := _font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs).x
	draw_string(_font, Vector2(ps.x * 0.53 - sw * 0.5, ps.y * 0.72 + tfs * 0.9), sub, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs, Color(GOLD, 0.75 * mod.a))

func _draw_contents(ps: Vector2, pad: float, mod: Color, screen_origin: Vector2) -> void:
	var hfs := int(ps.x * 0.07)
	draw_string(_font, Vector2(pad, pad + hfs), "Contents", HORIZONTAL_ALIGNMENT_LEFT, -1, hfs, INK * mod)
	_stroke(Vector2(pad, pad + hfs * 1.35), ps.x * 0.38, Color(INK, 0.6 * mod.a), 2)
	var bfs := int(ps.x * 0.045)
	var y := pad + hfs * 2.6
	if ENTRIES.is_empty():
		draw_multiline_string(_font, Vector2(pad, y), "Nothing written here yet.\n\nPages get added as the crew learns more about this place.", HORIZONTAL_ALIGNMENT_LEFT, ps.x - pad * 2.0, bfs, -1, INK_SOFT * mod)
		_ornament(Vector2(ps.x * 0.5, ps.y * 0.72), mod)
		return
	for i in ENTRIES.size():
		var title := str(ENTRIES[i].get("title", "Untitled"))
		var num := str(i + 1)
		var nw := _font.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, bfs).x
		draw_string(_font, Vector2(pad, y), title, HORIZONTAL_ALIGNMENT_LEFT, -1, bfs, INK * mod)
		draw_string(_font, Vector2(ps.x - pad - nw, y), num, HORIZONTAL_ALIGNMENT_LEFT, -1, bfs, INK_SOFT * mod)
		var tw := _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, bfs).x
		var dx := pad + tw + 8.0
		while dx < ps.x - pad - nw - 8.0:
			draw_circle(Vector2(dx, y - 3.0), 1.0, Color(INK_SOFT, 0.6 * mod.a))
			dx += 7.0
		if screen_origin != Vector2.INF:
			_hits.append([Rect2(screen_origin + Vector2(pad - 6.0, y - bfs - 4.0), Vector2(ps.x - pad * 2.0 + 12.0, bfs + 12.0)), "page", i + 1])
		y += bfs * 1.9
		if y > ps.y - pad * 1.5:
			break

func _draw_entry(e: Dictionary, ps: Vector2, pad: float, mod: Color) -> void:
	var hfs := int(ps.x * 0.065)
	var title := str(e.get("title", ""))
	draw_string(_font, Vector2(pad, pad + hfs), title, HORIZONTAL_ALIGNMENT_LEFT, ps.x - pad * 2.0, hfs, INK * mod)
	_stroke(Vector2(pad, pad + hfs * 1.35), minf(_font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, hfs).x, ps.x - pad * 2.0), Color(INK, 0.6 * mod.a), title.length())
	var y := pad + hfs * 2.1
	var diagram: Variant = e.get("diagram", [])
	if diagram is Array and not diagram.is_empty():
		var box := Rect2(Vector2(pad, y), Vector2(ps.x - pad * 2.0, ps.y * 0.36))
		draw_rect(box, Color(INK_SOFT, 0.5 * mod.a), false, 1.0)
		_draw_diagram(diagram, box, mod)
		y = box.end.y + pad * 0.5
	var bfs := int(ps.x * 0.042)
	draw_multiline_string(_font, Vector2(pad, y + bfs), InputSupport.expand(str(e.get("text", ""))), HORIZONTAL_ALIGNMENT_LEFT, ps.x - pad * 2.0, bfs, -1, INK * mod)

func _draw_diagram(shapes: Array, box: Rect2, mod: Color) -> void:
	var col := Color(INK, 0.85 * mod.a)
	var p := func(v: Variant) -> Vector2:
		return box.position + RunSnapshot.vec(v) * box.size
	for sh in shapes:
		if not (sh is Dictionary):
			continue
		match str(sh.get("shape", "")):
			"rect":
				draw_rect(Rect2(p.call(sh.get("pos")), RunSnapshot.vec(sh.get("size")) * box.size), col, false, 2.0)
			"circle":
				draw_arc(p.call(sh.get("pos")), float(sh.get("r", 0.1)) * box.size.x, 0.0, TAU, 40, col, 2.0, true)
			"line":
				draw_line(p.call(sh.get("from")), p.call(sh.get("to")), col, 2.0, true)
			"arrow":
				var a: Vector2 = p.call(sh.get("from"))
				var b: Vector2 = p.call(sh.get("to"))
				draw_line(a, b, col, 2.0, true)
				var d := (b - a).normalized() * 10.0
				draw_line(b, b - d.rotated(0.45), col, 2.0, true)
				draw_line(b, b - d.rotated(-0.45), col, 2.0, true)
			"label":
				var t := str(sh.get("text", ""))
				var lfs := int(box.size.x * 0.06)
				var w := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, lfs).x
				draw_string(_font, p.call(sh.get("pos")) - Vector2(w * 0.5, 0.0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, lfs, col)

func _draw_nav(spine: Vector2, ps: Vector2, mod: Color) -> void:
	draw_set_transform(Vector2.ZERO)
	var count := _pages.size() / 2
	var cy := spine.y + ps.y * 0.5
	for dir: int in [-1, 1]:
		var enabled := (dir < 0 and _spread > 0) or (dir > 0 and _spread < count - 1)
		var cx := spine.x + dir * (ps.x + 36.0)
		var col := Color(0.93, 0.9, 0.86, (0.8 if enabled else 0.15) * mod.a)
		draw_line(Vector2(cx - dir * 6.0, cy - 14.0), Vector2(cx + dir * 6.0, cy), col, 3.0, true)
		draw_line(Vector2(cx + dir * 6.0, cy), Vector2(cx - dir * 6.0, cy + 14.0), col, 3.0, true)
		if enabled:
			_hits.append([Rect2(cx - 26.0, cy - 30.0, 52.0, 60.0), "turn", dir])

## Slightly uneven pen stroke (seeded so it doesn't jitter between frames).
func _stroke(from: Vector2, length: float, col: Color, seed_i: int) -> void:
	var pts := PackedVector2Array()
	for k in 9:
		var f := k / 8.0
		pts.append(from + Vector2(f * length, sin(f * 5.0 + seed_i * 1.3) * 1.1 - f))
	draw_polyline(pts, col, 2.0, true)

func _ornament(c: Vector2, mod: Color) -> void:
	var col := Color(INK_SOFT, 0.5 * mod.a)
	draw_line(c + Vector2(-34, 0), c + Vector2(-8, 0), col, 1.5, true)
	draw_line(c + Vector2(8, 0), c + Vector2(34, 0), col, 1.5, true)
	draw_arc(c, 4.0, 0.0, TAU, 16, col, 1.5, true)

# ------------------------------------------------------------------ input
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	get_viewport().set_input_as_handled()   # the book is modal
	if _closing:
		return
	event = InputSupport.menu_event(event)
	var pos := Vector2.INF
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_turn_to(_spread + 1)
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_turn_to(_spread - 1)
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			pos = event.position
	elif event is InputEventScreenTouch and event.pressed:
		pos = event.position
	if pos != Vector2.INF:
		for h in _hits:
			if (h[0] as Rect2).has_point(pos):
				match String(h[1]):
					"close":
						close()
					"turn":
						_turn_to(_spread + int(h[2]))
					"page":
						_turn_to(int(h[2]) / 2)
				return
		# tap on the left or right page also turns
		_turn_to(_spread + (1 if pos.x > size.x * 0.5 else -1))
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_RIGHT, KEY_D, KEY_PAGEDOWN:
				_turn_to(_spread + 1)
			KEY_LEFT, KEY_A, KEY_PAGEUP:
				_turn_to(_spread - 1)
			KEY_ESCAPE, KEY_BACKSPACE:
				close()

# ------------------------------------------------------------------ sound
static func _make_rustle() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.32)
	var s := PackedFloat32Array()
	s.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / rate
		var env := sin(clampf(t / 0.32, 0.0, 1.0) * PI) * (0.7 + 0.3 * sin(t * 90.0))
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.35)   # soft, papery noise
		s[i] = lp * env * 0.55
	return SynthSfx._wav(s, rate)
