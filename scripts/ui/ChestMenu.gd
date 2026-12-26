extends KitMenu
class_name ChestMenu
## The storage chest. Left: what's inside. Right: your hotbar and bag. Click a stack to move it across.

signal closed

const PANEL := Rect2(110, 110, 1060, 500)
const S := 72.0
const COLS := 6

var _msg := ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_kit()
	GameAudio.sfx("chest_open", -6.0)

func _process(_d: float) -> void:
	queue_redraw()

func _close() -> void:
	GameAudio.sfx("chest_close", -6.0)
	closed.emit()
	queue_free()

func _click(h: Array) -> void:
	Field.last_msg = ""
	match h[1]:
		"in":
			Field.chest_take(h[2])
		"belt":
			var belt := Field.entries()
			if h[2] < belt.size():
				Field.chest_put(belt[h[2]], false)
		"bag":
			Field.chest_put(Field.pack[h[2]], true)
		"close":
			return _close()
		_:
			return
	_msg = Field.last_msg.split(" - ")[0]
	GameAudio.sfx("bag_move", -4.0)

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
	elif event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).physical_keycode
		if k in [KEY_ESCAPE, KEY_TAB, KEY_I] or event.is_action("interact") or event.is_action("ui_cancel"):
			_close()
		elif k >= KEY_1 and k <= KEY_6:
			_click([Rect2(), "belt", k - KEY_1])
	elif event is InputEventJoypadButton and event.pressed and event.is_action("ui_cancel"):
		_close()
	else:
		return
	get_viewport().set_input_as_handled()

func _grid(at: Vector2, list: Array, n: int, action: String) -> String:
	var tip := ""
	for j in n:
		var e: Dictionary = list[j] if j < list.size() else {}
		var r := Rect2(at + Vector2((j % COLS) * (S + 6), (j / COLS) * (S + 6)), Vector2(S, S))
		slot(r, e, int(e.get("n", e.get("count", 1))), action if not e.is_empty() else "", j)
		if action == "belt":
			text(r.position + Vector2(7, 17), str(j + 1), 11, DIM)
		if not e.is_empty() and r.has_point(mouse):
			tip = str(e["name"])
	return tip

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.55))
	begin()
	box("panel", PANEL)
	var o := PANEL.position
	var rx := o.x + 556
	text(o + Vector2(30, 48), "CHEST", 24, GOLD)
	text(o + Vector2(140, 47), "%d / %d" % [Field.chest.size(), Field.CHEST_SLOTS], 15, DIM)
	button(Rect2(PANEL.end.x - 62, o.y + 18, 40, 40), "X", 18, "close")
	var tip := _grid(o + Vector2(30, 92), Field.chest, Field.CHEST_SLOTS, "in")
	draw_rect(Rect2(o.x + 524, o.y + 76, 3, 340), Color(0, 0, 0, 0.45))
	text(Vector2(rx, o.y + 82), "HOTBAR", 15, DIM)
	tip += _grid(Vector2(rx, o.y + 92), Field.entries(), Field.KIT_SLOTS, "belt")
	text(Vector2(rx, o.y + 194), "BAG", 15, DIM)
	tip += _grid(Vector2(rx, o.y + 204), Field.pack, Field.PACK_SLOTS, "bag")
	var foot := tip if tip != "" else (_msg if _msg != "" else "Click a stack to move it")
	text(o + Vector2(30, PANEL.size.y - 26), foot, 16, CREAM, PANEL.size.x - 60)
