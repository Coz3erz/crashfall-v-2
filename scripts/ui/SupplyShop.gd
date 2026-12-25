extends KitMenu
class_name SupplyShop
## The morning supply order, typed into an old CRT terminal and radioed out as a distress call.
## This node draws the two screens (one phosphor shader over everything); the child `_case` draws the machine.
## Pure view + input: every rule lives in GameManager (GameManager.why_not says why something can't be added).

signal deploy_confirmed

const LIST := Rect2(84, 124, 808, 276)
const SIDE := Rect2(968, 56, 264, 160)
const ON := Color.WHITE        ## the shader turns brightness into phosphor
const HALF := Color(0.5, 0.5, 0.5)
const OFF := Color.BLACK
const CASE := preload("res://sprites/ui/kit/terminal.png")
const CRT := """
shader_type canvas_item;
void fragment(){
	float l = max(COLOR.r, max(COLOR.g, COLOR.b));
	vec3 c = mix(vec3(0.03, 0.09, 0.07), vec3(0.52, 1.0, 0.6), l);
	c *= mod(floor(FRAGCOORD.y * 0.5), 2.0) < 0.5 ? 0.86 : 1.0;
	COLOR = vec4(c, COLOR.a);
}"""
const ROW := 46.0
const HEAD := 34.0
const TITLES := {"core": "ALWAYS IN STOCK", "rot": "TODAY ONLY", "brew": "GARDEN AND BREWING", "special": "SPECIAL ORDER: ONE A DAY"}

var items: Array[ShopItem] = []
var selected_index := 0
var on_buttons := false
var button_index := 0          ## 0 send, 1 clear, 2 reroll (endless)
var is_closing := false

var _tops: Array[float] = []   ## y of each row inside the scrolled list
var _content_h := 0.0
var _scroll := 0.0
var _scroll_to := 0.0
var _pop: Array[float] = []
var _deny: Array[float] = []
var _bar := 0.0                ## smoothed load bar
var _t := 0.0
var _case: Control
var _sent: Array = []          ## what went out, shown while the doors close
var show_note := true          ## the tutorial puts its own box there
var _prefilled := false
var _sfx: AudioStreamPlayer

func _ready() -> void:
	add_to_group("shop_ui")
	_setup_kit()
	focus_mode = Control.FOCUS_ALL
	_sfx = AudioStreamPlayer.new()
	_sfx.bus = &"SFX"
	_sfx.volume_db = -12.0
	_sfx.stream = SynthSfx.beep_wav()
	add_child(_sfx)
	_refresh_items()
	_bar = _load_frac()
	material = ShaderMaterial.new()
	(material as ShaderMaterial).shader = Shader.new()
	(material as ShaderMaterial).shader.code = CRT
	_case = Control.new()
	_case.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_case.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_case.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_case.draw.connect(_draw_case)
	add_child(_case)

func _refresh_items() -> void:
	if GameManager.offer.is_empty():
		GameManager.roll_offer()
	if not _prefilled:
		_prefilled = true
		GameManager.prefill_order()   # the last order of this run comes back already filled in
	items = GameManager.offer_items()
	if items.is_empty():
		items = ShopCatalog.items()
	_pop.resize(items.size())
	_pop.fill(0.0)
	_deny.resize(items.size())
	_deny.fill(0.0)
	_tops.clear()
	var y := 0.0
	var last := ""
	for it in items:
		var sec := _section(it.id)
		if sec != last and GameManager.endless:
			y += HEAD
		last = sec
		_tops.append(y)
		y += ROW
	_content_h = y
	selected_index = clampi(selected_index, 0, maxi(0, items.size() - 1))

func _section(id: String) -> String:
	if GameManager.sec_core.has(id):
		return "core"
	if GameManager.sec_rot.has(id):
		return "rot"
	return "brew" if GameManager.sec_brew.has(id) else "special"

## Screen rects of the parts, for tutorial spotlights.
func region(part: String) -> Rect2:
	match part:
		"load":
			return to_screen(SIDE)
		"card":
			return to_screen(SIDE)
	return to_screen(Rect2(56, 48, 864, 560))

func _view() -> Rect2:
	return LIST

func _load_frac() -> float:
	return GameManager.load_used() / maxf(1.0, GameManager.budget_for_day(GameManager.current_sol))

func _process(delta: float) -> void:
	_scroll_to = clampf(_scroll_to, 0.0, maxf(0.0, _content_h - _view().size.y))
	_scroll = lerpf(_scroll, _scroll_to, 1.0 - exp(-16.0 * delta))
	if not is_closing:
		_bar = lerpf(_bar, _load_frac(), 1.0 - exp(-10.0 * delta))
	for i in items.size():
		_pop[i] = move_toward(_pop[i], 0.0, delta * 4.0)
		_deny[i] = move_toward(_deny[i], 0.0, delta * 1.2)
	_t += delta
	queue_redraw()

# ------------------------------------------------------------------ drawing
func line(at: Vector2, s: String, fs: int, col := ON, w := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	while w > 0.0 and fs > 10 and width(s, fs) > w:
		fs -= 1
	draw_string(font, at, s, align, w, fs, col)

## A key on the screen: [ TEXT ], inverse video when it is picked.
func key(r: Rect2, s: String, fs: int, action: String, enabled := true, lit := false, arg: Variant = 0, flip := false) -> void:
	var on := enabled and (lit or r.has_point(mouse))
	var fg := OFF if flip else (ON if enabled else HALF)
	if on:
		draw_rect(r, fg)
	else:
		draw_rect(r.grow(-1), Color(fg, 1.0 if enabled else 0.5), false, 2.0)
	line(Vector2(r.position.x + 4, r.get_center().y + fs * 0.36), s, fs, (ON if flip else OFF) if on else Color(fg, 1.0 if enabled else 0.6), r.size.x - 8, HORIZONTAL_ALIGNMENT_CENTER)
	hits.append([r, action, arg])

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), OFF)
	begin()
	if is_closing:
		_draw_sending()
	else:
		_draw_list()
		draw_rect(Rect2(56, 48, 864, 76), OFF)     # rows scroll under the header and the footer
		draw_rect(Rect2(56, 400, 864, 208), OFF)
		line(Vector2(84, 98), "EMERGENCY SUPPLY LINK", 24)
		line(Vector2(84, 98), "DAY %d" % GameManager.shown_day(), 24, ON, 808, HORIZONTAL_ALIGNMENT_RIGHT)
		draw_rect(Rect2(84, 110, 808, 2), ON)
		draw_rect(Rect2(84, 406, 808, 2), HALF)
		if _content_h > LIST.size.y:
			var h := LIST.size.y * LIST.size.y / _content_h
			draw_rect(Rect2(888, LIST.position.y + _scroll / (_content_h - LIST.size.y) * (LIST.size.y - h), 4, h), HALF)
		_draw_detail()
		_draw_keys()
	_draw_side()

func _draw_list() -> void:
	var last := ""
	for i in items.size():
		var y := LIST.position.y + _tops[i] - _scroll
		var sec := _section(items[i].id)
		if sec != last and GameManager.endless and y > LIST.position.y and y - HEAD < LIST.end.y:
			line(Vector2(LIST.position.x, y - 9), "-- " + TITLES[sec], 14, HALF)
			if sec == "special":
				key(Rect2(766, y - HEAD + 4, 50, 26), "<", 14, "special", true, false, -1)
				key(Rect2(822, y - HEAD + 4, 50, 26), ">", 14, "special", true, false, 1)
		last = sec
		if y + ROW > LIST.position.y and y < LIST.end.y and _t * 40.0 > i:   # the list prints itself, top to bottom
			_draw_row(i, Rect2(LIST.position.x, y, LIST.size.x - 14, ROW - 2))

func _draw_row(i: int, r: Rect2) -> void:
	var it := items[i]
	var sel := i == selected_index and not on_buttons
	var n := GameManager.refundable(it.id)
	var why := GameManager.why_not(it.id)
	var fg := OFF if sel else (HALF if why != "" and n == 0 else ON)
	if sel:
		draw_rect(r, ON)
	hits.append([r.intersection(LIST), "row", i])
	var y := r.get_center().y + 7
	line(Vector2(r.position.x + 10, y), (">" if sel else " "), 20, fg)
	line(Vector2(r.position.x + 36, y), it.name.to_upper() + ("  *NEW*" if GameManager.is_new(it.id) else ""), 20, fg, 300)
	line(Vector2(r.position.x + 340, y), "%d KG" % int(it.cost), 18, fg, 100, HORIZONTAL_ALIGNMENT_RIGHT)
	if why != "":
		var hot := _deny[i]
		line(Vector2(r.position.x + 456 + sin(hot * 40.0) * 5.0 * hot, y), why, 14, fg, 160)
	if r.position.y > LIST.position.y - 12 and r.end.y < LIST.end.y + 12:
		key(Rect2(r.end.x - 170, r.position.y + 5, 46, r.size.y - 10), "-", 20, "sub", n > 0, false, i, sel)
		key(Rect2(r.end.x - 54, r.position.y + 5, 46, r.size.y - 10), "+", 20, "add", why == "", false, i, sel)
	line(Vector2(r.end.x - 124, y), str(n), 20 + int(_pop[i] * 8.0), fg, 70, HORIZONTAL_ALIGNMENT_CENTER)

func _draw_detail() -> void:
	if items.is_empty():
		return
	var it := items[selected_index]
	entry_icon({"kind": "item", "id": it.id}, Rect2(84, 416, 128, 100))
	var lim := GameManager.max_for(it.id)
	var own := GameManager.get_item_count(it.id) - GameManager.refundable(it.id)
	line(Vector2(228, 434), "%s.  %s%s" % [it.stat_line().split("   ")[1] if it.stat_line().contains("   ") else it.name.to_upper(), "NO LIMIT" if lim >= 999 else "MAX %d PER ORDER" % lim, ".  GOT %d ALREADY" % own if own > 0 else ""], 14, HALF, 660)
	para(Rect2(228, 442, 660, 76), it.describe(), 16, ON)

func _draw_keys() -> void:
	key(Rect2(84, 530, 380, 48), "SEND DISTRESS CALL", 20, "send", true, on_buttons and button_index == 0)
	key(Rect2(480, 530, 150, 48), "CLEAR", 18, "clear", GameManager.load_used() > 0.0, on_buttons and button_index == 1)
	if GameManager.endless:
		key(Rect2(646, 530, 246, 48), "NEW STOCK -%d KG" % int(GameManager.reroll_cost()), 16, "reroll", GameManager.mass_budget + _rotating_refund() >= GameManager.reroll_cost(), on_buttons and button_index == 2)
	elif fmod(_t, 1.0) < 0.5:
		draw_rect(Rect2(648, 546, 11, 20), ON)   # cursor

func _draw_sending() -> void:
	var out := ["MAYDAY  MAYDAY  MAYDAY", "", "THIS IS HELLAS BASE. ONE ALIVE.", "PLEASE SEND:"] + _sent.slice(0, 7) + ["", "IS ANYONE THERE_"]
	var left := int(_t * 260.0)
	for i in out.size():
		if left <= 0:
			break
		line(Vector2(84, 106 + i * 36), (out[i] as String).left(left), 28 if i == 0 else 20)
		left -= (out[i] as String).length() + 1

## The small screen: rover weight, and the radio carrier underneath.
func _draw_side() -> void:
	var x := SIDE.position.x + 18
	var w := SIDE.size.x - 36
	line(Vector2(x, 86), "SIGNAL OUT" if is_closing else "ROVER LOAD", 15)
	if not is_closing:
		line(Vector2(x, 142), "%d / %d KG" % [int(GameManager.load_used()), int(GameManager.budget_for_day(GameManager.current_sol))], 16, ON, w, HORIZONTAL_ALIGNMENT_CENTER)
		for i in 19:
			var c := Rect2(x + i * 12, 98, 9, 22)
			if float(i) / 19.0 < _bar - 0.001:
				draw_rect(c, ON)
			else:
				draw_rect(c.grow(-1), Color(HALF, 0.6), false, 1.0)
	var amp := 26.0 if is_closing else 7.0
	var mid := 142.0 if is_closing else 178.0
	var prev := Vector2(x, mid)
	for i in range(1, 58):
		var u := i / 57.0
		var p := Vector2(x + u * w, mid + sin(u * 34.0 - _t * 9.0) * amp * sin(u * PI) * (0.6 + 0.4 * sin(u * 9.0 + _t * 3.0)))
		draw_line(prev, p, ON, 2.0)
		prev = p

func _draw_case() -> void:
	_case.draw_set_transform(canvas_origin(), 0.0, Vector2.ONE * canvas_scale())
	_case.draw_texture_rect(CASE, Rect2(Vector2.ZERO, VIEW), false)
	var s := "" if not show_note else MarsWeather.status_text
	if show_note and GameManager.endless and not GameManager.forecast.is_empty():
		s = GameManager.forecast_text()
	var fs := 13
	while fs > 9 and font.get_multiline_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, 108, fs).y > 96:
		fs -= 1
	_case.draw_multiline_string(font, Vector2(1102, 476), s, HORIZONTAL_ALIGNMENT_LEFT, 108, fs, 7, Color(0.3, 0.2, 0.3))

func _rotating_refund() -> float:
	var r := 0.0
	for it in items:
		if not it.core:
			r += it.cost * GameManager.refundable(it.id)
	return r

# ------------------------------------------------------------------ input
func _input(event: InputEvent) -> void:
	if not visible or is_closing or items.is_empty():
		return
	event = InputSupport.menu_event(event)
	if event is InputEventMouseMotion:
		mouse = to_canvas(event.position)
		var h := hit_at(mouse)
		if h.size() > 1 and h[1] in ["row", "add", "sub"]:
			_select(h[2], false)
	elif event is InputEventMouseButton and event.pressed:
		mouse = to_canvas(event.position)
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_scroll_to += -ROW if event.button_index == MOUSE_BUTTON_WHEEL_UP else ROW
			return _handled()
		var h := hit_at(mouse)
		if h.is_empty():
			return
		if event.button_index == MOUSE_BUTTON_RIGHT and h[1] in ["row", "add", "sub"]:
			_change(h[2], -1)
		elif event.button_index == MOUSE_BUTTON_LEFT:
			match h[1]:
				"row": _select(h[2], false)
				"add": _change(h[2], 1)
				"sub": _change(h[2], -1)
				"special": _cycle_special(h[2])
				_: _press(h[1])
		_handled()
	elif event is InputEventKey and event.pressed:
		if event.echo and event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
			return _handled()
		match event.keycode:
			KEY_UP, KEY_W:
				if on_buttons:
					_select(items.size() - 1)
				elif selected_index > 0:
					_select(selected_index - 1)
			KEY_DOWN, KEY_S:
				if not on_buttons and selected_index < items.size() - 1:
					_select(selected_index + 1)
				elif not on_buttons:
					_focus_button(0)
			KEY_LEFT, KEY_A, KEY_MINUS, KEY_KP_SUBTRACT:
				if on_buttons:
					_focus_button(button_index - 1)
				else:
					_change(selected_index, -1)
			KEY_RIGHT, KEY_D, KEY_EQUAL, KEY_PLUS, KEY_KP_ADD:
				if on_buttons:
					_focus_button(button_index + 1)
				else:
					_change(selected_index, 1)
			KEY_TAB, KEY_Q:
				_cycle_special(1)
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
				if on_buttons:
					_press(["send", "clear", "reroll"][button_index])
				else:
					_change(selected_index, 1)
			_:
				return
		_handled()

func _handled() -> void:
	get_viewport().set_input_as_handled()

func _select(i: int, follow := true) -> void:
	if on_buttons or i != selected_index:
		_beep(1.1)
	on_buttons = false
	selected_index = i
	if follow:
		_scroll_to = clampf(_scroll_to, _tops[i] + ROW - _view().size.y, maxf(0.0, _tops[i] - HEAD))

func _focus_button(i: int) -> void:
	on_buttons = true
	button_index = posmod(i, 3 if GameManager.endless else 2)
	_beep(1.1)

func _change(i: int, dir: int) -> void:
	_select(i, false)
	var id := items[i].id
	if GameManager.try_add(id) if dir > 0 else GameManager.try_remove(id):
		_pop[i] = 1.0
		_beep(1.35 if dir > 0 else 0.9)
		SaveManager.request_checkpoint("shop")
	else:
		if dir > 0:
			_deny[i] = 1.0
		_beep(0.6)

func _cycle_special(dir: int) -> void:
	if not GameManager.endless:
		return
	GameManager.cycle_special(dir)
	_refresh_items()
	for i in items.size():
		if _section(items[i].id) == "special":
			_select(i)
	SaveManager.request_checkpoint("shop")

func _press(what: String) -> void:
	match what:
		"send":
			is_closing = true
			_t = 0.0
			for it in items:   # sending empties the order, so the screen keeps its own copy until the doors are shut
				if GameManager.refundable(it.id) > 0:
					_sent.append("%d X %s" % [GameManager.refundable(it.id), it.name.to_upper()])
			_beep(0.7)
			deploy_confirmed.emit()
		"clear":
			GameManager.clear_order()
			_beep(0.8)
			SaveManager.request_checkpoint("shop")
		"reroll":
			if GameManager.endless and GameManager.try_reroll():
				_refresh_items()
				_beep(1.5)
				SaveManager.request_checkpoint("shop")
			else:
				_beep(0.5)

func _beep(pitch: float) -> void:
	_sfx.pitch_scale = pitch
	_sfx.play()
