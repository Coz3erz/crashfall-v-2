extends KitMenu
class_name SupplyShop
## The morning supply order. Left: everything the rover sells today. Right: what the picked item does,
## how heavy the rover is, what is on it, and SEND.
## Pure view + input: every rule lives in GameManager (GameManager.why_not says why something can't be added).

signal deploy_confirmed

const LIST := Rect2(32, 84, 748, 604)
const CARD := Rect2(796, 84, 452, 268)
const NOTE := Rect2(796, 364, 452, 62)
const ORDER := Rect2(796, 438, 452, 250)
const ROW := 68.0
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
var show_note := true          ## the tutorial puts its own box there
var _fly: Array = []           ## [entry, from, age]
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
			return to_screen(ORDER)
		"card":
			return to_screen(CARD)
	return to_screen(LIST)

func _view() -> Rect2:
	return LIST.grow(-12)

func _load_frac() -> float:
	return GameManager.load_used() / maxf(1.0, GameManager.budget_for_day(GameManager.current_sol))

func _process(delta: float) -> void:
	_scroll_to = clampf(_scroll_to, 0.0, maxf(0.0, _content_h - _view().size.y))
	_scroll = lerpf(_scroll, _scroll_to, 1.0 - exp(-16.0 * delta))
	_bar = lerpf(_bar, _load_frac(), 1.0 - exp(-10.0 * delta))
	for i in items.size():
		_pop[i] = move_toward(_pop[i], 0.0, delta * 4.0)
		_deny[i] = move_toward(_deny[i], 0.0, delta * 1.2)
	for f in _fly:
		f[2] += delta * 2.6
	_fly = _fly.filter(func(f: Array) -> bool: return f[2] < 1.0)
	queue_redraw()

# ------------------------------------------------------------------ drawing
func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.075, 0.08, 0.115))
	begin()
	text(Vector2(40, 58), "SUPPLY ROVER", 32, CREAM)
	text(Vector2(796, 58), "DAY %d" % GameManager.shown_day(), 32, GOLD, 452, HORIZONTAL_ALIGNMENT_RIGHT)
	box("panel", LIST)
	_draw_list()
	_draw_card()
	_draw_note()
	_draw_order()
	for f in _fly:
		var k: float = 1.0 - pow(1.0 - f[2], 2.0)
		var to := Vector2(ORDER.position.x + 60, ORDER.position.y + 130)
		var p: Vector2 = (f[1] as Vector2).lerp(to, k) - Vector2(0, sin(k * PI) * 70.0)
		entry_icon(f[0], Rect2(p - Vector2(20, 20), Vector2(40, 40)), 1.0 - k * 0.4)

func _draw_list() -> void:
	var v := _view()
	var rows: Array = []
	var last := ""
	draw_rect(Rect2(v.position.x, v.position.y, v.size.x, v.size.y), Color(0.06, 0.07, 0.1, 0.5))
	for i in items.size():
		var y := v.position.y + _tops[i] - _scroll
		var sec := _section(items[i].id)
		if sec != last and GameManager.endless and y - HEAD > v.position.y - HEAD and y - 8 < v.end.y:
			text(Vector2(v.position.x + 10, y - 10), TITLES[sec], 16, GOLD)
			if sec == "special":
				button(Rect2(v.end.x - 150, y - HEAD + 3, 62, 28), "<", 16, "special", true, false, -1)
				button(Rect2(v.end.x - 84, y - HEAD + 3, 62, 28), ">", 16, "special", true, false, 1)
		last = sec
		if y + ROW > v.position.y and y < v.end.y:
			rows.append(i)
	for i in rows:
		_draw_row(i, Rect2(v.position.x, v.position.y + _tops[i] - _scroll, v.size.x - 14, ROW - 4))
	# rows that stick out are covered by the frame around the list
	var bg := Color(0.075, 0.08, 0.115)
	draw_rect(Rect2(LIST.position.x - 4, LIST.position.y - ROW, LIST.size.x + 8, ROW), bg)
	draw_rect(Rect2(LIST.position.x - 4, LIST.end.y, LIST.size.x + 8, ROW), bg)
	var edge := Color(0.14, 0.165, 0.22)
	draw_rect(Rect2(LIST.position.x + 9, LIST.position.y + 3, LIST.size.x - 18, 9), edge)
	draw_rect(Rect2(LIST.position.x + 9, LIST.end.y - 15, LIST.size.x - 18, 9), edge)
	text(Vector2(40, 58), "SUPPLY ROVER", 32, CREAM)
	if _content_h > v.size.y:
		var h := v.size.y * v.size.y / _content_h
		var at := _scroll / (_content_h - v.size.y) * (v.size.y - h)
		draw_rect(Rect2(v.end.x - 9, v.position.y, 6, v.size.y), Color(0, 0, 0, 0.45))
		draw_rect(Rect2(v.end.x - 9, v.position.y + at, 6, h), DIM)

func _draw_row(i: int, r: Rect2) -> void:
	var it := items[i]
	var sel := i == selected_index and not on_buttons
	var n := GameManager.refundable(it.id)
	var why := GameManager.why_not(it.id)
	box("card_on" if sel else "card", r)
	var faded := why != "" and n == 0
	hits.append([r.intersection(_view()), "row", i])
	entry_icon({"kind": "item", "id": it.id}, Rect2(r.position + Vector2(10, 4), Vector2(66, r.size.y - 8)), 0.45 if faded else 1.0)
	var x := r.position.x + 90
	text(Vector2(x, r.position.y + 28), it.name.to_upper(), 19, DIM if faded else CREAM, 300)
	var sub := "%d KG" % int(it.cost)
	var owned := GameManager.get_item_count(it.id) - n
	if owned > 0:
		sub += "     GOT %d ALREADY" % owned
	text(Vector2(x, r.position.y + 50), sub, 14, DIM)
	if GameManager.is_new(it.id):
		text(Vector2(x + 316, r.position.y + 28), "NEW", 14, GOLD)
	if why != "":
		var hot := _deny[i]
		text(Vector2(x + 220 + sin(hot * 40.0) * 5.0 * hot, r.position.y + 50), why, 14, RED.lerp(Color.WHITE, hot * 0.5), 180, HORIZONTAL_ALIGNMENT_RIGHT)
	var bx := r.end.x - 172
	var by := r.position.y + 10
	if by > _view().position.y - 20 and by + 44 < _view().end.y + 20:
		button(Rect2(bx, by, 48, 44), "-", 24, "sub", n > 0, false, i)
		button(Rect2(bx + 112, by, 48, 44), "+", 24, "add", why == "", false, i)
	var fs := 24 + int(_pop[i] * 10.0)
	text(Vector2(bx + 48, r.get_center().y + fs * 0.36), str(n), fs, GOLD if n > 0 else DIM, 64, HORIZONTAL_ALIGNMENT_CENTER)

func _draw_card() -> void:
	box("panel", CARD)
	if items.is_empty():
		return
	var it := items[selected_index]
	var pic := Rect2(CARD.position + Vector2(20, 22), Vector2(132, 132))
	box("slot", pic)
	entry_icon({"kind": "item", "id": it.id}, pic.grow(-14))
	var x := pic.end.x + 18
	text(Vector2(x, CARD.position.y + 48), it.name.to_upper(), 24, GOLD, CARD.end.x - x - 20)
	var y := CARD.position.y + 78
	for s in it.stat_line().split("  "):
		if s.strip_edges() not in [""] and not s.strip_edges().begins_with("MAX "):
			text(Vector2(x, y), s.strip_edges(), 16, CREAM, CARD.end.x - x - 20)
			y += 22
	var lim := GameManager.max_for(it.id)
	text(Vector2(x, y), "NO LIMIT" if lim >= 999 else "MAX %d PER ORDER" % lim, 16, DIM, CARD.end.x - x - 20)
	para(Rect2(CARD.position + Vector2(22, 168), Vector2(CARD.size.x - 44, CARD.size.y - 186)), it.describe(), 16)

func _draw_note() -> void:
	if not show_note:
		return
	var s := MarsWeather.status_text
	if GameManager.endless and not GameManager.forecast.is_empty():
		s = "Forecast: " + GameManager.forecast_text()
	para(NOTE.grow(-6), s, 15, DIM)

func _draw_order() -> void:
	box("panel", ORDER)
	var x := ORDER.position.x + 22
	var w := ORDER.size.x - 44
	var used := int(GameManager.load_used())
	var cap := int(GameManager.budget_for_day(GameManager.current_sol))
	text(Vector2(x, ORDER.position.y + 40), "ROVER LOAD", 18)
	text(Vector2(x, ORDER.position.y + 40), "%d / %d KG" % [used, cap], 18, GOLD, w, HORIZONTAL_ALIGNMENT_RIGHT)
	var bar := Rect2(x, ORDER.position.y + 52, w, 26)
	box("slot", bar)
	var fill := snappedf((w - 12) * clampf(_bar, 0.0, 1.0), 3.0)
	draw_rect(Rect2(bar.position + Vector2(6, 6), Vector2(fill, 14)), Color(0.86, 0.6, 0.22))
	draw_rect(Rect2(bar.position + Vector2(6, 6), Vector2(fill, 4)), Color(1.0, 0.84, 0.45))
	var ix := x
	var shown := 0
	for it in items:
		var n := GameManager.refundable(it.id)
		if n <= 0:
			continue
		shown += 1
		if ix > x + w - 48:
			continue
		var r := Rect2(ix, ORDER.position.y + 92, 48, 48)
		box("slot", r)
		entry_icon({"kind": "item", "id": it.id}, r.grow(-7))
		if n > 1:
			text(r.end - Vector2(width(str(n), 14) + 5, 5), str(n), 14)
		ix += 51
	if shown == 0:
		text(Vector2(x, ORDER.position.y + 122), "Nothing on it yet. Press + to load something.", 15, DIM, w)
	var by := ORDER.position.y + 158
	var extra := 2 if GameManager.endless else 1
	button(Rect2(x, by, w - extra * 112, 64), "SEND ROVER", 24, "send", true, on_buttons and button_index == 0)
	button(Rect2(x + w - 104, by, 104, 64), "CLEAR", 16, "clear", shown > 0, on_buttons and button_index == 1)
	if GameManager.endless:
		button(Rect2(x + w - 216, by, 104, 64), "NEW STOCK %dKG" % int(GameManager.reroll_cost()), 14, "reroll", GameManager.mass_budget + _rotating_refund() >= GameManager.reroll_cost(), on_buttons and button_index == 2)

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
		if dir > 0:
			_fly.append([{"kind": "item", "id": id}, Vector2(LIST.position.x + 60, _view().position.y + _tops[i] - _scroll + 30), 0.0])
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
			_fly.clear()
			_beep(0.7)
			# Stop redrawing: sending empties the order, and the sheet has to stay exactly as it is
			# until the blast doors have closed over it.
			set_process(false)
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
