extends Control
## DEV CONSOLE. F2 or ` in debug builds (in game and on the main menu). Release builds unlock it on the pause
## menu: up up down down left right left right, or tap the "SIGNAL PAUSED" title 7 times quickly.
## Outside a test run every action changes the real run. The logic lives in autoloads/TestMode.gd.
##
## Add a button:  _btn(page, "Label", callable, "tooltip")      in one of the _page_* functions.
## Add a toggle:  _toggle(page, "Label", getter, setter).
## Add a command: one line in _build_commands().

const GREEN := Color(0.62, 0.86, 0.6)
const RED := Color(0.95, 0.5, 0.42)
const MUTED := Color(0.55, 0.55, 0.52)
const TEXT := Color(0.8, 0.8, 0.76)
const EDGE := Color(0.24, 0.24, 0.24)
const HAZARDS := ["Dust Storm", "Solar Flare", "Meteorites", "Power Outage", "Marsquake", "Frost Front",
	"Power Surge", "Perchlorate Haze", "Hull Breach", "Ion Static"]
const PLACES := ["reactor", "journal", "exit", "outside", "breaker", "garden", "wreck", "devil", "far"]
const SCREENS := {"menu": "main_menu", "cutscene": "cutscene", "crash": "crash", "tutorial": "tutorial", "ending": "ending"}

static var _log: Array = []        ## [text, is_error], kept between openings
static var _history: Array = []
static var _last_page := 0

var _font: Font
var _stats: Label
var _out: RichTextLabel
var _line: LineEdit
var _nav: VBoxContainer
var _stack: VBoxContainer
var _pages: Array[Control] = []
var _toggles: Array = []           ## [Button, getter, label]
var _commands: Dictionary = {}     ## name -> [callable(args) , usage, what it does]
var _hist_at := 0

# ------------------------------------------------------------------ layout
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_meta("no_polish", true)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = GameFont.get_font()
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	var sb := _flat(Color(0.035, 0.035, 0.04, 0.96))
	sb.border_color = EDGE
	sb.set_border_width_all(1)
	sb.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	_stats = _label("", 12, MUTED)
	_stats.custom_minimum_size = Vector2(1060, 48)
	_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_stats)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	box.add_child(body)
	_nav = VBoxContainer.new()
	_nav.add_theme_constant_override("separation", 3)
	_nav.custom_minimum_size.x = 150
	body.add_child(_nav)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(898, 400)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	body.add_child(scroll)
	_stack = VBoxContainer.new()
	_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_stack)
	_page_test(_page("test run"))
	_page_items(_page("items", 4))
	_page_base(_page("base"))
	_page_hazards(_page("hazards"))
	_page_player(_page("player"))
	_page_day(_page("day + speed"))
	_page_journal(_page("journal"))
	_page_screens(_page("screens"))
	_out = RichTextLabel.new()
	_out.custom_minimum_size = Vector2(1060, 92)
	_out.scroll_following = true
	_out.add_theme_font_override("normal_font", _font)
	_out.add_theme_font_size_override("normal_font_size", 12)
	_out.add_theme_stylebox_override("normal", _flat(Color(0, 0, 0, 0.45)))
	box.add_child(_out)
	_line = _edit("type a command.  help lists them, TAB completes, UP repeats")
	_line.text_submitted.connect(_submit)
	_line.gui_input.connect(_line_keys)
	box.add_child(_line)
	_build_commands()
	_hist_at = _history.size()
	for l in _log:
		_print_line(l[0], l[1])
	_show_page(_last_page)
	_refresh()
	_line.grab_focus.call_deferred()

static func _flat(col: Color, border := Color(0, 0, 0, 0), left := 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.border_color = border
	sb.border_width_left = left
	sb.anti_aliasing = false
	sb.content_margin_left = 10
	sb.content_margin_right = 8
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb

func _label(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l

func _edit(hint: String) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = hint
	e.add_theme_font_override("font", _font)
	e.add_theme_font_size_override("font_size", 14)
	e.add_theme_stylebox_override("normal", _flat(Color(1, 1, 1, 0.07), GREEN, 2))
	e.add_theme_stylebox_override("focus", _flat(Color(1, 1, 1, 0.04), GREEN, 2))
	return e

func _make_button(text: String, action: Callable, tip := "") -> Button:
	var b := Button.new()
	b.text = text.to_lower()
	b.tooltip_text = tip
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.clip_text = true
	b.custom_minimum_size.y = 28
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_override("font", _font)
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_pressed_color", GREEN)
	b.add_theme_color_override("font_hover_pressed_color", GREEN)
	b.add_theme_stylebox_override("normal", _flat(Color(1, 1, 1, 0.04)))
	b.add_theme_stylebox_override("hover", _flat(Color(1, 1, 1, 0.12), TEXT, 2))
	b.add_theme_stylebox_override("pressed", _flat(Color(1, 1, 1, 0.08), GREEN, 2))
	b.add_theme_stylebox_override("hover_pressed", _flat(Color(1, 1, 1, 0.12), GREEN, 2))
	b.add_theme_stylebox_override("focus", _flat(Color(0, 0, 0, 0), TEXT, 2))
	b.pressed.connect(func() -> void:
		GameAudio.sfx("ui_select", -10.0)
		action.call())
	return b

func _page(title: String, columns := 3) -> GridContainer:
	var i := _pages.size()
	var tab := _make_button(title, _show_page.bind(i))
	tab.toggle_mode = true
	_nav.add_child(tab)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 8)
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stack.add_child(page)
	_pages.append(page)
	return _grid(page, columns)

func _grid(page: Control, columns := 3) -> GridContainer:
	var g := GridContainer.new()
	g.columns = columns
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.add_theme_constant_override("h_separation", 4)
	g.add_theme_constant_override("v_separation", 4)
	page.add_child(g)
	return g

func _section(g: GridContainer, title: String) -> GridContainer:
	g.get_parent().add_child(_label(title, 12, MUTED))
	return _grid(g.get_parent(), g.columns)

## The action may return a message; otherwise the label itself is logged.
func _btn(g: GridContainer, text: String, action: Callable, tip := "") -> Button:
	var b := _make_button(text, func() -> void:
		var r: Variant = action.call()
		_say(r if r is String else text), tip)
	g.add_child(b)
	return b

func _toggle(g: GridContainer, text: String, getter: Callable, setter: Callable, tip := "") -> void:
	var b := _make_button(text, func() -> void: pass, tip)
	b.toggle_mode = true
	b.toggled.connect(func(on: bool) -> void:
		setter.call(on)
		_say("%s: %s" % [text, "on" if on else "off"])
		_refresh())
	g.add_child(b)
	_toggles.append([b, getter, text])

func _show_page(i: int) -> void:
	_last_page = i
	for k in _pages.size():
		_pages[k].visible = k == i
		(_nav.get_child(k) as Button).set_pressed_no_signal(k == i)

func _print_line(text: String, bad: bool) -> void:
	_out.push_color(RED if bad else TEXT)
	_out.add_text(text + "\n")
	_out.pop()

func _say(msg: String, bad := false) -> void:
	if msg == "":
		return
	_log.append([msg, bad])
	if _log.size() > 80:
		_log.pop_front()
	if is_inside_tree():
		_print_line(msg, bad)

func _fail(msg: String) -> String:
	_say(msg, true)
	return ""

# ------------------------------------------------------------------ guards
func _in_day() -> bool:
	return TestMode.world() != null and GameManager.current_phase == GameManager.Phase.SURVIVE

## Runs `action` only in the playable part of the day; closes the console first when there is something to watch.
func _live(action: Callable, watch := true) -> Callable:
	return func() -> Variant:
		if not _in_day():
			return _fail("needs a running day. start a test run first")
		if watch:
			PauseMenu.resume()
		return action.call()

func _still(action: Callable) -> Callable:
	return _live(action, false)

# ------------------------------------------------------------------ pages
func _page_test(g: GridContainer) -> void:
	_btn(g, "START TEST RUN", _start.bind(TestMode.START_DAY, false, true), "Everything built, wired, unlocked and infinite. Your real save is left alone.")
	_btn(g, "START, ENDLESS RULES", _start.bind(1, true, true), "Same, with endless mode difficulty and forecasts.")
	_btn(g, "START AT THE SHOP", _start.bind(TestMode.START_DAY, false, false), "Day card, shop and rover play normally.")
	var s := _section(g, "what is switched on")
	_toggle(s, "INFINITE ITEMS", func() -> bool: return TestMode.infinite, func(on: bool) -> void: TestMode.infinite = on, "Every item on the belt. SHIFT + scroll changes row.")
	_toggle(s, "INSTANT BUILDING", func() -> bool: return TestMode.instant_build, func(on: bool) -> void: TestMode.instant_build = on)
	_toggle(s, "SHOP LISTS EVERYTHING", func() -> bool: return TestMode.all_shop, func(on: bool) -> void:
		TestMode.all_shop = on
		if GameManager.current_phase != GameManager.Phase.BUILD:
			GameManager.roll_offer(), "Applies the next time the shop opens.")
	_toggle(s, "CAN'T DIE", func() -> bool: return Hazards.dev_god, func(on: bool) -> void: Hazards.dev_god = on)
	_toggle(s, "NO RANDOM HAZARDS", func() -> bool: return Hazards.dev_no_hazards, func(on: bool) -> void: Hazards.dev_no_hazards = on)
	_toggle(s, "NO RANDOM BREAKDOWNS", func() -> bool: return TestMode.no_breakdowns, func(on: bool) -> void: TestMode.no_breakdowns = on)
	_toggle(s, "FREEZE CLOCK", func() -> bool: return Hazards.dev_freeze_clock, func(on: bool) -> void: Hazards.dev_freeze_clock = on)
	_btn(s, "PLAY LIKE A NORMAL DAY", func() -> String:
		TestMode.calm(false)
		_refresh()
		return "you can die, hazards roll, machines fail, clock runs", "Turns off the four switches before this one.")
	_btn(s, "CALM EVERYTHING", func() -> String:
		TestMode.calm(true)
		_refresh()
		return "nothing happens unless you start it")

func _page_items(g: GridContainer) -> void:
	var search := _edit("search items")
	g.get_parent().add_child(search)
	g.get_parent().move_child(search, 0)
	var cards: Array = []
	for it in ShopCatalog.items():
		var id: String = it.id
		var b := _btn(g, it.name, _give.bind(id, 1), it.describe())
		if Field.ICONS.has(id):
			b.text = "      " + b.text
			b.draw.connect(func() -> void: Field.draw_icon(b, id, Rect2(6, 2, 24, 24)))
		cards.append([b, (it.name + " " + id).to_lower()])
	search.text_changed.connect(func(t: String) -> void:
		for c in cards:
			c[0].visible = t == "" or (c[1] as String).contains(t.to_lower()))
	var k := _section(g, "crops: one gene each")
	k.columns = 3
	for gene in Field.GOOD + Field.BAD + ["VOLATILE"]:
		for kind in ["seeds", "pods", "brews"]:
			_btn(k, "%s %s" % [gene, kind.trim_suffix("s")], _give_gene.bind(kind, gene), str(Field.INFO.get(gene, "")))

func _page_base(g: GridContainer) -> void:
	_btn(g, "BUILD THE WHOLE BASE", _still(func() -> void: TestMode.build_base(TestMode.world())), "Clears the room, then places and plugs in every machine.")
	_btn(g, "REMOVE ALL MACHINES", _still(func() -> void: TestMode.clear_base(TestMode.world())))
	_btn(g, "FINISH BUILDS", _still(func() -> void:
		for m in BaseManager.modules_in(TestMode.world()):
			if m.is_constructing:
				m._finish_build()))
	_btn(g, "UNPLUG ALL CABLES", _still(func() -> void:
		BaseManager.begin_batch()
		for c in get_tree().get_nodes_in_group("wires"):
			c.disconnect_wire(c.hand_pos)
		BaseManager.end_batch()))
	_btn(g, "REFILL REACTOR", _still(_set_core.bind(100.0)))
	_btn(g, "DRAIN REACTOR", _still(_set_core.bind(0.0)))
	_btn(g, "REPAIR ALL", _still(_repair.bind("")))
	_btn(g, "BREAK ALL", _live(_break.bind("")))
	var b := _section(g, "break one kind of machine")
	for it in ShopCatalog.items():
		if it.is_placeable():
			_btn(b, it.name, _live(_break.bind(it.id)))
	_btn(b, "Reactor", _live(_break.bind("Reactor")))

func _page_hazards(g: GridContainer) -> void:
	for kind in HAZARDS:
		_btn(g, kind, _live(_hazard.bind(kind)), "Starts now and replaces the current one.")
	_btn(g, "METEOR ON ME", _live(Hazards.drop_meteor_on_player))
	_btn(g, "SET ME ON FIRE", _live(Hazards.ignite))
	var s := _section(g, "control")
	_btn(s, "END CURRENT HAZARD", _still(_end_hazard))
	_btn(s, "RANDOM HAZARD IN 3 S", _live(func() -> void:
		Hazards.dev_no_hazards = false
		Hazards.next_in(3.0)), "Also switches random hazards back on.")

func _page_player(g: GridContainer) -> void:
	_btn(g, "FULL HEALTH, AIR, HEAT", _still(func() -> void:
		BaseManager.health = 100.0
		BaseManager.oxygen_level = 100.0
		BaseManager.temp_level = 100.0))
	_btn(g, "HEALTH 10", _still(_set_vital.bind("health", 10.0)))
	_btn(g, "NO AIR", _still(_set_vital.bind("oxygen_level", 0.0)))
	_btn(g, "NO HEAT", _still(_set_vital.bind("temp_level", 0.0)))
	_btn(g, "KILL ME", _live(func() -> void:
		Hazards.dev_god = false
		Hazards._damage(9999.0, "DEV CONSOLE")))
	_toggle(g, "WALK THROUGH WALLS", func() -> bool: return TestMode.noclip, func(on: bool) -> void:
		TestMode.noclip = on
		TestMode.apply_view())
	var s := _section(g, "walking speed")
	for v in [1.0, 2.0, 4.0]:
		_btn(s, "x%d" % v, _walk.bind(v))
	var t := _section(g, "go to")
	for place in PLACES:
		_btn(t, place, _live(_go.bind(place)))
	var e := _section(g, "effects (30 seconds or their normal time)")
	for fx in Field.DUR:
		_btn(e, "%s  %s" % [fx, Field.INFO.get(fx, "")], _still(func() -> void: Field.apply(fx, 1.0, maxf(1.0, 30.0 / Field.DUR[fx]))))
	_btn(e, "CLEAR EFFECTS", _still(func() -> void: Field.effects.clear()))

func _page_day(g: GridContainer) -> void:
	_btn(g, "FINISH THIS DAY", _live(func() -> void: TestMode.world().day_loop._end_day()))
	_btn(g, "LAST 10 SECONDS", _live(func() -> void:
		Hazards.dev_freeze_clock = false
		TestMode.world().day_loop.time_left = 10.0))
	_btn(g, "RESET CLOCK", _still(func() -> void: TestMode.world().day_loop.time_left = GameManager.day_length))
	var d := _section(g, "test run on day (base already built)")
	for day in range(1, GameManager.total_days + 1):
		_btn(d, "DAY %d" % day, _start.bind(day, false, true))
	for day in [1, 5, 15]:
		_btn(d, "ENDLESS DAY %d" % day, _start.bind(day, true, true))
	var m := _section(g, "test run from the shop")
	for day in range(1, GameManager.total_days + 1):
		_btn(m, "DAY %d" % day, _start.bind(day, false, false))
	var s := _section(g, "game speed")
	for v in [0.25, 0.5, 1.0, 2.0, 4.0]:
		_btn(s, "x%s" % str(v), _game_speed.bind(v))

func _page_journal(g: GridContainer) -> void:
	_btn(g, "OPEN JOURNAL", _live(func() -> void: get_tree().get_first_node_in_group("journal_bench").open()))
	_btn(g, "UNLOCK EVERY PAGE", TestMode.unlock_journal, "Written, read, and every lesson learned.")
	_btn(g, "BACK TO DAY ONE PAGES", Journal.reset, "To watch pages appear as you find things.")
	_btn(g, "FORGET LESSONS", func() -> void: Journal._lessons.clear(), "Lessons lower damage and drains, so switch them off to judge balance.")
	_btn(g, "NEW PAGE NOTICE", _live(Journal.debug_slip))
	var b := _section(g, "other books")
	for i in 4:
		_btn(b, ["WORKSHOP MANUAL", "GARDEN LOG", "ITEM CATALOGUE", "LAB MANUAL"][i], _live(Field.open_book.bind(i)))
	_btn(b, "WORKSHOP BENCH", _live(_bench.bind("Workshop")))
	_btn(b, "LAB BENCH", _live(_bench.bind("Lab")))
	_btn(b, "BACKPACK", _live(Field.open_inventory))
	var p := _section(g, "make one thing happen (writes its page)")
	for e in JournalEntries.ENTRIES:
		var key := str(e["unlock"])
		if key != "start":
			_btn(p, str(e["title"]), Journal.trigger.bind(key, true), key)

func _page_screens(g: GridContainer) -> void:
	for s in SCREENS:
		_btn(g, s, _screen.bind(s), "Leaves the current run (a real run is saved first).")
	_btn(g, "SHOP", _start.bind(TestMode.START_DAY, false, false))
	var c := _section(g, "cards and doors")
	_btn(c, "DAY CARD", _live(func() -> void:
		var dl: DayLoop = TestMode.world().day_loop
		await dl._card("DAY %d" % GameManager.shown_day(), DayLoop.TAGLINES[clampi(GameManager.current_sol - 1, 0, 6)], DayLoop.CYAN, 2.4, true)
		if is_instance_valid(dl) and is_instance_valid(dl._intro_card):
			dl._intro_card.queue_free()))
	_btn(c, "BANNER", _live(func() -> void: TestMode.world().day_loop.banner("SUPPLIES ARRIVING", "The rover is bringing what you asked for", DayLoop.AMBER, 2.0)))
	_btn(c, "RESCUE CARD", _live(func() -> void: TestMode.world().day_loop._card("RESCUE TEAM LANDED", "You held the base", DayLoop.AMBER, 3.2, false, true, "rescue")))
	_btn(c, "BLAST DOORS", _live(func() -> void:
		await Transition.shutter_close(0.6)
		Transition.shutter_open(0.7)))
	var v := _section(g, "looking at the art")
	_toggle(v, "HIDE HUD", func() -> bool: return TestMode.hide_hud, func(on: bool) -> void:
		TestMode.hide_hud = on
		TestMode.apply_view())
	for z in [0.35, 0.6, 1.0, 1.6, 2.5]:
		_btn(v, "ZOOM x%s" % str(z), _zoom.bind(z))

# ------------------------------------------------------------------ actions (shared by buttons and commands)
func _start(day: int, endless: bool, skip: bool) -> String:
	if Transition.transitioning:
		return _fail("wait for the screen to finish loading")
	PauseMenu.resume()
	TestMode.start(day, endless, skip)
	return "test run: %sday %d%s" % ["endless " if endless else "", day, "" if skip else " from the shop"]

func _give(id: String, n: int) -> String:
	if TestMode.world() == null or GameManager.current_phase not in [GameManager.Phase.ROVER, GameManager.Phase.SURVIVE]:
		return _fail("needs a running day. start a test run first")
	var it := ShopCatalog.by_id(id)
	if not TestMode.infinite:
		for i in n:
			GameManager.add_to_inventory(id)
	if it.effect_type == "carry":
		var list: Array = Field.entries()
		for i in list.size():
			if list[i].get("id", "") == id:
				Field._select(i)
		return "holding %s" % it.name
	return "%s: %s" % [it.name, "press %s to use it" % InputSupport.label("use_medkit") if it.effect_type == "heal" else "press %s inside to place it" % InputSupport.label("build_mode")]

func _give_gene(kind: String, gene: String) -> String:
	if not _in_day():
		return _fail("needs a running day. start a test run first")
	var data: Variant = {gene: 1.0} if kind == "brews" else [gene]
	if not Field.store[kind].has(data) or not TestMode.infinite:
		Field.store[kind].append(data)
	var list: Array = Field.entries()
	for i in list.size():
		if list[i]["kind"] == kind and list[i]["data"] == data:
			Field._select(i)
	return "holding %s %s" % [gene, kind.trim_suffix("s")]

func _hazard(kind: String) -> String:
	if kind == "Power Outage" and not is_instance_valid(Hazards.breaker):
		return _fail("there is no breaker here")
	Hazards.debug_hazard(kind)
	return "started " + kind

func _end_hazard() -> void:
	if BaseManager.outage:
		Hazards._restore_grid()
	Hazards.clear()

func _set_core(v: float) -> void:
	BaseManager.reactor_energy = clampf(v, 0.0, 100.0)
	BaseManager.calculate_power()

func _set_vital(key: String, v: float) -> String:
	if v < 100.0 and Hazards.dev_god:
		Hazards.dev_god = false
		_say("can't die: off, or it would refill at once")
	BaseManager.set(key, clampf(v, 0.0, 100.0))
	_refresh()
	return "%s %d" % [{"health": "health", "oxygen_level": "air", "temp_level": "heat"}[key], int(v)]

func _break(id: String) -> String:
	var n := 0
	for m in BaseManager.active_modules.duplicate():
		if is_instance_valid(m) and not m.is_broken and not m.is_constructing and (id == "" or m.module_name == id):
			BaseManager.break_module_with_fx(m, true)
			n += 1
	return "broke %d" % n if n > 0 else _fail("none of those are standing")

func _repair(id: String) -> String:
	if BaseManager.outage:
		Hazards.resolve_outage()
	var n := 0
	for m in BaseManager.active_modules:
		if is_instance_valid(m) and m.is_broken and (id == "" or m.module_name == id):
			m.repair_module()
			n += 1
	return "repaired %d" % n

func _bench(id: String) -> String:
	for m in BaseManager.active_modules:
		if is_instance_valid(m) and m.module_name == id:
			if not m.is_powered:
				return _fail("the %s has no power" % id)
			Field.open_bench(m)
			return "opened " + id
	return _fail("no %s built" % id)

func _walk(v: float) -> String:
	TestMode.walk_speed = clampf(v, 0.1, 10.0)
	return "walking speed x%s" % str(TestMode.walk_speed)

func _zoom(v: float) -> String:
	TestMode.zoom = clampf(v, 0.1, 6.0)
	TestMode.apply_view()
	return "zoom x%s" % str(TestMode.zoom)

func _game_speed(v: float) -> String:
	Engine.time_scale = clampf(v, 0.05, 10.0)
	return "game speed x%s" % str(Engine.time_scale)

func _go(place: String) -> String:
	var w := TestMode.world()
	var out: Vector2 = w._outside_spawn()
	match place:
		"reactor": TestMode.teleport(Vector2(640, 330), false)
		"journal": TestMode.teleport(get_tree().get_first_node_in_group("journal_bench").global_position + Vector2(64, 165), false)
		"exit": TestMode.teleport(Vector2(404, 740), false)
		"outside": TestMode.teleport(out + Vector2(0, 90), true)
		"breaker": TestMode.teleport(w.get_node("BreakerPole").global_position + Vector2(0, 90), true)
		"garden": TestMode.teleport(out + Vector2(420, 90), true)
		"wreck": TestMode.teleport(w.get_node("ship").global_position + Vector2(0, 330), true)
		"far": TestMode.teleport(out + Vector2(0, 6000), true)
		"devil":
			var devil: Node2D = w.get_node("OutsideWorld").devil
			if not is_instance_valid(devil) or not devil.active():
				return _fail("the dust devil only comes out from day 4")
			TestMode.teleport(devil.global_position + Vector2(0, 560), true)
	return "moved to " + place

func _screen(key: String) -> String:
	if Transition.transitioning:
		return _fail("wait for the screen to finish loading")
	PauseMenu.resume()
	TestMode.enter()
	Hazards.clear()
	GameManager.current_phase = GameManager.Phase.INTRO
	Transition.change_scene("res://scenes/main scenes/%s.tscn" % SCREENS[key], 0.4)
	return "opening " + key

# ------------------------------------------------------------------ command line
func _build_commands() -> void:
	var flag := func(label: String, obj: Object, prop: String) -> Callable:
		return func(a: Array) -> String:
			var on: bool = a[0] == "on" if not a.is_empty() else not obj.get(prop)
			obj.set(prop, on)
			TestMode.apply_view()
			_refresh()
			return "%s: %s" % [label, "on" if on else "off"]
	_commands = {
		"help": [_help, "help", "this list"],
		"test": [func(a: Array) -> String: return _start(_int(a, 0, TestMode.START_DAY), false, true), "test [day]", "start a test run with everything built"],
		"endless": [func(a: Array) -> String: return _start(_int(a, 0, 1), true, true), "endless [day]", "test run with endless rules"],
		"shop": [func(a: Array) -> String: return _start(_int(a, 0, TestMode.START_DAY), false, false), "shop [day]", "test run that starts at the shop"],
		"give": [_cmd_give, "give <item> [amount]", "part of a name is enough. give everything = +1 of all"],
		"seed": [func(a: Array) -> String: return _cmd_gene("seeds", a), "seed <gene>", "a seed. pod and brew work the same way"],
		"pod": [func(a: Array) -> String: return _cmd_gene("pods", a), "pod <gene>", ""],
		"brew": [func(a: Array) -> String: return _cmd_gene("brews", a), "brew <gene>", ""],
		"hazard": [func(a: Array) -> Variant: return _pick(a, HAZARDS, func(k: String) -> Variant: return _live(_hazard.bind(k)).call()), "hazard <name>", "start a hazard"],
		"stop": [func(_a: Array) -> Variant: return _still(_end_hazard).call(), "stop", "end the current hazard"],
		"go": [func(a: Array) -> Variant: return _pick(a, PLACES, func(k: String) -> Variant: return _live(_go.bind(k)).call()), "go <place>", ", ".join(PLACES)],
		"base": [func(_a: Array) -> Variant: return _still(func() -> String:
			TestMode.build_base(TestMode.world())
			return "base built").call(), "base", "place and plug in every machine"],
		"break": [func(a: Array) -> Variant: return _machine(a, _live, _break), "break <machine|all>", ""],
		"repair": [func(a: Array) -> Variant: return _machine(a, _still, _repair), "repair <machine|all>", ""],
		"hp": [_cmd_vital.bind("health"), "hp <0-100>", "also: air, heat, core"],
		"air": [_cmd_vital.bind("oxygen_level"), "air <0-100>", ""],
		"heat": [_cmd_vital.bind("temp_level"), "heat <0-100>", ""],
		"core": [func(a: Array) -> Variant:
			var v := _num(a, 0, 100.0)
			return _still(func() -> String:
				_set_core(v)
				return "core %d" % int(v)).call(), "core <0-100>", ""],
		"time": [func(a: Array) -> Variant:
			var v := clampf(_num(a, 0, 60.0), 1.0, GameManager.day_length)
			return _still(func() -> String:
				TestMode.world().day_loop.time_left = v
				return "%d seconds left" % int(v)).call(), "time <seconds>", "seconds left in the day"],
		"speed": [func(a: Array) -> String: return _walk(_num(a, 0, 1.0)), "speed <x>", "walking speed"],
		"slowmo": [func(a: Array) -> String: return _game_speed(_num(a, 0, 1.0)), "slowmo <x>", "game speed. 0.25 slow, 1 normal, 4 fast"],
		"zoom": [func(a: Array) -> String: return _zoom(_num(a, 0, 1.0)), "zoom <x>", "camera"],
		"god": [flag.call("can't die", Hazards, "dev_god"), "god [on|off]", ""],
		"noclip": [flag.call("walk through walls", TestMode, "noclip"), "noclip [on|off]", ""],
		"infinite": [flag.call("infinite items", TestMode, "infinite"), "infinite [on|off]", ""],
		"instant": [flag.call("instant building", TestMode, "instant_build"), "instant [on|off]", ""],
		"freeze": [flag.call("clock frozen", Hazards, "dev_freeze_clock"), "freeze [on|off]", ""],
		"hud": [flag.call("hud hidden", TestMode, "hide_hud"), "hud [on|off]", "on = hidden"],
		"screen": [func(a: Array) -> Variant: return _pick(a, SCREENS.keys(), _screen), "screen <name>", ", ".join(SCREENS.keys())],
		"journal": [_cmd_journal, "journal [all|reset]", "open it, unlock every page, or go back to day one pages"],
		"clear": [func(_a: Array) -> String:
			_log.clear()
			_out.clear()
			return "", "clear", "empty this log"],
	}

func _help(_a: Array) -> String:
	for c in _commands:
		var d: Array = _commands[c]
		_say("%s%s" % [d[1], "   " + d[2] if d[2] != "" else ""])
	return ""

func _int(a: Array, i: int, fallback: int) -> int:
	return int(a[i]) if a.size() > i and str(a[i]).is_valid_int() else fallback

func _num(a: Array, i: int, fallback: float) -> float:
	return float(a[i]) if a.size() > i and str(a[i]).is_valid_float() else fallback

## Best match for typed text: exact, then starts with, then contains.
func _match(typed: String, options: Array) -> String:
	var t := typed.to_lower().strip_edges()
	if t == "":
		return ""
	for test in [func(o: String) -> bool: return o == t, func(o: String) -> bool: return o.begins_with(t), func(o: String) -> bool: return o.contains(t)]:
		for o in options:
			if test.call(str(o).to_lower()):
				return str(o)
	return ""

func _pick(a: Array, options: Array, then: Callable) -> Variant:
	var hit := _match(" ".join(a), options)
	return then.call(hit) if hit != "" else _fail("pick one: " + ", ".join(options))

func _item_names(only_machines := false) -> Dictionary:
	var out := {}
	for it in ShopCatalog.items():
		if not only_machines or it.is_placeable():
			out[it.name] = it.id
			out[it.id] = it.id
	return out

func _cmd_give(a: Array) -> String:
	var n := 1
	if a.size() > 1 and str(a[-1]).is_valid_int():
		n = clampi(int(a.pop_back()), 1, 999)
	if a == ["everything"]:
		for it in ShopCatalog.items():
			if _give(it.id, n) == "":
				return ""
		return "+%d of every item" % n
	var names := _item_names()
	var hit := _match(" ".join(a), names.keys())
	return _give(names[hit], n) if hit != "" else _fail("no item called '%s'" % " ".join(a))

func _cmd_gene(kind: String, a: Array) -> Variant:
	return _pick(a, Field.GOOD + Field.BAD + ["VOLATILE"], func(g: String) -> String: return _give_gene(kind, g))

func _machine(a: Array, wrap: Callable, act: Callable) -> Variant:
	var typed := " ".join(a)
	if typed == "" or typed == "all":
		return wrap.call(act.bind("")).call()
	var names := _item_names(true)
	names["Reactor"] = "Reactor"
	var hit := _match(typed, names.keys())
	return wrap.call(act.bind(names[hit])).call() if hit != "" else _fail("no machine called '%s'" % typed)

func _cmd_vital(a: Array, key: String) -> Variant:
	return _still(_set_vital.bind(key, _num(a, 0, 100.0))).call()

func _cmd_journal(a: Array) -> Variant:
	if a == ["all"]:
		TestMode.unlock_journal()
		return "every page unlocked"
	if a == ["reset"]:
		Journal.reset()
		return "journal back to the day one pages"
	return _live(func() -> void: get_tree().get_first_node_in_group("journal_bench").open()).call()

func _submit(text: String) -> void:
	_line.clear()
	_line.grab_focus()
	var words: Array = Array(text.strip_edges().to_lower().split(" ", false))
	if words.is_empty():
		return
	_history.append(text.strip_edges())
	_hist_at = _history.size()
	_say("> " + text.strip_edges())
	var cmd: String = words.pop_front()
	if not _commands.has(cmd):
		_fail("no command '%s'. type help" % cmd)
		return
	var r: Variant = _commands[cmd][0].call(words)
	if r is String:
		_say(r)
	_refresh()

func _line_keys(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed):
		return
	match event.keycode:
		KEY_UP, KEY_DOWN:
			_hist_at = clampi(_hist_at + (-1 if event.keycode == KEY_UP else 1), 0, _history.size())
			_line.text = _history[_hist_at] if _hist_at < _history.size() else ""
			_line.caret_column = _line.text.length()
			_line.accept_event()
		KEY_TAB:
			_complete()
			_line.accept_event()

func _complete() -> void:
	var at := _line.text.find(" ")
	var hit := ""
	if at < 0:
		hit = _match(_line.text, _commands.keys())
	else:
		var options: Array = []
		match _line.text.left(at):
			"give": options = _item_names().keys()
			"break", "repair": options = _item_names(true).keys() + ["Reactor", "all"]
			"hazard": options = HAZARDS
			"go": options = PLACES
			"screen": options = SCREENS.keys()
			"seed", "pod", "brew": options = Field.GOOD + Field.BAD + ["VOLATILE"]
		hit = _match(_line.text.substr(at + 1), options)
		hit = _line.text.left(at + 1) + hit if hit != "" else ""
	if hit != "":
		_line.text = hit.to_lower() + ("" if at >= 0 else " ")
		_line.caret_column = _line.text.length()

# ------------------------------------------------------------------ live readout
func _process(_delta: float) -> void:
	if Engine.get_process_frames() % 10 == 0:
		_refresh()

func _refresh() -> void:
	if not is_inside_tree():
		return
	for t in _toggles:
		var on: bool = t[1].call()
		t[0].set_pressed_no_signal(on)
		t[0].text = "%s %s" % ["[x]" if on else "[ ]", String(t[2]).to_lower()]
	var head := "TEST RUN, nothing here is saved" if TestMode.active else "REAL RUN, changes are saved"
	var w := TestMode.world()
	if w == null:
		_stats.text = "dev console   f2 or esc closes\nno run loaded. start a test run below"
		return
	var next := "-" if Hazards._next_at < 0.0 or Hazards._state != Hazards.S.IDLE else "%ds" % ceili(maxf(0.0, Hazards._next_at - Hazards._timer))
	var p: Vector2 = w.player.global_position
	_stats.text = "%s   f2 or esc closes\n%sday %d  %s   clock %d   health %d  air %d  heat %d  core %d   power %d/%d kw\nhazard %s  next %s   speed x%s   x %d y %d   %d fps" % [
		head, "endless " if GameManager.endless else "", GameManager.shown_day(), GameManager.Phase.keys()[GameManager.current_phase].to_lower(),
		ceili(w.day_loop.time_left), BaseManager.health, BaseManager.oxygen_level, BaseManager.temp_level, BaseManager.reactor_energy,
		BaseManager.current_power_draw, BaseManager.total_power, Hazards.S.keys()[Hazards._state].to_lower(), next,
		str(Engine.time_scale), p.x, p.y, Engine.get_frames_per_second()]
