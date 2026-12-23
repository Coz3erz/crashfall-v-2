extends Control
## DEV CONSOLE. Unlock on the pause menu with up up down down left right left right (arrows, WASD or d-pad),
## or on mobile by tapping the "SIGNAL PAUSED" title 7 times quickly. Then F2 / the DEV CONSOLE button. Every action affects the real run.
##
## Add a button: put a line in _build_tabs() -> _btn(tab, "Label", callable, "tooltip").
## Add a toggle: _toggle(tab, "Label", getter, setter).

const S := 4.0
const AMBER := Color(0.86, 0.86, 0.82)
const GREEN := Color(0.62, 0.86, 0.6)
const RED := Color(0.9, 0.45, 0.4)
const CYAN := Color(0.6, 0.8, 0.85)
const MUTED := Color(0.48, 0.48, 0.46)
const BG := Color(0.035, 0.035, 0.04, 0.97)
const EDGE := Color(0.22, 0.22, 0.22)
const TEXT := Color(0.78, 0.78, 0.74)

static func _flat(col: Color, border := Color(0, 0, 0, 0), left := 0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.border_color = border
	sb.border_width_left = left
	sb.anti_aliasing = false
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb
const GAME := "res://scenes/main scenes/game.tscn"

var _font: Font
var _stats: Label
var _feedback: Label
var _tabs: TabBar
var _pages: Array[Control] = []
var _toggles: Array = []      # [CheckButton, getter]
var _feed_t := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = GameFont.get_font()
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(900, 0)
	var sb := _flat(BG)
	sb.border_color = EDGE
	sb.set_border_width_all(1)
	sb.set_content_margin_all(16)
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	var head := HBoxContainer.new()
	box.add_child(head)
	var title := _label("debug", 16, TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(_label("f2 / esc", 12, MUTED))
	_stats = _label("", 12, MUTED)
	_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stats.custom_minimum_size.x = 860
	box.add_child(_stats)
	box.add_child(_rule())
	_tabs = TabBar.new()
	_tabs.add_theme_font_override("font", _font)
	_tabs.add_theme_font_size_override("font_size", 13)
	_tabs.add_theme_color_override("font_selected_color", Color.WHITE)
	_tabs.add_theme_color_override("font_unselected_color", MUTED)
	_tabs.add_theme_color_override("font_hovered_color", Color.WHITE)
	for st in ["tab_selected", "tab_unselected", "tab_hovered", "tab_focus"]:
		var t := _flat(Color(0.12, 0.12, 0.12) if st == "tab_selected" else Color(0, 0, 0, 0))
		t.content_margin_top = 6
		t.content_margin_bottom = 6
		_tabs.add_theme_stylebox_override(st, t)
	box.add_child(_tabs)
	var stack := Control.new()
	stack.custom_minimum_size = Vector2(860, 250)
	box.add_child(stack)
	_build_tabs(stack)
	_tabs.tab_changed.connect(_show_tab)
	_show_tab(0)
	box.add_child(_rule())
	_feedback = _label("forced events ignore the day limit and the one-per-day rule", 12, MUTED)
	box.add_child(_feedback)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 10)
	box.add_child(foot)
	var back := _make_button("back", PauseMenu._close_dev, "")
	foot.add_child(back)
	var res := _make_button("resume", PauseMenu.resume, "")
	foot.add_child(res)
	res.grab_focus()
	_refresh()

# ------------------------------------------------------------------ layout helpers
func _label(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", _font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 1))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	return l

func _rule() -> ColorRect:
	var r := ColorRect.new()
	r.custom_minimum_size = Vector2(0, 2)
	r.color = Color(EDGE, 0.6)
	return r

func _make_button(text: String, action: Callable, tip: String) -> Button:
	var b := Button.new()
	b.text = text.to_lower()
	b.tooltip_text = tip
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(200, 28)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_override("font", _font)
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_color_override("font_color", TEXT)
	b.add_theme_color_override("font_pressed_color", GREEN)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_focus_color", Color.WHITE)
	b.add_theme_stylebox_override("normal", _flat(Color(1, 1, 1, 0.03)))
	b.add_theme_stylebox_override("hover", _flat(Color(1, 1, 1, 0.1), TEXT, 2))
	b.add_theme_stylebox_override("pressed", _flat(Color(1, 1, 1, 0.06), GREEN, 2))
	b.add_theme_stylebox_override("hover_pressed", _flat(Color(1, 1, 1, 0.1), GREEN, 2))
	b.add_theme_stylebox_override("focus", _flat(Color(0, 0, 0, 0), TEXT, 2))
	b.mouse_entered.connect(func() -> void: GameAudio.sfx("ui_move", -14.0))
	b.pressed.connect(func() -> void:
		GameAudio.sfx("ui_select", -10.0)
		action.call()
		if is_inside_tree():
			_refresh())
	return b

func _page(stack: Control, name: String) -> GridContainer:
	_tabs.add_tab(name.strip_edges().to_lower())
	var g := GridContainer.new()
	g.columns = 3
	g.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	g.add_theme_constant_override("h_separation", 4)
	g.add_theme_constant_override("v_separation", 4)
	stack.add_child(g)
	_pages.append(g)
	return g

func _btn(g: GridContainer, text: String, action: Callable, tip := "") -> void:
	g.add_child(_make_button(text, func() -> void:
		action.call()
		_say(text), tip))

func _toggle(g: GridContainer, text: String, getter: Callable, setter: Callable) -> void:
	var b := _make_button(text, func() -> void: pass, "")
	b.toggle_mode = true
	b.button_pressed = getter.call()
	b.toggled.connect(func(on: bool) -> void:
		setter.call(on)
		_say("%s %s" % [text, "ON" if on else "OFF"]))
	g.add_child(b)
	_toggles.append([b, getter, text])

func _show_tab(i: int) -> void:
	for k in _pages.size():
		_pages[k].visible = k == i

func _say(msg: String, col := GREEN) -> void:
	if not is_inside_tree():
		return
	_feedback.text = msg.to_lower()
	_feedback.add_theme_color_override("font_color", col)
	_feed_t = 0.0

# ------------------------------------------------------------------ actions
func _world() -> Node:
	return get_tree().current_scene

func _surviving() -> bool:
	if GameManager.current_phase != GameManager.Phase.SURVIVE:
		_say("Only during the survival part of the day (after the rover).", RED)
		return false
	return true

func _build_tabs(stack: Control) -> void:
	var hz := _page(stack, " HAZARDS ")
	for kind in ["Dust Storm", "Solar Flare", "Meteorites", "Power Outage", "Marsquake", "Frost Front", "Power Surge", "Perchlorate Haze", "Hull Breach", "Ion Static"]:
		_btn(hz, kind.to_upper(), _spawn.bind(kind), "Start now. Replaces whatever hazard is running.")
	_btn(hz, "METEOR ON ME", func() -> void:
		if _surviving():
			PauseMenu.resume()
			Hazards.drop_meteor_on_player())
	_btn(hz, "NEXT HAZARD IN 3 S", func() -> void:
		if _surviving():
			Hazards.next_in(3.0))
	_btn(hz, "END CURRENT HAZARD", func() -> void:
		if BaseManager.outage:
			Hazards._restore_grid()
		Hazards.clear())
	_btn(hz, "RESET DAILY SPECIAL", func() -> void: BaseManager.special_used = false, "Allows another meteor shower / outage today.")
	_toggle(hz, "NO HAZARDS", func() -> bool: return Hazards.dev_no_hazards, func(on: bool) -> void: Hazards.dev_no_hazards = on)

	var me := _page(stack, " SURVIVAL ")
	_toggle(me, "GOD MODE", func() -> bool: return Hazards.dev_god, func(on: bool) -> void: Hazards.dev_god = on)
	_btn(me, "FULL VITALS", func() -> void:
		BaseManager.health = 100.0
		BaseManager.oxygen_level = 100.0
		BaseManager.temp_level = 100.0)
	_btn(me, "HEALTH 10%", func() -> void: BaseManager.health = 10.0)
	_btn(me, "EMPTY AIR", func() -> void: BaseManager.oxygen_level = 0.0)
	_btn(me, "ZERO WARMTH", func() -> void: BaseManager.temp_level = 0.0)
	_btn(me, "SET ME ON FIRE", func() -> void:
		if _surviving():
			Hazards.ignite())
	_btn(me, "KILL ME", func() -> void:
		if _surviving():
			Hazards.dev_god = false
			PauseMenu.resume()
			Hazards._damage(999.0, "DEV CONSOLE"))
	_btn(me, "TELEPORT: BENCH", _tp.bind("journal_bench", false))
	_btn(me, "TELEPORT: BREAKER", _tp.bind("breaker", true))

	var base := _page(stack, " OUTPOST ")
	_btn(base, "DRAIN CORE", func() -> void:
		BaseManager.reactor_energy = 0.0
		BaseManager.calculate_power())
	_btn(base, "REFILL CORE", func() -> void:
		BaseManager.reactor_energy = 100.0
		BaseManager.calculate_power())
	_btn(base, "BREAK NEAREST", _break_nearest)
	_btn(base, "BREAK EVERYTHING", func() -> void:
		for m in BaseManager.active_modules.duplicate():
			if is_instance_valid(m) and not m.is_constructing and not m.is_broken:
				BaseManager.break_module_with_fx(m, true))
	_btn(base, "REPAIR ALL", func() -> void:
		if BaseManager.outage:
			Hazards.resolve_outage()
		for m in BaseManager.active_modules:
			if is_instance_valid(m) and m.is_broken:
				m.repair_module())
	_btn(base, "FINISH BUILDS", func() -> void:
		for m in get_tree().get_nodes_in_group("modules"):
			if m is BaseModule and m.is_constructing:
				m._finish_build())
	_btn(base, "+1 OF EVERY ITEM", func() -> void:
		for it in ShopCatalog.items():
			GameManager.add_to_inventory(it.id))
	_btn(base, "+5 MED KITS", func() -> void:
		var kit := ShopCatalog.first_of("heal")
		for i in 5:
			GameManager.add_to_inventory(kit.id))
	_btn(base, "DISCONNECT ALL CABLES", func() -> void:
		BaseManager.begin_batch()
		for c in get_tree().get_nodes_in_group("wires"):
			if is_instance_valid(c) and c.has_method("disconnect_wire"):
				c.disconnect_wire(c.hand_pos)
		BaseManager.end_batch())

	var run := _page(stack, " DAY & CLOCK ")
	_toggle(run, "FREEZE CLOCK", func() -> bool: return Hazards.dev_freeze_clock, func(on: bool) -> void: Hazards.dev_freeze_clock = on)
	_btn(run, "RESET CLOCK", func() -> void: _loop().time_left = GameManager.day_length)
	_btn(run, "LAST 5 SECONDS", func() -> void: _loop().time_left = 5.0)
	_btn(run, "CLEAR THIS DAY", func() -> void:
		if _loop().running:
			PauseMenu.resume()
			_loop()._end_day()
		else:
			_say("The clock isn't running yet.", RED))
	for d in [1, 3, 4, 5, 7]:
		_btn(run, "JUMP TO DAY %d" % d, _jump.bind(d), "Starts that day fresh from the morning supply request.")

	var jr := _page(stack, " JOURNAL ")
	_btn(jr, "WRITE EVERY PAGE", Journal.write_all, "Fires every journal trigger.")
	_btn(jr, "MARK ALL READ", Journal.mark_all_read)
	_btn(jr, "WIPE JOURNAL", Journal.reset, "Back to the day-one basics.")
	_btn(jr, "TEST NOTIFICATION", Journal.debug_slip)
	_btn(jr, "WRITE: METEORITES", Journal.trigger.bind("hazard:Meteorites", true))
	_btn(jr, "WRITE: POWER OUTAGE", Journal.trigger.bind("hazard:Power Outage", true))
	_btn(jr, "OPEN JOURNAL", func() -> void:
		var b := get_tree().get_first_node_in_group("journal_bench")
		if b != null:
			PauseMenu.resume()
			b.call_deferred("open"))

func _loop() -> DayLoop:
	return _world().day_loop

func _spawn(kind: String) -> void:
	if not _surviving():
		return
	if kind == "Power Outage" and (not BaseManager.has_module("Reactor") or not is_instance_valid(Hazards.breaker)):
		_say("Needs the reactor and breaker box.", RED)
		return
	PauseMenu.resume()
	Hazards.debug_hazard(kind)

func _tp(group: String, outside: bool) -> void:
	var w := _world()
	var target := get_tree().get_first_node_in_group(group) as Node2D
	if target == null:
		_say("Nothing to teleport to.", RED)
		return
	var p: Node2D = w.player
	p.global_position = target.global_position + Vector2(0, 90)
	p.set_outside_mode(outside, w.mars_bounds_rect if outside else Rect2())
	w.wind_particles.active = outside
	w.wind_player.volume_db = w.wind_volume_db if outside else -60.0
	if outside and not w.wind_player.playing:
		w.wind_player.play()

func _break_nearest() -> void:
	var pos: Vector2 = _world().player.global_position
	var best: BaseModule
	var bd := INF
	for m in BaseManager.active_modules:
		if is_instance_valid(m) and not m.is_constructing and not m.is_broken:
			var d := pos.distance_squared_to(m.get_center())
			if d < bd:
				bd = d
				best = m
	if best == null:
		_say("No working machines left.", RED)
		return
	BaseManager.break_module_with_fx(best, true)

func _jump(day: int) -> void:
	PauseMenu.resume()
	Hazards.clear()
	GameManager.current_sol = clampi(day, 1, GameManager.total_days)
	GameManager.begin_day()
	SaveManager.save_day_start({}, GameManager.current_sol)
	Transition.change_scene(GAME, 0.4)

# ------------------------------------------------------------------ live readout
func _process(delta: float) -> void:
	_feed_t += delta
	if Engine.get_process_frames() % 6 == 0:
		_refresh()

func _refresh() -> void:
	var w := _world()
	if w == null or not ("day_loop" in w) or w.day_loop == null:
		return
	var dl: DayLoop = w.day_loop
	var hz: String = ["IDLE", "WARNING", "STORM", "METEORS", "OUTAGE", "BUSY"][Hazards._state]
	var next: String = "-" if Hazards._next_at < 0.0 or Hazards._state != Hazards.S.IDLE else "%ds" % ceili(maxf(0.0, Hazards._next_at - Hazards._timer))
	_stats.text = ("day %d/%d  %s   clock %d:%02d   hp %d  air %d  heat %d  core %d   pwr %d/%d kw\nhazard %s   next %s   special %s   burn %.1fs   slow %.1fs   journal %d pages%s" % [
		GameManager.current_sol, GameManager.total_days, ["INTRO", "BUILD", "ROVER", "SURVIVE", "DEBRIEF"][GameManager.current_phase],
		int(dl.time_left) / 60, int(dl.time_left) % 60, BaseManager.health, BaseManager.oxygen_level, BaseManager.temp_level,
		BaseManager.reactor_energy, BaseManager.current_power_draw, BaseManager.total_power, hz, next,
		"USED" if BaseManager.special_used else ("READY" if GameManager.current_sol >= Hazards.SPECIAL_FROM_DAY else "DAY %d+" % Hazards.SPECIAL_FROM_DAY),
		Hazards.burn_left, Hazards.slow_left, Journal.pages().size(), "  (unread)" if Journal.has_unread() else ""]).to_lower()
	for t in _toggles:
		var b: Button = t[0]
		b.set_pressed_no_signal(t[1].call())
		b.text = "%s %s" % ["[x]" if b.button_pressed else "[ ]", String(t[2]).to_lower()]
