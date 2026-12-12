extends PanelContainer
## Created by PauseMenu only in a playable debug run. Actions affect the real run.

var _stats: Label
var _feedback: Label
var _box := VBoxContainer.new()
var _loop: DayLoop

func _ready() -> void:
	_loop = get_tree().current_scene.day_loop
	var style := GlassUI.panel()
	style.set_content_margin_all(22)
	add_theme_stylebox_override("panel", style)
	_box.add_theme_constant_override("separation", 10)
	add_child(_box)
	_label("DEV TOOLS    /    SIMULATION PAUSED", 23, GlassUI.CYAN)
	_stats = _label("", 16)
	var hazards := _section("HAZARDS    /    Replaces active event and resumes play")
	for kind in ["Solar Flare", "Dust Storm", "Meteorites", "Power Outage"]:
		_button(hazards, kind, _spawn.bind(kind))
	var vitals := _section("SURVIVAL    /    Set test conditions")
	_button(vitals, "Full vitals", _restore)
	_button(vitals, "Health 10%", BaseManager.set.bind("health", 10.0))
	_button(vitals, "Empty oxygen", BaseManager.set.bind("oxygen_level", 0.0))
	_button(vitals, "Zero warmth", BaseManager.set.bind("temp_level", 0.0))
	var systems := _section("OUTPOST    /    Power and failures")
	_button(systems, "Drain reactor", _energy.bind(0.0))
	_button(systems, "Refill reactor", _energy.bind(100.0))
	_button(systems, "Break nearest", _break_nearest)
	_button(systems, "Repair all", _repair)
	var run := _section("RUN    /    Supplies and clock")
	_button(run, "+1 each item", _supplies)
	_button(run, "+5 med kits", _kits)
	_button(run, "Reset clock", _clock.bind(GameManager.day_length))
	_button(run, "Last 5 seconds", _clock.bind(5.0))
	_feedback = _label("Changes can be saved. Forced events ignore day and frequency limits.", 16, Hazards.AMBER)
	var footer := _row()
	_button(footer, "Clear hazard", Hazards.debug_hazard.bind("clear"))
	_button(footer, "Back to pause", PauseMenu._close_dev)
	_button(footer, "Resume  [F2]", PauseMenu.resume).grab_focus()
	_refresh()

func _label(text: String, size: int, color := Color.WHITE) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", GameFont.get_font())
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	_box.add_child(label)
	return label

func _row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_box.add_child(row)
	return row

func _section(title: String) -> HBoxContainer:
	_label(title, 16, GlassUI.CYAN)
	return _row()

func _button(row: HBoxContainer, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(180, 44)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_override("font", GameFont.get_font())
	GlassUI.style_button(button, 17)
	row.add_child(button)
	button.pressed.connect(func() -> void:
		_feedback.text = text + " applied."
		action.call()
		if not is_queued_for_deletion():
			_refresh())
	return button

func _refresh() -> void:
	_stats.text = "DAY %d    |    %ds left    |    HP %d    |    O2 %d    |    Heat %d    |    Energy %d    |    %.0f / %.0f kW" % [
		GameManager.current_sol, ceili(_loop.time_left), BaseManager.health, BaseManager.oxygen_level,
		BaseManager.temp_level, BaseManager.reactor_energy, BaseManager.current_power_draw, BaseManager.total_power]

func _spawn(kind: String) -> void:
	if kind == "Power Outage" and not BaseManager.has_module("Reactor"):
		_feedback.text = "No reactor available."
		return
	PauseMenu.resume()
	Hazards.debug_hazard(kind)

func _restore() -> void:
	BaseManager.health = 100.0
	BaseManager.oxygen_level = 100.0
	BaseManager.temp_level = 100.0

func _energy(amount: float) -> void:
	BaseManager.reactor_energy = amount
	BaseManager.calculate_power()

func _break_nearest() -> void:
	var pos: Vector2 = get_tree().current_scene.player.global_position
	var nearest: BaseModule
	var best := INF
	for m in BaseManager.active_modules:
		if not is_instance_valid(m) or m.is_constructing or m.is_broken:
			continue
		var distance := pos.distance_squared_to(m.get_center())
		if distance < best:
			nearest = m
			best = distance
	if nearest == null:
		_feedback.text = "No working modules left."
		return
	BaseManager.break_module_with_fx(nearest, true)
	_feedback.text = "Failed: " + nearest.module_name

func _repair() -> void:
	if BaseManager.outage:
		Hazards.debug_hazard("clear")
	for m in BaseManager.active_modules:
		if is_instance_valid(m) and m.is_broken:
			m.repair_module()

func _supplies() -> void:
	for item in ShopCatalog.items():
		GameManager.add_to_inventory(item.id)

func _kits() -> void:
	var kit := ShopCatalog.first_of("heal")
	for i in 5:
		GameManager.add_to_inventory(kit.id)

func _clock(seconds: float) -> void:
	_loop.time_left = seconds
