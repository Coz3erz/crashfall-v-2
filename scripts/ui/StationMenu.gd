extends KitMenu
class_name StationMenu
## Workshop / Lab screen. Left: everything you own (hotbar + bag), click to put it on the table.
## Middle: the table and what comes out. Right: every recipe as pictures, click one to lay it out.
## ENTER / SPACE makes it, BACKSPACE takes one back, ESC or E closes. The game is paused meanwhile.

signal closed

const PANEL := Rect2(40, 60, 1200, 600)
const S := 64.0
const COLS := 5
const RECIPE_H := 62.0

var st = null                  ## Field.Bench
var _msg := ""
var _msg_col := RED
var _flash := 0.0
var _t := 0.0
var _own := 0                  ## scroll, in rows
var _rec := 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_kit()
	GameAudio.sfx("ui_select", -8.0)

func _lab() -> bool:
	return st != null and st.kind == "lab"

func _process(d: float) -> void:
	_t += d
	_flash = maxf(0.0, _flash - d)
	queue_redraw()

func _close() -> void:
	GameAudio.sfx("ui_move", -10.0)
	closed.emit()
	queue_free()

func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		mouse = to_canvas(event.position)
		return
	if event is InputEventMouseButton and event.pressed:
		mouse = to_canvas(event.position)
		var dir := 1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			if mouse.x > PANEL.position.x + 740:
				_rec += dir
			else:
				_own += dir
		elif event.button_index == MOUSE_BUTTON_LEFT:
			var h := hit_at(mouse)
			if not h.is_empty():
				match h[1]:
					"own": _add(Field.bench_items()[h[2]])
					"table": _take(h[2])
					"recipe": _lay_out(h[2])
					"work": _work()
					"close": _close()
	elif event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).physical_keycode
		var belt := Field.entries()
		if k >= KEY_1 and k <= KEY_6:
			if k - KEY_1 < belt.size():
				_add(belt[k - KEY_1])
		elif k in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE] or event.is_action("field_brew"):
			_work()
		elif k == KEY_BACKSPACE:
			_take(st.slots.size() - 1)
		elif k == KEY_ESCAPE or event.is_action("interact") or event.is_action("ui_cancel"):
			_close()
	elif event is InputEventJoypadButton and event.pressed:
		if event.is_action("ui_cancel"):
			_close()
		elif event.is_action("ui_accept"):
			_work()
	else:
		return
	get_viewport().set_input_as_handled()

func _tell(s: String, good := false) -> void:
	_msg = s.split(" - ")[0]
	_msg_col = GREEN if good else RED
	_flash = 2.0

func _add(e: Dictionary) -> void:
	var before: int = st.slots.size()
	Field.station_put(st, e)
	if st.slots.size() == before:
		_tell(Field.last_msg)

func _take(i: int) -> void:
	if i >= 0 and i < st.slots.size():
		st.slots.remove_at(i)
		GameAudio.sfx("table_take", -5.0, 0.08)

func _work() -> void:
	var before: int = st.slots.size()
	Field.station_work(st)
	_tell(Field.last_msg, before > 0 and st.slots.is_empty() and Field.last_msg.begins_with("MADE"))

func _count(e: Dictionary) -> int:
	for o in Field.bench_items():
		if Field._same(o, e):
			return int(o["count"])
	return 0

func _used(e: Dictionary) -> int:
	return st.slots.filter(func(s: Dictionary) -> bool: return Field._same(s, e)).size()

## [have all, have flag per ingredient]
func _have(parts: Array) -> Array:
	var flags: Array = []
	for i in parts.size():
		var need := 0
		for j in i + 1:
			if Field._same(parts[i], parts[j]):
				need += 1
		flags.append(_count(parts[i]) >= need)
	return [not flags.has(false), flags]

func _lay_out(i: int) -> void:
	var parts: Array = Field.bench_recipes(st.kind)[i][0]
	if not _have(parts)[0]:
		_tell("YOU'RE MISSING SOMETHING")
		return
	st.slots.clear()
	for p in parts:
		for o in Field.bench_items():
			if Field._same(o, p):
				Field.station_put(st, o)
				break

func _arrow(at: Vector2, k: float, col: Color) -> void:
	for p in [[0, 2, 7, 2], [5, 0, 2, 6], [7, 1, 1, 4], [8, 2, 1, 2]]:
		draw_rect(Rect2(at + Vector2(p[0], p[1]) * k, Vector2(p[2], p[3]) * k), col)

func _plus(c: Vector2, col: Color) -> void:
	draw_rect(Rect2(c - Vector2(6, 2), Vector2(12, 4)), col)
	draw_rect(Rect2(c - Vector2(2, 6), Vector2(4, 12)), col)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.6))
	if st == null:
		return
	begin()
	var o := PANEL.position
	var tip := ""
	box("panel", PANEL)
	text(o + Vector2(30, 48), "LAB" if _lab() else "WORKSHOP", 26, GOLD)
	button(Rect2(PANEL.end.x - 62, o.y + 18, 40, 40), "X", 18, "close")

	# ---- everything you own
	text(o + Vector2(30, 88), "YOUR THINGS", 16, DIM)
	var mine := Field.bench_items()
	var rows := 6
	_own = clampi(_own, 0, maxi(0, ceili(float(mine.size()) / COLS) - rows))
	for j in rows * COLS:
		var at := j + _own * COLS
		var e: Dictionary = mine[at] if at < mine.size() else {}
		var r := Rect2(o + Vector2(30 + (j % COLS) * (S + 4), 100 + (j / COLS) * (S + 4)), Vector2(S, S))
		var ok := e.is_empty() or Field.bench_takes(st.kind, e)
		slot(r, e, int(e.get("count", 0)) - _used(e) if not e.is_empty() else 1, "own" if not e.is_empty() else "", at, false, 1.0 if ok else 0.3)
		if not e.is_empty() and r.has_point(mouse):
			tip = str(e["name"])
	if mine.is_empty():
		text(o + Vector2(40, 320), "Nothing here yet.", 16, DIM)

	# ---- the table
	var tx := o.x + 412
	text(Vector2(tx, o.y + 88), "ON THE TABLE", 16, DIM)
	var big := 76.0
	for i in st.cap():
		var e: Dictionary = st.slots[i] if i < st.slots.size() else {}
		var r := Rect2(Vector2(tx + (i % 2) * (big + 26), o.y + 104 + (i / 2) * (big + 14)), Vector2(big, big))
		slot(r, e, 1, "table", i)
		if i % 2 == 0:
			_plus(Vector2(r.end.x + 13, r.get_center().y), DIM)
		if not e.is_empty() and r.has_point(mouse):
			tip = str(e["name"])
	var pv := Field.bench_preview(st)
	var mid := o.y + 104 + (big * 0.5 if not _lab() else big + 7)
	_arrow(Vector2(tx + 190 + (sin(_t * 4.0) * 3.0 if not pv.is_empty() else 0.0), mid - 9), 3.0, GOLD if not pv.is_empty() else DIM.darkened(0.4))
	var out := Rect2(tx + 228, mid - 43, 86, 86)
	box("slot_on" if not pv.is_empty() else "slot", out)
	var py := o.y + (220 if not _lab() else 310)
	if not pv.is_empty():
		entry_icon(pv["entry"], out.grow(-11))
		if int(pv["n"]) > 1:
			text(out.end - Vector2(26, 9), "x%d" % int(pv["n"]), 16)
		text(Vector2(tx, py), str(pv["label"]).to_upper(), 19, CREAM, 316)
		para(Rect2(tx, py + 12, 316, 70), str(pv["sub"]), 15, DIM)
	else:
		para(Rect2(tx, py - 14, 316, 60), "Click your things, or click a recipe." if st.slots.is_empty() else ("Add one more thing." if st.slots.size() < 2 else "That doesn't make anything."), 16, DIM)
	if _flash > 0.0:
		text(Vector2(tx, o.y + 424), _msg, 16, Color(_msg_col, minf(1.0, _flash * 2.0)), 316)
	button(Rect2(tx, o.y + 444, 316, 60), "BREW" if _lab() else "CRAFT", 22, "work", not pv.is_empty())

	# ---- recipes
	var rx := o.x + 760
	text(Vector2(rx, o.y + 88), "RECIPES", 16, DIM)
	var list := Field.bench_recipes(st.kind)
	var vis := 7
	_rec = clampi(_rec, 0, maxi(0, list.size() - vis))
	for i in range(_rec, mini(list.size(), _rec + vis)):
		var rc: Array = list[i]
		var hv := _have(rc[0])
		var r := Rect2(rx, o.y + 100 + (i - _rec) * RECIPE_H, 396, RECIPE_H - 4)
		var over := r.has_point(mouse)
		box("card_on" if over else "card", r)
		hits.append([r, "recipe", i])
		var cx := r.position.x + 12
		for p in rc[0].size():
			var b := Rect2(cx, r.position.y + 8, 42, 42)
			entry_icon(rc[0][p], b, 1.0 if hv[1][p] else 0.35)
			if b.has_point(mouse):
				tip = str(rc[0][p]["name"])
			cx += 68
			if p < rc[0].size() - 1:
				_plus(Vector2(cx - 14, r.get_center().y), DIM)
		_arrow(Vector2(r.position.x + 158, r.get_center().y - 9), 3.0, GOLD if hv[0] else DIM.darkened(0.3))
		var pb := Rect2(r.position.x + 206, r.position.y + 8, 42, 42)
		entry_icon(rc[1], pb, 1.0 if hv[0] else 0.6)
		if int(rc[2]) > 1:
			text(Vector2(pb.end.x + 6, r.get_center().y + 7), "x%d" % int(rc[2]), 18, CREAM)
		if hv[0]:
			text(Vector2(r.end.x - 90, r.get_center().y + 5), "READY", 14, GREEN, 78, HORIZONTAL_ALIGNMENT_RIGHT)
		if over and tip == "":
			tip = str(rc[1]["name"]) + (": " + str(rc[3]) if str(rc[3]) != "" else "")
	if list.size() > vis:
		var h := vis * RECIPE_H
		draw_rect(Rect2(rx + 402, o.y + 100, 6, h), Color(0, 0, 0, 0.45))
		draw_rect(Rect2(rx + 402, o.y + 100 + h * _rec / list.size(), 6, h * vis / list.size()), DIM)
	text(o + Vector2(30, PANEL.size.y - 32), tip if tip != "" else "Scroll for more. ENTER makes it, ESC closes.", 16, CREAM if tip != "" else DIM, PANEL.size.x - 60)
