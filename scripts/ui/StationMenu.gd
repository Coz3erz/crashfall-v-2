extends Control
class_name StationMenu
## Minecraft-style bench screen for the two big tables at the back of the base.
##   Left:   your belt (6 slots). Click or press 1-6 to put one on the table.
##   Middle: the table slots (workshop 2, lab 4) -> arrow -> what comes out.
##   Right:  the bench's own notebook (known recipes / additives). J opens the full manual.
## ENTER / SPACE / B works the bench, ESC or E closes. The game is paused while it's open.

signal closed

const INK := Color(0.047, 0.055, 0.094)
const PAPER := Color(0.93, 0.88, 0.76)
const PAPER_D := Color(0.8, 0.74, 0.6)
const SLOT := 60.0

var st = null                  ## Field.Bench
var _font: Font
var _hits: Array = []          ## [Rect2, action, arg]
var _flash := 0.0
var _msg := ""
var _t := 0.0
var _in := 0.0
var _note_at := 0              ## first notebook line shown (scroll over the notebook)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = GameFont.get_font()
	GameAudio.sfx("ui_select", -8.0)

func _lab() -> bool:
	return st != null and st.kind == "lab"

func _process(d: float) -> void:
	_t += d
	_in = move_toward(_in, 1.0, d * 6.0)
	_flash = maxf(0.0, _flash - d)
	queue_redraw()

func _close() -> void:
	GameAudio.sfx("ui_move", -10.0)
	closed.emit()
	queue_free()

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).physical_keycode
		if k >= KEY_1 and k <= KEY_6:
			_add(Field.belt_start() + k - KEY_1)
		elif k == KEY_ENTER or k == KEY_KP_ENTER or k == KEY_SPACE or event.is_action("field_brew"):
			_work()
		elif k == KEY_J:
			_book()
		elif k == KEY_BACKSPACE:
			_take(st.slots.size() - 1)
		elif k == KEY_ESCAPE or event.is_action("interact") or event.is_action("ui_cancel"):
			_close()
		get_viewport().set_input_as_handled()
	elif event is InputEventJoypadButton and event.pressed:
		if event.is_action("ui_cancel"):
			_close()
		elif event.is_action("ui_accept"):
			_work()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var dir := 1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1
		if event.position.x > size.x * 0.5 + 180.0:
			_note_at = clampi(_note_at + dir, 0, maxi(0, _notes().size() - 14))
		else:
			Field.turn_belt(dir)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var p: Vector2 = event.position
		for h in _hits:
			if (h[0] as Rect2).has_point(p):
				match h[1]:
					"belt": _add(h[2])
					"slot": _take(h[2])
					"work": _work()
					"book": _book()
					"close": _close()
				break
		get_viewport().set_input_as_handled()

func _add(i: int) -> void:
	var list: Array = Field.entries()
	if i < 0 or i >= list.size():
		return
	var before: int = st.slots.size()
	Field.station_put(st, list[i])
	if st.slots.size() > before:
		_msg = ""
	else:
		_msg = Field.last_msg
		_flash = 1.2

func _take(i: int) -> void:
	if i < 0 or i >= st.slots.size():
		return
	st.slots.remove_at(i)
	GameAudio.sfx("ui_move", -10.0)

func _work() -> void:
	Field.station_work(st)
	_msg = Field.last_msg
	_flash = 1.6

func _book() -> void:
	Field.open_book(0 if not _lab() else 3, false)

func _used(e: Dictionary) -> int:
	var n := 0
	for s in st.slots:
		if Field._same(s, e):
			n += 1
	return n

func _text(pos: Vector2, s: String, size: int, col: Color, w := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var fs := size
	if w > 0.0:
		while fs > 10 and _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w:
			fs -= 1
		if _font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w:
			while s.length() > 3 and _font.get_string_size(s + "..", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w:
				s = s.left(s.length() - 1)
			s += ".."
	draw_string(_font, pos, s, align, w, fs, col)

func _panel(r: Rect2, fill: Color) -> void:
	draw_rect(Rect2(r.position + Vector2(6, 6), r.size), Color(0, 0, 0, 0.35))
	draw_rect(r.grow(4), INK)
	draw_rect(r, fill)

func _slot(r: Rect2, e: Variant, count := -1, hot := false) -> void:
	draw_rect(r.grow(2), INK)
	draw_rect(r, PAPER_D.darkened(0.1) if not hot else PAPER_D.lightened(0.15))
	draw_rect(Rect2(r.position, Vector2(r.size.x, 3)), PAPER_D.darkened(0.35))
	draw_rect(Rect2(r.position, Vector2(3, r.size.y)), PAPER_D.darkened(0.35))
	if e is Dictionary and not (e as Dictionary).is_empty():
		var gs: Array = e.get("genes", [])
		var c1: Color = Field.COL.get(gs[0], Color.WHITE) if gs.size() > 0 else Color.WHITE
		var c2: Color = Field.COL.get(gs[1], c1) if gs.size() > 1 else c1
		Field.draw_icon(self, Field.icon_key(e), r.grow(-8), c1, c2, 0.5 if e.get("kind", "") == "brews" else 0.0)
		if count > 1 or count == 0:
			_text(r.position + Vector2(r.size.x - 22, r.size.y - 6), str(count), 14, INK if count > 0 else Color(0.6, 0.2, 0.2))

func _draw() -> void:
	_hits.clear()
	if st == null or not is_instance_valid(st):
		return
	var vs := size
	draw_rect(Rect2(Vector2.ZERO, vs), Color(0, 0, 0, 0.55 * _in))
	var W := 860.0
	var H := 440.0
	var o := ((vs - Vector2(W, H)) * 0.5 + Vector2(0, (1.0 - _in) * 40.0)).round()
	var lab := _lab()
	_panel(Rect2(o, Vector2(W, H)), PAPER)
	# title strip
	draw_rect(Rect2(o, Vector2(W, 44)), Color(0.36, 0.22, 0.13) if not lab else Color(0.18, 0.26, 0.3))
	_text(o + Vector2(20, 30), "WOODWORKING WORKSHOP" if not lab else "CHEMISTRY LAB", 22, PAPER)
	var close_r := Rect2(o + Vector2(W - 44, 8), Vector2(28, 28))
	draw_rect(close_r, INK)
	_text(close_r.position + Vector2(8, 21), "X", 18, PAPER)
	_hits.append([close_r, "close", 0])

	# ---- belt
	var list: Array = Field.entries()
	_text(o + Vector2(24, 76), "MY BELT" if Field.belt_rows() == 1 else "MY BELT  %d/%d" % [Field.belt_start() / Field.KIT_SLOTS + 1, Field.belt_rows()], 16, INK)
	for i in Field.KIT_SLOTS:
		var r := Rect2(o + Vector2(24 + (i % 3) * (SLOT + 10), 88 + (i / 3) * (SLOT + 26)), Vector2(SLOT, SLOT))
		var at := Field.belt_start() + i
		var e: Variant = list[at] if at < list.size() else {}
		var left := 0
		if e is Dictionary and not (e as Dictionary).is_empty():
			left = int(e["count"]) - _used(e)
		_slot(r, e, left, r.has_point(get_local_mouse_position()))
		_text(r.position + Vector2(2, SLOT + 16), str(i + 1), 12, INK.lightened(0.35))
		_hits.append([r, "belt", at])
	_text(o + Vector2(24, 296), "Click to add / remove" if Field.belt_rows() == 1 else "Click to add, scroll for more", 12, INK.lightened(0.3), 210.0)

	# ---- table
	var tx := o.x + 260.0
	_text(Vector2(tx, o.y + 76), "ON THE TABLE", 16, INK)
	var cap: int = st.cap()
	for i in cap:
		var r := Rect2(Vector2(tx + (i % 2) * (SLOT + 14), o.y + 96 + (i / 2) * (SLOT + 14)), Vector2(SLOT, SLOT))
		var e: Variant = st.slots[i] if i < st.slots.size() else {}
		_slot(r, e, -1, r.has_point(get_local_mouse_position()))
		_hits.append([r, "slot", i])
	# arrow
	var ay := o.y + 96 + SLOT * 0.5 + (0.0 if not lab else 37.0)
	var ax := tx + 2 * (SLOT + 14) + 8
	for j in 6:
		draw_rect(Rect2(ax + j * 8, ay - 4, 6, 8), INK if fmod(_t * 3.0, 6.0) > j else PAPER_D.darkened(0.3))
	draw_colored_polygon(PackedVector2Array([Vector2(ax + 48, ay - 12), Vector2(ax + 64, ay), Vector2(ax + 48, ay + 12)]), INK)
	# output
	var out_r := Rect2(Vector2(ax + 76, ay - SLOT * 0.6), Vector2(SLOT * 1.2, SLOT * 1.2))
	var res := _preview()
	_slot(out_r, res.get("entry", {}), int(res.get("n", -1)))
	var info_y := o.y + (260.0 if lab else 200.0)
	_text(Vector2(tx, info_y), str(res.get("label", "")), 16, INK, 330.0)
	_text(Vector2(tx, info_y + 20), str(res.get("sub", "")), 13, INK.lightened(0.3), 330.0)
	# work button
	var can: bool = res.get("ok", false)
	var wr := Rect2(Vector2(tx, o.y + H - 92), Vector2(200, 40))
	draw_rect(wr.grow(2), INK)
	draw_rect(wr, Color(0.45, 0.75, 0.4) if can else PAPER_D.darkened(0.15))
	_text(wr.position + Vector2(0, 27), ("CRAFT" if not lab else "BREW") + "  [ENTER]", 16, INK, 200.0, HORIZONTAL_ALIGNMENT_CENTER)
	_hits.append([wr, "work", 0])
	if _flash > 0.0 and _msg != "":
		_text(Vector2(tx, o.y + H - 26), _msg.split(" - ")[0], 14, Color(0.45, 0.15, 0.1, minf(1.0, _flash)), 330.0)

	# ---- notebook (the bench's own journal)
	var nb := Rect2(o + Vector2(W - 250, 60), Vector2(226, H - 84))
	draw_rect(nb.grow(2), INK)
	draw_rect(nb, Color(0.97, 0.94, 0.85))
	for j in int(nb.size.y / 18.0):
		draw_rect(Rect2(nb.position + Vector2(6, 28 + j * 18), Vector2(nb.size.x - 12, 1)), Color(0.55, 0.65, 0.85, 0.35))
	draw_rect(Rect2(nb.position + Vector2(22, 0), Vector2(1, nb.size.y)), Color(0.85, 0.35, 0.3, 0.5))
	_text(nb.position + Vector2(28, 20), "WORKSHOP NOTES" if not lab else "LAB NOTES", 14, INK)
	var y := nb.position.y + 42.0
	for line in _notes().slice(_note_at):
		if y > nb.end.y - 50:
			break
		_text(Vector2(nb.position.x + 28, y), line, 12, INK.lightened(0.15), nb.size.x - 34)
		y += 18
	var br := Rect2(nb.position + Vector2(10, nb.size.y - 40), Vector2(nb.size.x - 20, 30))
	draw_rect(br, INK)
	_text(br.position + Vector2(0, 21), "OPEN MANUAL  [J]", 14, PAPER, br.size.x, HORIZONTAL_ALIGNMENT_CENTER)
	_hits.append([br, "book", 0])

func _preview() -> Dictionary:
	if st.slots.is_empty():
		return {"label": "Add two things." if not _lab() else "Add a pod or brew + more.", "sub": ""}
	if not _lab():
		var pv: Array = Field.craft_preview(st.slots)
		if pv.is_empty():
			return {"label": "No recipe." if st.slots.size() == 2 else "Add one more.", "sub": ""}
		var adds: Array = pv[0]
		return {"entry": adds[0], "n": adds.size(), "label": str(pv[2]), "sub": "-%d KG tomorrow" % int(pv[1]), "ok": true}
	var has_base := false
	for s in st.slots:
		has_base = has_base or s["kind"] == "pods" or s["kind"] == "brews"
	if not has_base or st.slots.size() < 2:
		return {"label": "Needs a pod or brew.", "sub": ""}
	var res: Dictionary = Field.brew_mix(st.slots, true)
	if res.is_empty():
		return {"label": "It would fizzle.", "sub": ""}
	var gs: Array = Field.brew_genes(res)
	var parts: Array = []
	for g in gs:
		parts.append("%s x%s" % [g, str(res[g])])
	return {"entry": {"kind": "brews", "genes": gs, "data": res}, "n": 1, "label": Field.plant_name(gs), "sub": ", ".join(parts), "ok": true}

## Only what I've actually discovered: no walls of text.
func _notes() -> Array:
	var out: Array = []
	if not _lab():
		var known: Array = Field.known("recipe")
		var keys: Array = Field.RECIPES.keys()
		keys.sort()
		for k in keys:
			if known.has(k):
				out.append("%s = %s" % [str(k).replace("+", " + "), Field.RECIPES[k][0]])
		if out.is_empty():
			out.append("Sticks + Iron = Hoe")
	else:
		var b: Array = Field.known("brew")
		for n in b:
			out.append(str(n))
		if out.is_empty():
			out.append("Nothing brewed yet.")
	return out
