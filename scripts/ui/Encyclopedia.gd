extends Control
class_name Encyclopedia
## Crashfall field guide, drawn in code. One real sheet turns at a time: it is rendered
## to a texture and drawn as perspective strips hinged at the spine, so it lifts toward
## you, bends, and lands on the other side. The cover opens the same way (stiff board).
##
## Entries auto-flow across pages. Diagram coordinates are 0..1 inside the diagram box:
##   rect {pos,size,fill?}  circle {pos,r}  line/arrow {from,to}  label {pos,text}

signal closed

## Content comes from the field journal (Journal autoload, data in scripts/journal/JournalEntries.gd).
## Pages written since the last read are "written in" line by line in pencil while you look at them.

const PAPER := Color(0.93, 0.88, 0.78)
const PAPER_EDGE := Color(0.72, 0.64, 0.5)
const INK := Color(0.12, 0.1, 0.14)   ## near-black ink: high contrast on paper
const INK_SOFT := Color(0.36, 0.32, 0.3)
const LEATHER := Color(0.27, 0.25, 0.2)   ## olive canvas cover
const GOLD := Color(0.86, 0.68, 0.36)
const FLIP_TIME := 0.7
const OPEN_TIME := 1.0
const OPEN_DELAY := 0.35
const STRIPS := 18
const CURL := 0.55          ## how far the free edge lags the spine (paper). Cover uses 0.
const CAM_DIST := 4.0       ## camera distance in page widths; lower = stronger perspective
const OVERSAMPLE := 1.5
const WRITE_CPS := 150.0    ## pencil speed for freshly written notes (characters per second)
const PENCIL := Color(0.14, 0.2, 0.42)   ## fresh writing: blue biro

static var _rustle_wav: AudioStreamWAV

var _pages: Array = []      # faces: 0 = inside of the cover, then contents, then entries
var _page_size := Vector2.ZERO
var _spread := 0
var _target := 0
var _flip := 0.0            # 0 idle, else 0..1
var _warm := 0              # frames to wait for offscreen pages to render
var _open_t := -OPEN_DELAY / OPEN_TIME
var _closing := false
var _appear := 0.0
var _font: Font
var _title_font: Font
var _rustle: AudioStreamPlayer
var _hits: Array = []
var _views: Array[SubViewport] = []
var _reveal: Dictionary = {}   ## page id -> characters written so far (fresh pages only)
var _auto_turn := -1           ## spread to open on: the first page with new writing
var _scribble_t := 0.0

class PageCanvas extends Control:
	var book: Encyclopedia
	var face := -99
	var side := 0
	func _draw() -> void:
		if book != null and face != -99:
			book._draw_face(self, face, size, side, Color.WHITE, Vector2.INF)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = GameFont.get_font()
	_title_font = load("res://resources/fonts/Cynatar.otf")
	if _title_font == null:
		_title_font = _font
	for i in 2:
		var vp := SubViewport.new()
		vp.transparent_bg = true
		vp.disable_3d = true
		vp.gui_disable_input = true
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		var pc := PageCanvas.new()
		pc.book = self
		vp.add_child(pc)
		add_child(vp)
		_views.append(vp)
	if _rustle_wav == null:
		_rustle_wav = _make_rustle()
	_rustle = AudioStreamPlayer.new()
	_rustle.bus = &"SFX"
	_rustle.stream = _rustle_wav
	_rustle.volume_db = -10.0
	add_child(_rustle)

func close() -> void:
	if _closing:
		return
	_closing = true
	_finish_writing()
	if _spread == 0 and _flip == 0.0 and _open_t > 0.0:
		_rustle.pitch_scale = 0.8
		_rustle.play()

# ------------------------------------------------------------------ pagination
func _metrics(ps: Vector2) -> Dictionary:
	var bfs := int(ps.x * 0.04)
	return {"pad": ps.x * 0.11, "hfs": int(ps.x * 0.062), "bfs": bfs, "lh": _font.get_height(bfs) * 1.25,
		"diag_h": ps.y * 0.3, "bottom": ps.y - ps.x * 0.11 * 0.95}

## Returns [lines, offsets]: each wrapped line and the character index it starts at in `text`.
func _wrap(text: String, max_w: float, fs: int) -> Array:
	var out: Array = []
	var offs: Array = []
	var pos := 0
	for para in text.split("\n"):
		if para.strip_edges() == "":
			out.append("")
			offs.append(pos)
			pos += para.length() + 1
			continue
		var cur := ""
		var cur_start := pos
		var p := pos
		for w in para.split(" ", false):
			var test := cur + (" " if cur != "" else "") + w
			if cur != "" and _font.get_string_size(test, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > max_w:
				out.append(cur)
				offs.append(cur_start)
				cur = w
				cur_start = p
			else:
				if cur == "":
					cur_start = p
				cur = test
			p += w.length() + 1
		out.append(cur)
		offs.append(cur_start)
		pos += para.length() + 1
	return [out, offs]

static func _is_heading(line: String) -> bool:
	return line != "" and line == line.to_upper() and line.length() > 3 and not line.contains(":") and line.to_lower() != line

## Field books (Crafting Manual / Garden Log / Item Catalogue) pass their own pages and cover title.
var custom_pages: Array = []
var custom_title := ""

func _entries() -> Array:
	return custom_pages if not custom_pages.is_empty() else Journal.pages()

func _build_pages(ps: Vector2) -> void:
	_page_size = ps
	var m := _metrics(ps)
	var width: float = ps.x - m.pad * 2.0
	var body: Array = []
	var first_body := []
	var entries := _entries()
	for e in entries:
		first_body.append(body.size())
		var raw := str(e.get("text", ""))
		var full := InputSupport.expand(raw)
		var fresh := bool(e.get("fresh", false))
		var bound := InputSupport.expand(raw.substr(0, int(e.get("fresh_from", 0)))).length() if fresh else full.length()
		var id := str(e.get("id", ""))
		if fresh and not _reveal.has(id):
			_reveal[id] = float(bound)
		var wr := _wrap(full, width, m.bfs)
		var lines: Array = wr[0]
		var offs: Array = wr[1]
		var diagram: Array = e.get("diagram", [])
		var first := true
		while first or not lines.is_empty():
			var top: float = m.pad + (m.hfs * 2.1 if first else m.bfs * 2.2)
			if first and not diagram.is_empty():
				top += m.diag_h + m.pad * 0.45
			var cap := maxi(1, int((m.bottom - top) / m.lh))
			var rem := lines.size() - cap
			if rem > 0 and rem < 3:
				cap = maxi(1, cap - (3 - rem))   # never strand 1-2 lines on their own page
			while not lines.is_empty() and lines[0] == "":
				lines.pop_front()   # no blank line at the top of a page
				offs.pop_front()
			var chunk := lines.slice(0, cap)
			var coffs := offs.slice(0, cap)
			lines = lines.slice(cap)
			offs = offs.slice(cap)
			# a heading (or trailing blank) never sits alone at the foot of a page
			while chunk.size() > 1 and not lines.is_empty() and (chunk[-1] == "" or _is_heading(str(chunk[-1]))):
				lines.push_front(chunk.pop_back())
				offs.push_front(coffs.pop_back())
			body.append({"kind": "entry", "title": str(e.get("title", "")), "cont": not first,
				"diagram": diagram if first else [], "lines": chunk, "offs": coffs, "top": top,
				"id": id, "fresh": fresh, "bound": bound, "total": full.length(), "sol": int(e.get("sol", 1)),
				"next_start": full.length()})
			first = false
	for i in body.size() - 1:
		if body[i + 1].id == body[i].id and not (body[i + 1].offs as Array).is_empty():
			body[i].next_start = int(body[i + 1].offs[0])
	var per_contents := maxi(1, int((ps.y - m.pad * 2.0 - m.hfs * 2.6) / (m.bfs * 1.75)))
	var n_contents := maxi(1, ceili(float(entries.size()) / per_contents))
	_pages = [{"kind": "endpaper"}]
	for c in n_contents:
		var items: Array = []
		for i in range(c * per_contents, mini((c + 1) * per_contents, entries.size())):
			items.append([str(entries[i].title), 1 + n_contents + int(first_body[i]), bool(entries[i].get("fresh", false)), bool(entries[i].get("lesson", false))])
		_pages.append({"kind": "contents", "items": items, "first": c == 0})
	_pages.append_array(body)
	if _pages.size() % 2 == 1:
		_pages.append({"kind": "blank"})
	_spread = clampi(_spread, 0, _pages.size() / 2 - 1)
	_target = _spread
	_flip = 0.0
	_warm = 0
	if _auto_turn < 0 and _open_t < 1.0:
		for f in _pages.size():
			if _pages[f].kind == "entry" and _pages[f].fresh:
				_auto_turn = f / 2
				break
	for vp in _views:
		(vp.get_child(0) as PageCanvas).face = -99   # force re-render

## Moves the pencil forward on fresh pages that are on the open spread.
func _advance_writing(delta: float, instant := false) -> void:
	var wrote := false
	for side in 2:
		var face := _spread * 2 + side
		if face >= _pages.size():
			continue
		var pg: Dictionary = _pages[face]
		if pg.kind != "entry" or not pg.fresh or (pg.offs as Array).is_empty():
			continue
		var id: String = pg.id
		var r: float = _reveal.get(id, INF)
		if r >= pg.total:
			continue
		var start := int(pg.offs[0])
		var lim := int(pg.offs[-1]) + str(pg.lines[-1]).length()
		if r < start - 1:
			r = float(start)   # turned past the earlier part: it counts as written, start on this page
			wrote = true
		if r >= pg.next_start:
			continue
		if r < lim:
			r = minf(float(lim), r + (1e9 if instant else WRITE_CPS * delta))
			wrote = true
		if r >= lim:
			r = maxf(r, float(pg.next_start))
		_reveal[id] = r
		if r >= pg.total:
			if custom_pages.is_empty():
				Journal.mark_read(id)
	if wrote and not instant:
		_scribble_t -= delta
		if _scribble_t <= 0.0:
			_scribble_t = 0.3
			GameAudio.sfx("scribble", -15.0, 0.15, 0.0)

# ------------------------------------------------------------------ animation
func _process(delta: float) -> void:
	var ps := _calc_page_size()
	if ps.x < 60.0:
		return
	if ps.distance_to(_page_size) > 1.0 and _flip == 0.0:
		_build_pages(ps)
	if _closing:
		var cover_closes := _spread == 0 and _flip == 0.0 and _open_t > 0.0
		if cover_closes:
			_open_t = maxf(0.0, _open_t - delta / OPEN_TIME)
		if not cover_closes or _open_t <= 0.0:
			_appear = maxf(0.0, _appear - delta * 2.6)
			if _appear <= 0.0:
				closed.emit()
				queue_free()
				return
	else:
		_appear = minf(1.0, _appear + delta * 2.6)
		if _open_t < 1.0:
			_view_tex(0, -1, 1, ps)
			_view_tex(1, 0, 0, ps)
			var was := _open_t
			_open_t = minf(1.0, _open_t + delta / OPEN_TIME)
			if was <= 0.0 and _open_t > 0.0:
				_rustle.pitch_scale = 0.75   # heavier board
				_rustle.play()
			if _open_t >= 1.0 and _auto_turn > 0:
				var to := _auto_turn
				_auto_turn = 0
				_turn_to.call_deferred(to)
		elif _target != _spread:
			if _warm > 0:
				_warm -= 1
			else:
				_flip += delta / FLIP_TIME
				if _flip >= 1.0:
					_flip = 0.0
					_spread = _target
		else:
			_advance_writing(delta)
	queue_redraw()

func _turn_to(spread: int) -> void:
	spread = clampi(spread, 0, _pages.size() / 2 - 1)
	if spread == _spread or _flip > 0.0 or _target != _spread or _open_t < 1.0 or _closing:
		return
	_target = spread
	var fwd := spread > _spread
	var s: int = _spread if fwd else spread
	var t: int = spread if fwd else _spread
	_view_tex(0, s * 2 + 1, 1, _page_size)
	_view_tex(1, t * 2, 0, _page_size)
	_warm = 2
	_rustle.pitch_scale = randf_range(0.95, 1.15)
	_rustle.play()

static func _smooth(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)

static func _ease_io(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return 4.0 * x * x * x if x < 0.5 else 1.0 - pow(-2.0 * x + 2.0, 3.0) * 0.5

func _calc_page_size() -> Vector2:
	var w := minf(size.x * 0.4, size.y * 0.78 / 1.32)
	return Vector2(w, w * 1.32).floor()

# ------------------------------------------------------------------ drawing
func _draw() -> void:
	var ps := _page_size
	if ps.x < 60.0 or _pages.is_empty():
		return
	var vs := size
	var a := _smooth(_appear)
	var mod := Color.WHITE   # the book is never translucent; it slides in/out as one object
	var slide := pow(1.0 - clampf(_appear, 0.0, 1.0), 3.0) * (vs.y * 0.5 + ps.y)
	_hits.clear()
	draw_rect(Rect2(Vector2.ZERO, vs), Color(0.0, 0.0, 0.01, 0.72 * a))
	var o := _ease_io(_open_t)
	# Closed, the cover sits centered; it slides left as it opens so the spine ends up centered.
	var spine := Vector2(roundf(vs.x * 0.5 - ps.x * 0.5 * (1.0 - o)), roundf((vs.y - ps.y) * 0.5 + slide))
	var open_full := _open_t >= 1.0
	# shadow on the table + boards + page block thickness
	var left_w := ps.x if open_full or _flip > 0.0 else 0.0
	draw_rect(Rect2(spine + Vector2(-left_w + 10.0, 14.0), Vector2(ps.x + left_w + 4.0, ps.y + 4.0)), Color(0, 0, 0, 0.35))
	draw_rect(Rect2(spine + Vector2(-left_w - 6.0, -6.0), Vector2(ps.x + left_w + 12.0, ps.y + 12.0)), LEATHER.darkened(0.3) * mod)
	for i in 3:
		var d := 3.0 - i
		draw_rect(Rect2(spine + Vector2(-left_w - d, d), Vector2(ps.x + left_w + d * 2.0, ps.y)), Color(PAPER_EDGE.darkened(0.1 * i), 1.0))
	if not open_full:
		var ang := o * PI
		_face_at(1, spine, ps, 1, mod)
		if ang <= 0.0005:
			_face_at(-1, spine, ps, 1, mod)
		else:
			_sheet(spine, ps, ang, -1, 0, mod, 1.0, 0.0)
	elif _flip > 0.0 or _target != _spread:
		var f := _ease_io(_flip)
		var fwd := _target > _spread
		var s: int = _spread if fwd else _target
		var t: int = _target if fwd else _spread
		_face_at(s * 2, spine, ps, 0, mod)
		_face_at(t * 2 + 1, spine, ps, 1, mod)
		_sheet(spine, ps, (f if fwd else 1.0 - f) * PI, s * 2 + 1, t * 2, mod, 1.0 if fwd else -1.0, CURL)
	else:
		_face_at(_spread * 2, spine, ps, 0, mod, true)
		_face_at(_spread * 2 + 1, spine, ps, 1, mod, true)
		_draw_nav(spine, ps, mod)
	var txt := "Close  " + ({"gamepad": "B", "touch": ""}.get(InputSupport.device_kind, "Esc") as String)
	var fs := 18
	var tw := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var cp := Vector2(vs.x - tw - 28.0, vs.y - 52.0)
	draw_string(_font, cp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.93, 0.9, 0.86, 0.75 * a))
	_hits.append([Rect2(cp + Vector2(-14, -fs - 10), Vector2(tw + 28, fs + 24)), "close", 0])

## A page lying flat on side 0 (left) or 1 (right).
func _face_at(face: int, spine: Vector2, ps: Vector2, side: int, mod: Color, interactive := false) -> void:
	if face < -1 or face >= _pages.size():
		return
	var origin := spine + Vector2(-ps.x if side == 0 else 0.0, 0.0)
	draw_set_transform(origin)
	_draw_face(self, face, ps, side, mod, origin if interactive else Vector2.INF)
	draw_set_transform(Vector2.ZERO)

## Renders a face into an offscreen texture so the turning sheet can be drawn in perspective.
func _view_tex(i: int, face: int, side: int, ps: Vector2) -> Texture2D:
	var vp: SubViewport = _views[i]
	var pc: PageCanvas = vp.get_child(0)
	var px := Vector2i((ps * OVERSAMPLE).ceil())
	if vp.size != px or pc.face != face or pc.side != side:
		vp.size = px
		vp.canvas_transform = Transform2D.IDENTITY.scaled(Vector2.ONE * OVERSAMPLE)
		pc.size = ps
		pc.face = face
		pc.side = side
		pc.queue_redraw()
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	return vp.get_texture()

## One physical sheet hinged at the spine. angle 0 = flat on the right, PI = flat on the left.
## Each strip has real depth, so the lifted edge grows toward the camera; with curl the free
## edge lags the spine and the paper bends. There is no point where the view "switches".
func _sheet(spine: Vector2, ps: Vector2, angle: float, front: int, back: int, mod: Color, dir: float, curl: float) -> void:
	var tf := _view_tex(0, front, 1, ps)
	var tb := _view_tex(1, back, 0, ps)
	var lift := sin(angle)
	var cy := spine.y + ps.y * 0.5
	var cam := ps.x * CAM_DIST
	var xs := PackedFloat32Array([0.0])
	var zs := PackedFloat32Array([0.0])
	var ang := PackedFloat32Array([angle])
	var x := 0.0
	var z := 0.0
	var du := 1.0 / STRIPS
	for i in STRIPS:
		var a := angle - dir * curl * lift * (i + 0.5) * du
		x += cos(a) * du * ps.x
		z += sin(a) * du * ps.x
		xs.append(x)
		zs.append(z)
		ang.append(a)
	# soft shadow the lifted sheet throws on the page below
	var tip := xs[STRIPS]
	var reach := clampf(absf(tip) + zs[STRIPS] * 0.35, 0.0, ps.x)
	var sgn := 1.0 if tip >= 0.0 else -1.0
	var sa := 0.3 * lift * mod.a
	draw_polygon(PackedVector2Array([spine, spine + Vector2(sgn * reach, 0), spine + Vector2(sgn * reach, ps.y), spine + Vector2(0, ps.y)]),
		PackedColorArray([Color(0, 0, 0, sa), Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, sa)]))
	for i in STRIPS:
		var s0 := cam / (cam - zs[i])
		var s1 := cam / (cam - zs[i + 1])
		var x0 := spine.x + xs[i] * s0
		var x1 := spine.x + xs[i + 1] * s1
		var h0 := ps.y * 0.5 * s0
		var h1 := ps.y * 0.5 * s1
		var pts := PackedVector2Array([Vector2(x0, cy - h0), Vector2(x1, cy - h1), Vector2(x1, cy + h1), Vector2(x0, cy + h0)])
		var u0 := i * du
		var u1 := u0 + du
		var am := (ang[i] + ang[i + 1]) * 0.5
		var lit := 0.8 + 0.2 * absf(cos(am))   # flat = full brightness, edge-on = dimmer
		var col := Color(lit, lit * 0.99, lit * 0.97, mod.a)
		var cols := PackedColorArray([col, col, col, col])
		if x1 >= x0:
			draw_primitive(pts, cols, PackedVector2Array([Vector2(u0, 0), Vector2(u1, 0), Vector2(u1, 1), Vector2(u0, 1)]), tf)
		else:   # back face: its spine edge is the texture's right edge
			draw_primitive(pts, cols, PackedVector2Array([Vector2(1.0 - u0, 0), Vector2(1.0 - u1, 0), Vector2(1.0 - u1, 1), Vector2(1.0 - u0, 1)]), tb)

## Draws one face in local page space onto `ci`. face -1 = the front cover.
func _draw_face(ci: CanvasItem, face: int, ps: Vector2, side: int, mod: Color, screen_origin: Vector2) -> void:
	if face == -1:
		_draw_cover(ci, ps, mod)
		return
	if face < 0 or face >= _pages.size():
		return
	var page: Dictionary = _pages[face]
	if page.kind == "endpaper":
		ci.draw_rect(Rect2(Vector2.ZERO, ps), LEATHER * mod)
		ci.draw_rect(Rect2(Vector2(7, 7), ps - Vector2(14, 14)), PAPER.darkened(0.04) * mod)
		_ornament(ci, ps * 0.5, mod)
		return
	ci.draw_rect(Rect2(Vector2.ZERO, ps), PAPER * mod)
	var gx := ps.x if side == 0 else 0.0
	for i in 6:
		var w := 4.0 + i * 5.0
		ci.draw_rect(Rect2(Vector2(gx - (w if side == 0 else 0.0), 0), Vector2(w, ps.y)), Color(0.35, 0.25, 0.15, 0.035 * mod.a))
	var m := _metrics(ps)
	match String(page.kind):
		"contents":
			_draw_contents(ci, page, ps, m, mod, screen_origin)
		"entry":
			_draw_entry(ci, page, ps, m, mod)
		_:
			_ornament(ci, ps * 0.5, mod)
	var n := str(face)
	var nw := _font.get_string_size(n, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	ci.draw_string(_font, Vector2(ps.x * 0.5 - nw * 0.5, ps.y - m.pad * 0.4), n, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, INK_SOFT * mod)

## A worn canvas field notebook: weave, rubbed corners, a taped paper label, an elastic strap.
func _draw_cover(ci: CanvasItem, ps: Vector2, mod: Color) -> void:
	var a := mod.a
	ci.draw_rect(Rect2(Vector2.ZERO, ps), LEATHER * mod)
	var x := -ps.y
	while x < ps.x:   # canvas weave
		ci.draw_line(Vector2(maxf(x, 0.0), maxf(-x, 0.0)), Vector2(minf(x + ps.y, ps.x), minf(ps.y, ps.x - x)), Color(1, 1, 1, 0.022 * a), 1.0)
		x += 5.0
	var hx := ps.x * 0.055   # hinge crease
	ci.draw_rect(Rect2(Vector2(hx, 0), Vector2(2, ps.y)), Color(0, 0, 0, 0.28 * a))
	ci.draw_rect(Rect2(Vector2(hx + 2.0, 0), Vector2(1, ps.y)), Color(1, 1, 1, 0.06 * a))
	ci.draw_rect(Rect2(Vector2(1, 1), ps - Vector2(2, 2)), Color(1, 1, 1, 0.07 * a), false, 2.0)
	var k := ps.x * 0.07   # rubbed corners
	var wear := Color(0.42, 0.39, 0.32, 0.55 * a)
	ci.draw_colored_polygon(PackedVector2Array([Vector2(ps.x, 0), Vector2(ps.x - k, 0), Vector2(ps.x, k)]), wear)
	ci.draw_colored_polygon(PackedVector2Array([Vector2(ps.x, ps.y), Vector2(ps.x - k, ps.y), Vector2(ps.x, ps.y - k)]), wear)
	# coffee ring
	ci.draw_arc(Vector2(ps.x * 0.64, ps.y * 0.72), ps.x * 0.11, 0.4, 5.3, 40, Color(0.16, 0.1, 0.05, 0.28 * a), 3.0, true)
	ci.draw_arc(Vector2(ps.x * 0.64, ps.y * 0.72), ps.x * 0.105, 5.6, 6.1, 8, Color(0.16, 0.1, 0.05, 0.18 * a), 2.0, true)
	# paper label
	var lab := Rect2(ps.x * 0.17, ps.y * 0.22, ps.x * 0.64, ps.y * 0.3)
	ci.draw_rect(Rect2(lab.position + Vector2(3, 4), lab.size), Color(0, 0, 0, 0.3 * a))
	ci.draw_rect(lab, Color(0.9, 0.86, 0.76, a))
	ci.draw_line(lab.position + Vector2(0, lab.size.y * 0.3), lab.position + Vector2(lab.size.x, lab.size.y * 0.3), Color(0.8, 0.35, 0.3, 0.45 * a), 1.0)
	for i in 3:
		var ly := lab.position.y + lab.size.y * (0.52 + 0.17 * i)
		ci.draw_line(Vector2(lab.position.x + 6.0, ly), Vector2(lab.end.x - 6.0, ly), Color(0.45, 0.6, 0.78, 0.35 * a), 1.0)
	var pad := lab.size.x * 0.07
	var cover := custom_title if custom_title != "" else "FIELD NOTES"
	var tfs := Diagram.fit_size(_font, cover, lab.size.x - pad * 2.0, lab.size.y * 0.3, int(ps.x * 0.085), 12)
	ci.draw_string(_font, lab.position + Vector2(pad, lab.size.y * 0.24), cover, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs, INK * Color(1, 1, 1, a))
	var hfs := int(lab.size.y * 0.12)
	var pen := Color(0.16, 0.2, 0.34, 0.9 * a)
	ci.draw_string(_font, Vector2(lab.position.x + pad, lab.position.y + lab.size.y * 0.5), "HELLAS BASIN", HORIZONTAL_ALIGNMENT_LEFT, -1, hfs, pen)
	ci.draw_string(_font, Vector2(lab.position.x + pad, lab.position.y + lab.size.y * 0.67), "SOLS 1 - 7", HORIZONTAL_ALIGNMENT_LEFT, -1, hfs, pen)
	Diagram.stroke(ci, Vector2(lab.position.x + pad, lab.position.y + lab.size.y * 0.72), _font.get_string_size("SOLS 1 - 7", HORIZONTAL_ALIGNMENT_LEFT, -1, hfs).x, pen, 4, 1.5)
	ci.draw_arc(Vector2(lab.end.x - lab.size.x * 0.17, lab.position.y + lab.size.y * 0.66), lab.size.y * 0.15, 0.2, TAU + 0.5, 28, pen, 1.5, true)   # doodled planet
	ci.draw_arc(Vector2(lab.end.x - lab.size.x * 0.17, lab.position.y + lab.size.y * 0.66), lab.size.y * 0.24, 3.4, 5.9, 18, pen, 1.2, true)
	var tape := Color(0.94, 0.9, 0.74, 0.7 * a)   # tape strips
	var tw := lab.size.x * 0.16
	ci.draw_colored_polygon(PackedVector2Array([lab.position + Vector2(-tw * 0.3, 2), lab.position + Vector2(tw * 0.55, -10), lab.position + Vector2(tw * 0.68, 6), lab.position + Vector2(-tw * 0.17, 18)]), tape)
	ci.draw_colored_polygon(PackedVector2Array([Vector2(lab.end.x - tw * 0.6, lab.position.y - 9), Vector2(lab.end.x + tw * 0.3, lab.position.y + 3), Vector2(lab.end.x + tw * 0.18, lab.position.y + 19), Vector2(lab.end.x - tw * 0.72, lab.position.y + 7)]), tape)
	# stamp
	var st := "PROPERTY OF HELLAS BASE"
	var sfs := clampi(int(ps.x * 0.026), 9, 13)
	var sw := _font.get_string_size(st, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs).x
	var sp := Vector2(ps.x * 0.14, ps.y * 0.88)
	var red := Color(0.62, 0.2, 0.16, 0.55 * a)
	Diagram.hand_rect(ci, Rect2(sp + Vector2(-6, -sfs - 5), Vector2(sw + 12, sfs + 12)), red, 9, 1.5)
	ci.draw_string(_font, sp, st, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs, red)
	# elastic strap
	var bx := ps.x * 0.86
	ci.draw_rect(Rect2(Vector2(bx, 0), Vector2(ps.x * 0.035, ps.y)), Color(0.1, 0.09, 0.085, a))
	ci.draw_line(Vector2(bx + 2.0, 0), Vector2(bx + 2.0, ps.y), Color(1, 1, 1, 0.08 * a), 1.0)

func _draw_contents(ci: CanvasItem, page: Dictionary, ps: Vector2, m: Dictionary, mod: Color, origin: Vector2) -> void:
	var pad: float = m.pad
	var bfs: int = m.bfs
	var y: float = pad + m.hfs
	if page.first:
		ci.draw_string(_font, Vector2(pad, y), "Contents", HORIZONTAL_ALIGNMENT_LEFT, -1, m.hfs, INK * mod)
		_stroke(ci, Vector2(pad, y + m.hfs * 0.35), ps.x * 0.38, Color(INK, 0.6 * mod.a), 2)
	y += m.hfs * 1.6
	for it in page.items:
		var title: String = it[0]
		var num := str(it[1])
		if it.size() > 2 and bool(it[2]):
			ci.draw_string(_font, Vector2(pad - bfs * 0.9, y), "*", HORIZONTAL_ALIGNMENT_LEFT, -1, bfs, Color(0.7, 0.18, 0.1, mod.a))
		elif it.size() > 3 and bool(it[3]):   # a page that teaches a lesson
			ci.draw_string(_font, Vector2(pad - bfs * 0.9, y), "+", HORIZONTAL_ALIGNMENT_LEFT, -1, bfs, Color(PENCIL, mod.a))
		var nw := _font.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, bfs).x
		var tw := _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, bfs).x
		ci.draw_string(_font, Vector2(pad, y), title, HORIZONTAL_ALIGNMENT_LEFT, -1, _fit_line(title, ps.x - pad * 2.0 - nw - 12.0, bfs), INK * mod)
		ci.draw_string(_font, Vector2(ps.x - pad - nw, y), num, HORIZONTAL_ALIGNMENT_LEFT, -1, bfs, INK_SOFT * mod)
		var dx := pad + tw + 8.0
		while dx < ps.x - pad - nw - 8.0:
			ci.draw_circle(Vector2(dx, y - 3.0), 1.0, Color(INK_SOFT, 0.55 * mod.a))
			dx += 7.0
		if origin != Vector2.INF:
			_hits.append([Rect2(origin + Vector2(pad - 6.0, y - bfs - 4.0), Vector2(ps.x - pad * 2.0 + 12.0, bfs + 12.0)), "page", int(it[1])])
		y += bfs * 1.75

func _draw_entry(ci: CanvasItem, page: Dictionary, ps: Vector2, m: Dictionary, mod: Color) -> void:
	var pad: float = m.pad
	if page.cont:
		var ct := "%s (cont.)" % page.title
		var cfs := _fit_line(ct, ps.x - pad * 2.0, m.bfs)
		ci.draw_string(_font, Vector2(pad, pad + m.bfs), ct, HORIZONTAL_ALIGNMENT_LEFT, -1, cfs, INK_SOFT * mod)
	else:
		# shrink long titles to fit (date stamp sits top-right above the title line)
		var hfs := _fit_line(page.title, ps.x - pad * 2.0, m.hfs)
		ci.draw_string(_font, Vector2(pad, pad + m.hfs), page.title, HORIZONTAL_ALIGNMENT_LEFT, -1, hfs, INK * mod)
		var tw := _font.get_string_size(page.title, HORIZONTAL_ALIGNMENT_LEFT, -1, hfs).x
		_stroke(ci, Vector2(pad, pad + m.hfs * 1.35), tw, Color(INK, 0.6 * mod.a), page.title.length())
	if not page.diagram.is_empty():
		var box := Rect2(Vector2(pad, pad + m.hfs * 2.1), Vector2(ps.x - pad * 2.0, m.diag_h))
		Diagram.hand_rect(ci, box, Color(INK_SOFT, 0.45 * mod.a), page.title.length(), 1.2)
		_draw_diagram(ci, page.diagram, box, mod)
	if not page.cont:
		var date := "SOL %d" % int(page.sol)
		var dfs := maxi(10, int(m.bfs * 0.8))
		var dw := _font.get_string_size(date, HORIZONTAL_ALIGNMENT_LEFT, -1, dfs).x
		ci.draw_string(_font, Vector2(ps.x - pad - dw, pad * 0.62), date, HORIZONTAL_ALIGNMENT_LEFT, -1, dfs, Color(PENCIL, 0.75 * mod.a))
		if page.fresh and float(_reveal.get(page.id, INF)) < page.total:
			var nw := _font.get_string_size("NEW", HORIZONTAL_ALIGNMENT_LEFT, -1, dfs).x
			var np := Vector2(ps.x - pad - dw - nw - 14.0, pad * 0.62)
			var red := Color(0.7, 0.18, 0.1, 0.85 * mod.a)
			Diagram.hand_rect(ci, Rect2(np + Vector2(-4, -dfs - 2), Vector2(nw + 8, dfs + 6)), red, 3, 1.5)
			ci.draw_string(_font, np, "NEW", HORIZONTAL_ALIGNMENT_LEFT, -1, dfs, red)
	var reveal: float = float(_reveal.get(page.id, INF)) if page.fresh else INF
	var y: float = page.top + m.bfs
	for i in page.lines.size():
		var line: String = page.lines[i]
		var o := int(page.offs[i])
		if float(o) >= reveal and line != "":
			break
		if line != "":
			var shown := line if reveal >= o + line.length() else line.substr(0, int(reveal - o))
			var col := INK
			if _is_heading(line):
				col = Color(0.55, 0.2, 0.1)
			elif page.fresh and o + line.length() > page.bound:
				col = PENCIL
			ci.draw_string(_font, Vector2(pad, y), shown, HORIZONTAL_ALIGNMENT_LEFT, -1, m.bfs, col * mod)
			if shown.length() < line.length():   # pencil tip at the writing position
				var tx := pad + _font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, m.bfs).x + 2.0
				ci.draw_line(Vector2(tx, y + 2.0), Vector2(tx + 9.0, y - m.bfs - 2.0), Color(0.86, 0.68, 0.36, mod.a), 3.0)
				ci.draw_line(Vector2(tx, y + 2.0), Vector2(tx + 2.0, y - 2.0), Color(PENCIL, mod.a), 2.0)
		y += m.lh

## Largest font size <= max_fs at which `text` fits on one line of width w.
func _fit_line(text: String, w: float, max_fs: int) -> int:
	var fs := max_fs
	while fs > 10 and _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w:
		fs -= 1
	return fs

func _draw_diagram(ci: CanvasItem, shapes: Array, box: Rect2, mod: Color) -> void:
	var expanded: Array = []
	for sh in shapes:
		if sh is Dictionary and str(sh.get("shape", "")) == "label":
			var d: Dictionary = sh.duplicate()
			d["text"] = InputSupport.expand(str(sh.get("text", "")))
			expanded.append(d)
		else:
			expanded.append(sh)
	Diagram.draw(ci, expanded, box.grow(-6.0), Color(INK, 0.85 * mod.a), _font)

func _draw_nav(spine: Vector2, ps: Vector2, mod: Color) -> void:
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

func _stroke(ci: CanvasItem, from: Vector2, length: float, col: Color, seed_i: int) -> void:
	var pts := PackedVector2Array()
	for k in 9:
		var f := k / 8.0
		pts.append(from + Vector2(f * length, sin(f * 5.0 + seed_i * 1.3) * 1.1 - f))
	ci.draw_polyline(pts, col, 2.0, true)

func _ornament(ci: CanvasItem, c: Vector2, mod: Color) -> void:
	var col := Color(INK_SOFT, 0.5 * mod.a)
	ci.draw_line(c + Vector2(-34, 0), c + Vector2(-8, 0), col, 1.5, true)
	ci.draw_line(c + Vector2(8, 0), c + Vector2(34, 0), col, 1.5, true)
	ci.draw_arc(c, 4.0, 0.0, TAU, 16, col, 1.5, true)

## True while the pencil is still writing on a page of the open spread. Only text that sits ON
## these two pages counts: an entry that continues on the next spread must not block page turns
## (that was the "skip the writing and the book locks up" bug).
func _writing_pending() -> bool:
	for side in 2:
		var face := _spread * 2 + side
		if face >= _pages.size():
			continue
		var pg: Dictionary = _pages[face]
		if pg.kind != "entry" or not pg.fresh or (pg.offs as Array).is_empty():
			continue
		var r := float(_reveal.get(pg.id, INF))
		var lim := int(pg.offs[-1]) + str(pg.lines[-1]).length()
		if r < minf(float(lim), float(pg.total)):
			return true
	return false

## Finish every fresh page on the spread right now (all of its continued pages too).
func _finish_writing() -> void:
	for i in 8:
		if not _writing_pending():
			break
		_advance_writing(0.0, true)
	_scribble_t = 0.0
	queue_redraw()

# ------------------------------------------------------------------ input
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	get_viewport().set_input_as_handled()   # the book is modal
	if _closing:
		return
	event = InputSupport.menu_event(event)
	# Any press while the pencil is still going just finishes the writing (Esc still closes).
	var pressed: bool = (event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_WHEEL_DOWN]) \
		or (event is InputEventScreenTouch and event.pressed) \
		or (event is InputEventKey and event.pressed and not event.echo and event.keycode not in [KEY_ESCAPE, KEY_BACKSPACE]) \
		or (event is InputEventJoypadButton and event.pressed and event.button_index != JOY_BUTTON_B)
	if pressed and _writing_pending():
		_finish_writing()
		return
	var pos := Vector2.INF
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_DOWN:
				_turn_to(_spread + 1)
			MOUSE_BUTTON_WHEEL_UP:
				_turn_to(_spread - 1)
			MOUSE_BUTTON_LEFT:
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
			KEY_SPACE, KEY_ENTER, KEY_E:
				_turn_to(_spread + 1)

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
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.35)
		s[i] = lp * env * 0.55
	return SynthSfx._wav(s, rate)
