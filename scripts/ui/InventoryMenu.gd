extends Control
class_name InventoryMenu
## Backpack screen (I or TAB). Belt on top (6 slots, what you can use), backpack below (12 slots).
## Click a belt slot to put it in the backpack, click a backpack slot to put it back on the belt.
## Everything in here is kept overnight. Same paper look as the supply sheet.

signal closed

const INK := Color(0.047, 0.055, 0.094)
const PAPER := Color(0.93, 0.88, 0.76)
const PAPER_D := Color(0.8, 0.74, 0.6)
const SLOT := 56.0

var _font: Font
var _hits: Array = []
var _in := 0.0
var _hover := ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = GameFont.get_font()
	GameAudio.sfx("ui_select", -10.0)

func _process(d: float) -> void:
	_in = move_toward(_in, 1.0, d * 7.0)
	queue_redraw()

func _close() -> void:
	GameAudio.sfx("ui_move", -10.0)
	closed.emit()
	queue_free()

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).physical_keycode
		if k == KEY_I or k == KEY_TAB or k == KEY_ESCAPE or event.is_action("ui_cancel"):
			_close()
		elif k >= KEY_1 and k <= KEY_6:
			Field.stow(Field.belt_start() + k - KEY_1)
			GameAudio.sfx("ui_move", -8.0)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		for h in _hits:
			if (h[0] as Rect2).has_point(event.position):
				match h[1]:
					"belt": Field.stow(h[2])
					"pack": Field.unstow(h[2])
					"close": _close()
				GameAudio.sfx("ui_move", -8.0)
				break
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		Field.turn_belt(1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		_hover = ""
		for h in _hits:
			if (h[0] as Rect2).has_point(event.position) and h.size() > 3:
				_hover = str(h[3])

func _slot(r: Rect2, e: Variant, n: int) -> void:
	draw_rect(r.grow(2), INK)
	draw_rect(r, PAPER_D.darkened(0.08) if not r.has_point(get_local_mouse_position()) else PAPER_D.lightened(0.15))
	draw_rect(Rect2(r.position, Vector2(r.size.x, 3)), PAPER_D.darkened(0.35))
	draw_rect(Rect2(r.position, Vector2(3, r.size.y)), PAPER_D.darkened(0.35))
	if e is Dictionary and not (e as Dictionary).is_empty():
		var gs: Array = e.get("genes", [])
		var c1: Color = Field.COL.get(gs[0], Color.WHITE) if gs.size() > 0 else Color.WHITE
		var c2: Color = Field.COL.get(gs[1], c1) if gs.size() > 1 else c1
		Field.draw_icon(self, Field.icon_key(e), r.grow(-8), c1, c2, 0.0)
		if n > 1:
			draw_string(_font, r.position + Vector2(r.size.x - 20, r.size.y - 5), str(n), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, INK)

func _draw() -> void:
	_hits.clear()
	var vs := size
	draw_rect(Rect2(Vector2.ZERO, vs), Color(0, 0, 0, 0.5 * _in))
	var W := 6.0 * (SLOT + 10.0) + 40.0
	var H := 360.0
	var o := ((vs - Vector2(W, H)) * 0.5 + Vector2(0, (1.0 - _in) * 30.0)).round()
	draw_rect(Rect2(o + Vector2(6, 8), Vector2(W, H)), Color(0, 0, 0, 0.35))
	draw_rect(Rect2(o, Vector2(W, H)).grow(3), INK)
	draw_rect(Rect2(o, Vector2(W, H)), PAPER)
	draw_line(o + Vector2(14, 10), o + Vector2(14, H - 10), Color(0.8, 0.3, 0.3, 0.6), 1.5)
	draw_string(_font, o + Vector2(28, 36), "BACKPACK", HORIZONTAL_ALIGNMENT_LEFT, -1, 22, INK)
	var close_r := Rect2(o + Vector2(W - 40, 12), Vector2(26, 26))
	draw_rect(close_r, INK)
	draw_string(_font, close_r.position + Vector2(8, 20), "X", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, PAPER)
	_hits.append([close_r, "close", 0])
	# belt
	var list: Array = Field.entries()
	draw_string(_font, o + Vector2(28, 70), "BELT" if Field.belt_rows() == 1 else "BELT  %d/%d  (scroll)" % [Field.belt_start() / Field.KIT_SLOTS + 1, Field.belt_rows()], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, INK.lightened(0.25))
	for i in Field.KIT_SLOTS:
		var r := Rect2(o + Vector2(28 + i * (SLOT + 10), 80), Vector2(SLOT, SLOT))
		var at := Field.belt_start() + i
		var e: Variant = list[at] if at < list.size() else {}
		_slot(r, e, int(e.get("count", 0)) if e is Dictionary else 0)
		_hits.append([r, "belt", at, str(e.get("name", "")) if e is Dictionary else ""])
	# backpack
	draw_string(_font, o + Vector2(28, 166), "BACKPACK  (kept overnight)", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, INK.lightened(0.25))
	for j in Field.PACK_SLOTS:
		var r := Rect2(o + Vector2(28 + (j % 6) * (SLOT + 10), 176 + (j / 6) * (SLOT + 10)), Vector2(SLOT, SLOT))
		var q: Variant = Field.pack[j] if j < Field.pack.size() else {}
		_slot(r, q, int(q.get("n", 0)) if q is Dictionary else 0)
		_hits.append([r, "pack", j, str(q.get("name", "")) if q is Dictionary else ""])
	var tip := _hover if _hover != "" else "Click to move between belt and backpack"
	draw_string(_font, o + Vector2(28, H - 16), tip, HORIZONTAL_ALIGNMENT_LEFT, W - 56, 13, INK.lightened(0.3))
