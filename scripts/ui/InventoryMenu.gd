extends KitMenu
class_name InventoryMenu
## Inventory (I, TAB or the INV tab beside the hotbar). The 6 hotbar slots on top, the bag below.
## Click something to move it between the two. In a test run the bottom half lists every item in the game.

signal closed

const PANEL := Rect2(330, 96, 620, 528)
const S := 72.0
const COLS := 7

var _scroll := 0
var _msg := ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_kit()
	GameAudio.sfx("ui_select", -10.0)

func _process(_d: float) -> void:
	queue_redraw()

func _close() -> void:
	GameAudio.sfx("ui_move", -10.0)
	closed.emit()
	queue_free()

func _bag() -> Array:
	return Field.all_entries() if TestMode.infinite_on() else Field.pack

func _click(h: Array) -> void:
	Field.last_msg = ""
	match h[1]:
		"belt": Field.stow(h[2])
		"bag":
			if TestMode.infinite_on():
				Field.pick(_bag()[h[2]])
			else:
				Field.unstow(h[2])
		"close": return _close()
	_msg = Field.last_msg.split(" - ")[0]
	GameAudio.sfx("ui_move", -8.0)

func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		mouse = to_canvas(event.position)
		return
	if event is InputEventMouseButton and event.pressed:
		mouse = to_canvas(event.position)
		if event.button_index == MOUSE_BUTTON_LEFT:
			var h := hit_at(mouse)
			if not h.is_empty():
				_click(h)
		elif event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_scroll += 1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1
	elif event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).physical_keycode
		if k in [KEY_I, KEY_TAB, KEY_ESCAPE] or event.is_action("ui_cancel"):
			_close()
		elif k >= KEY_1 and k <= KEY_6:
			_click([Rect2(), "belt", k - KEY_1])
	elif event is InputEventJoypadButton and event.pressed and event.is_action("ui_cancel"):
		_close()
	else:
		return
	get_viewport().set_input_as_handled()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.55))
	begin()
	box("panel", PANEL)
	var o := PANEL.position
	text(o + Vector2(30, 46), "INVENTORY", 24, GOLD)
	button(Rect2(o.x + PANEL.size.x - 62, o.y + 18, 40, 40), "X", 18, "close")
	var tip := _msg
	text(o + Vector2(30, 82), "HOTBAR", 15, DIM)
	var belt := Field.entries()
	for i in Field.KIT_SLOTS:
		var e: Dictionary = belt[i] if i < belt.size() else {}
		var r := Rect2(o + Vector2(30 + i * (S + 8), 92), Vector2(S, S))
		slot(r, e, int(e.get("count", 1)), "belt", i)
		text(r.position + Vector2(7, 17), str(i + 1), 11, DIM)
		if not e.is_empty() and r.has_point(mouse):
			tip = str(e["name"])
	var bag := _bag()
	var rows := 4
	var total := maxi(ceili(float(maxi(bag.size(), 0 if TestMode.infinite_on() else Field.PACK_SLOTS)) / COLS), 1)
	_scroll = clampi(_scroll, 0, maxi(0, total - rows))
	text(o + Vector2(30, 194), "ALL ITEMS (TEST RUN)" if TestMode.infinite_on() else "BAG", 15, DIM)
	for j in rows * COLS:
		var at := j + _scroll * COLS
		if at >= maxi(bag.size(), Field.PACK_SLOTS):
			break
		var e: Dictionary = bag[at] if at < bag.size() else {}
		var r := Rect2(o + Vector2(30 + (j % COLS) * (S + 4), 204 + (j / COLS) * (S + 0)), Vector2(S, S - 2))
		slot(r, e, int(e.get("n", e.get("count", 1))), "bag" if not e.is_empty() else "", at)
		if not e.is_empty() and r.has_point(mouse):
			tip = str(e["name"])
	if total > rows:
		draw_rect(Rect2(o.x + PANEL.size.x - 36, o.y + 204, 6, rows * S), Color(0, 0, 0, 0.45))
		draw_rect(Rect2(o.x + PANEL.size.x - 36, o.y + 204 + rows * S * _scroll / total, 6, rows * S * rows / total), DIM)
	text(o + Vector2(30, PANEL.size.y - 14), tip if tip != "" else "Click to move things between the hotbar and the bag", 15, CREAM, PANEL.size.x - 60)
