extends Node2D
## Hands-on briefing (~2-3 min): walk, order, build, wire, stack panels, bars, repair,
## dust storm, solar flare, med kit. Advanced mechanics live in the Encyclopedia. Never saves; restores manager state on exit.
## Story entry (crash choice) continues into Day 1; How to Play replay returns to the menu.

@export var enable_tutorial_dim: bool = true
@export var enable_region_spotlights: bool = true
@export var commander_sprite: Texture2D          ## leave empty to auto-use the captain art
@export var commander_name: String = "COMMANDER"

const GAME_SCENE := "res://scenes/main scenes/game.tscn"
const MENU_SCENE := "res://scenes/main scenes/main_menu.tscn"
const CAPTAIN_FRAMES := "res://sprites/space station tileset/godot/spriteframes/captain.tres"
const GameScript := preload("res://scripts/main scenes/game.gd")

signal _ev(kind: String)

var _pending_events: Array[String] = []
var _saved_inventory: Dictionary
var _saved_pending: Dictionary
var _saved_phase: int
var _saved_field: Dictionary
var _saved_morning: Dictionary
var _saved_mass: float
var _speaker_texture: Texture2D
var _objective_label: Label
var _objective_panel: PanelContainer
var _objective_source := ""
var _poll: Timer
var _reactor: BaseModule
var _step := ""                 ## current hands-on step (for tests / debugging)
var _shop_layer: CanvasLayer
var _done := false
var _cancelled := false
var _leaving := false
var _skip: TutorialSkip
var _shop: SupplyShop
var _objective_corner := "top"

func _ready() -> void:
	set_meta("show_hud", false)
	_poll = Timer.new()
	_poll.wait_time = 0.05
	add_child(_poll)
	_poll.start()
	_saved_inventory = GameManager.inventory.duplicate(true)
	_saved_pending = GameManager.pending_delivery.duplicate(true)
	_saved_phase = GameManager.current_phase
	_saved_mass = GameManager.mass_budget
	GameManager.current_phase = GameManager.Phase.BUILD   # no hazards, no drain, no death
	for key in GameManager.inventory:
		GameManager.inventory[key] = 0
	for key in GameManager.pending_delivery:
		GameManager.pending_delivery[key] = 0
	var player := $Player as Node2D
	$BuildCamera.enabled = false
	player.enable_player()
	_speaker_texture = _find_portrait(player)
	_reactor = $Reactor as BaseModule
	GameManager._give_hammer()
	_saved_field = Field._now()
	_saved_morning = Field._morning.duplicate(true)
	Field.reset()   # an empty bag and garden; the real ones come back on exit
	Field.sel = 0
	GameManager.mass_budget = GameManager.budget_for_day(1)
	GameAudio.play_game_music()
	_build_objective_panel()
	_build_skip_button()
	EventBus.player_moved.connect(_on_player_moved)
	_run()

# ------------------------------------------------------------------ setup
func _module(name: String, nth := 0) -> BaseModule:
	var i := 0
	for m in BaseManager.active_modules:
		if is_instance_valid(m) and m.module_name == name and is_ancestor_of(m):
			if i == nth:
				return m
			i += 1
	return null

func _built(name: String) -> int:
	var n := 0
	for m in BaseManager.active_modules:
		if is_instance_valid(m) and m.module_name == name and not m.is_constructing and is_ancestor_of(m):
			n += 1
	return n

func _top_up(item: String, need: int) -> bool:
	if GameManager.get_item_count(item) >= need:
		return false
	GameManager.inventory[item] = need
	return true

func _find_portrait(player: Node2D) -> Texture2D:
	if commander_sprite != null:
		return commander_sprite
	if Dialogue.character_sprite != null:
		return Dialogue.character_sprite
	if ResourceLoader.exists(CAPTAIN_FRAMES):
		var sf := load(CAPTAIN_FRAMES) as SpriteFrames
		if sf != null:
			for anim in sf.get_animation_names():
				if sf.get_frame_count(anim) > 0:
					return sf.get_frame_texture(anim, 0)
	var sprite := player.get_node_or_null("Sprite2D") as Sprite2D
	return sprite.texture if sprite != null else null

func _build_objective_panel() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 70
	add_child(layer)
	_objective_panel = PanelContainer.new()
	_objective_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := GlassUI.panel(Color(0.03, 0.10, 0.16, 0.9), Color(0.55, 1.0, 0.78), 12, 10)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	_objective_panel.add_theme_stylebox_override("panel", sb)
	_objective_label = Label.new()
	_objective_label.add_theme_font_override("font", GameFont.get_font())
	_objective_label.add_theme_font_size_override("font_size", 18)
	_objective_label.add_theme_color_override("font_color", Color(0.75, 1.0, 0.9))
	_objective_panel.add_child(_objective_label)
	layer.add_child(_objective_panel)
	_objective_panel.visible = false

func _build_skip_button() -> void:
	_skip = TutorialSkip.new()
	_skip.skip_requested.connect(func() -> void: _leave(false))
	add_child(_skip)

## Top-right "Skip tutorial": mouse, touch, Backspace or the controller Back/Select button.
class TutorialSkip extends CanvasLayer:
	signal skip_requested
	var button: Button
	func _ready() -> void:
		layer = 140   # above dialogue, below the pause menu
		button = Button.new()
		button.flat = true
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_override("font", GameFont.get_font())
		button.add_theme_font_size_override("font_size", 17)
		for k in ["font_color", "font_hover_color", "font_pressed_color"]:
			button.add_theme_color_override(k, Color(0.93, 0.9, 0.86, 0.8))
		button.custom_minimum_size = Vector2(170, 46)
		button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		button.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		button.offset_right = -18
		button.offset_top = 14
		button.pressed.connect(func() -> void: skip_requested.emit())
		add_child(button)
	func _process(_d: float) -> void:
		var key := {"gamepad": "Back", "touch": ""}.get(InputSupport.device_kind, "Backspace") as String
		button.text = "Skip tutorial" + ("  " + key if key != "" else "")
		visible = not get_tree().paused
	func _input(event: InputEvent) -> void:
		if get_tree().paused:
			return
		var hit := false
		if (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) \
				or (event is InputEventScreenTouch and event.pressed):
			hit = button.get_global_rect().has_point(event.position)
		elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_BACKSPACE:
			hit = true
		elif event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_BACK:
			hit = true
		if hit:
			get_viewport().set_input_as_handled()
			skip_requested.emit()

# ------------------------------------------------------------------ plumbing
## One line, top-centre (or under the item card while the supply sheet is open). Hidden while the
## commander is talking, so the two never stack on top of each other.
func _objective(text: String, corner := "top") -> void:
	_objective_source = text
	_objective_corner = corner
	_objective_panel.visible = text != "" and not Dialogue._line_visible
	_objective_label.text = InputSupport.expand(text)
	_objective_panel.reset_size()
	_place_objective()

func _place_objective() -> void:
	var vs := get_viewport().get_visible_rect().size
	var on_sheet := _objective_corner == "shop" and is_instance_valid(_shop)
	# Under the item card the free strip is narrow, so wrap at a smaller size there.
	var card := _shop.region("card") if on_sheet else Rect2()
	_objective_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if on_sheet else TextServer.AUTOWRAP_OFF
	_objective_label.add_theme_font_size_override("font_size", 14 if on_sheet else 18)
	_objective_label.custom_minimum_size.x = (vs.x - 18.0 - card.position.x - 28.0) if on_sheet else 0.0
	var sz := _objective_panel.get_combined_minimum_size()
	_objective_panel.size = sz
	if on_sheet:
		_objective_panel.position = Vector2(card.position.x, minf(card.end.y + 6.0, vs.y - sz.y - 4.0))
	else:
		_objective_panel.position = Vector2(roundf((vs.x - sz.x) * 0.5), 16.0)

func _on_player_moved(p: Node2D) -> void:
	if p == $Player:
		_record_event("moved")

## Latched: an action done early is remembered, so a step can never deadlock.
func _record_event(kind: String) -> void:
	if not _pending_events.has(kind):
		_pending_events.append(kind)
	_ev.emit(kind)

func _wait_event(kind: String) -> void:
	while not _pending_events.has(kind) and not _cancelled:
		await _ev

## State-based wait (polled on a child timer, so it dies with the scene).
func _wait_until(cond: Callable) -> void:
	while not _cancelled and not cond.call():
		await _poll.timeout

func _say(text: String, dim: bool = false, anchor: Variant = null, spot: Variant = null) -> void:
	if _cancelled:
		return
	if anchor == null:
		anchor = Dialogue.SCREEN if dim else $Player
	($Player as Node).call("set_input_locked", true)
	_objective_panel.visible = false
	Dialogue.avoid_rects = [_skip.button.get_global_rect()] if is_instance_valid(_skip) else []
	Dialogue.show_dialogue(text, anchor, commander_name, _speaker_texture, true)
	Dialogue._set_dim(dim and enable_tutorial_dim, spot if enable_region_spotlights else null)
	while Dialogue._line_visible and not _cancelled:
		await _poll.timeout
	if _cancelled:
		return
	Dialogue._set_dim(false, null)
	_objective_panel.visible = _objective_source != ""
	if not is_instance_valid(_shop):
		($Player as Node).call("set_input_locked", false)

## The status plate exactly as it is drawn right now, with a little air around it.
func _bars_rect() -> Rect2:
	return (Polish._hud_panel.get_global_transform() * Rect2(Vector2.ZERO, Polish._hud_panel.size)).grow(8.0)

# ------------------------------------------------------------------ the briefing
## About 2-3 minutes, all hands-on: walk, order, build, wire, stack panels, read the bars,
## repair, survive a storm, dodge a flare, heal. Details live in the Encyclopedia.
func _run() -> void:
	await get_tree().process_frame
	await _say("You made it down in one piece. Rescue is seven days out, so let's get this base working. Follow my lead.", true)
	await _chapter_walk()
	await _chapter_order()
	await _chapter_build()
	await _chapter_wire()
	await _chapter_stack()
	await _chapter_bars()
	await _chapter_repair()
	await _chapter_storm()
	await _chapter_flare()
	await _chapter_medkit()
	if _cancelled:
		return
	_objective("")
	await _say("That's everything you need to get through a day. Everything else goes in your journal. It's on the workbench inside the base: walk up and press {interact}. Every control, every machine, every disaster you survive gets written in there in your own words, with hints for tricks I won't spell out here. Read it. It's how you get good at this.", true)
	if _cancelled:
		return
	await _say("One last thing. Storms and flares are only the start. Worse disasters show up later in the week. When something new hits you, it gets written into the journal, so go to the bench and read it.", true)
	if _cancelled:
		return
	_leave(true)

func _do(step: String, objective: String) -> void:
	_step = step
	_objective(objective)

func _chapter_walk() -> void:
	if _cancelled:
		return
	_do("move", "Walk around  ({move})")
	await _wait_event("moved")
	await SceneDelay.timer(self, 1.2, false).timeout

func _chapter_order() -> void:
	if _cancelled:
		return
	await _say("Every morning you order supplies. The rover can only carry so much weight, so choose carefully.", true)
	if _cancelled:
		return
	_shop_layer = CanvasLayer.new()
	_shop_layer.layer = 10
	add_child(_shop_layer)
	_shop = SupplyShop.new()
	_shop.show_note = false
	_shop.deploy_confirmed.connect(func() -> void: _record_event("sent"))
	_shop_layer.add_child(_shop)
	($Player as Node).call("set_input_locked", true)
	await get_tree().process_frame
	await _say("This is the supply sheet. Press + to add an item and - to take it off. The bar at the bottom is how much the rover can carry.", true, Dialogue.SCREEN, _shop.region("list"))
	if _cancelled:
		return
	_step = "shop"
	_objective("Order 1 Oxygen Maker and 2 Solar Panels, then press SEND ROVER", "shop")
	await _wait_event("sent")
	if _cancelled:
		return
	_objective("")
	await Transition.shutter_close(0.6, Color(1.0, 0.82, 0.35))
	if _cancelled:
		return
	_shop_layer.queue_free()
	_shop = null
	Transition.shutter_open(0.7, Color(1.0, 0.82, 0.35))
	var topped := _top_up("Life Support", 1)
	topped = _top_up("Solar Panel", 2) or topped
	await _say("The rover dropped your order outside." + (" I slipped in what you were missing." if topped else ""), false)

func _chapter_build() -> void:
	if _cancelled:
		return
	Field.tutorial = true   # the hotbar shows up from here on
	await _say("That's your hotbar, and the hammer in slot 1 is always yours. It puts machines up and takes them down. Press {interact} to take it out, aim, then press {interact} again to place the Oxygen Maker. Keep some space from the reactor.")
	_do("build_o2", "Take out the hammer  ({interact}), aim, place the Oxygen Maker  ({interact})")
	await _wait_until(func() -> bool: return _module("Life Support") != null)
	if _cancelled:
		return
	await _say("That's a blueprint. Stand inside the ring and it builds itself. Step out and the work stops.", false, _module("Life Support"))
	_do("build_o2_wait", "Stay in the ring until it's built")
	await _wait_until(func() -> bool: return _built("Life Support") > 0)
	if _cancelled:
		return
	await _say("Now a Solar Panel, the same way. If you ever put something in the wrong spot, aim the hammer at it and hold {interact} for three seconds. It comes down and you get it back.")
	_do("build_panel", "Build a Solar Panel")
	await _wait_until(func() -> bool: return _built("Solar Panel") > 0)

func _chapter_wire() -> void:
	if _cancelled:
		return
	await _say("The reactor makes no power on its own. Grab the panel's cable with {interact}, carry it to the reactor and press {interact} to plug it in.", false, _reactor)
	_do("plug_panel", "Plug the Solar Panel into the reactor")
	await _wait_until(func() -> bool: return _reactor.get_connected_solar_count() > 0)
	if _cancelled:
		return
	await _say("The reactor has 50 kilowatts to share. Grab one of its cables and plug it into the Oxygen Maker.", false, _module("Life Support"))
	_do("plug_o2", "Power the Oxygen Maker from the reactor")
	await _wait_until(func() -> bool: var m := _module("Life Support"); return m != null and m.is_powered)

func _chapter_stack() -> void:
	if _cancelled:
		return
	await _say("Panels stack. Every extra panel on the reactor doubles its output. Build your second one and plug it into the reactor too.")
	_do("panel2", "Build the second panel and plug it into the reactor")
	await _wait_until(func() -> bool: return _reactor.get_connected_solar_count() >= 2)
	if _cancelled:
		return
	_objective("")
	await _say("100 kilowatts. Plenty for everything you'll build today.", true)

func _chapter_bars() -> void:
	if _cancelled:
		return
	set_meta("show_hud", true)
	await _say("These bars keep you alive. A running Oxygen Maker fills AIR, a Space Heater fills WARMTH. If either hits zero, you start losing HEALTH.", true, Dialogue.SCREEN, _bars_rect())

func _chapter_repair() -> void:
	if _cancelled:
		return
	await _say("Machines break down, more often each day. Watch this.", true)
	if _cancelled:
		return
	var o2 := _module("Life Support")
	if o2 != null:
		BaseManager.break_module_with_fx(o2)
	await _say("Stand next to it and press {interact} to open your repair kit. Every repair is a quick timing job: hit it right and it's fixed fast.", false, o2)
	_do("repair", "Press {interact} next to the Oxygen Maker, then nail the timing")
	await _wait_until(func() -> bool: var m := _module("Life Support"); return m == null or not m.is_broken)
	if _cancelled:
		return
	_objective("")
	await _say("Good as new. Tip: a machine plugged straight into a panel resists random failures and solar flares. Your journal has more on that.")

func _chapter_storm() -> void:
	if _cancelled:
		return
	await _say("Now a dust storm. You can't stop one. It knocks every cable loose and hurts you.", true)
	if _cancelled:
		return
	($Player as Node).call("set_input_locked", true)
	Hazards.demo("storm")
	await SceneDelay.timer(self, 2.0, false).timeout
	if _cancelled:
		return
	BaseManager.begin_batch()
	for cable in get_tree().get_nodes_in_group("wires"):
		if is_ancestor_of(cable) or cable.get_parent() == get_tree().current_scene:
			cable.disconnect_wire(cable.hand_pos)
	($Player as Node).set("current_wire", null)
	BaseManager.end_batch()
	BaseManager.health = maxf(1.0, BaseManager.health - 25.0)
	await SceneDelay.timer(self, 2.5, false).timeout
	if _cancelled:
		return
	($Player as Node).call("set_input_locked", false)
	await _say("Everything's unplugged. Plug both panels back into the reactor, then power the Oxygen Maker. Air first, always.")
	_do("reconnect", "Reconnect both panels and the Oxygen Maker")
	await _wait_until(func() -> bool:
		var m := _module("Life Support")
		return _reactor.get_connected_solar_count() >= 2 and m != null and m.is_powered)

func _chapter_flare() -> void:
	if _cancelled:
		return
	_objective("")
	await _say("Last hazard: a solar flare. It breaks every machine that's running. A Comms Dish warns you a few seconds early, and unplugged machines are safe.", true)
	await _say("Flare incoming! Unplug the Oxygen Maker before it hits. Grab its cable with {interact}.", false, _module("Life Support"))
	if _cancelled:
		return
	_step = "unplug"
	var left := 10.0
	while left > 0.0 and not _cancelled:
		var m := _module("Life Support")
		if m == null or m.connected_wires.is_empty() or m.has_failure_immunity():
			break
		_objective("Unplug the Oxygen Maker!  %d" % ceili(left))
		await _poll.timeout
		left -= _poll.wait_time
	if _cancelled:
		return
	_objective("")
	($Player as Node).call("set_input_locked", true)
	Hazards.demo("flare")
	await SceneDelay.timer(self, 1.8, false).timeout
	if _cancelled:
		return
	var o2 := _module("Life Support")
	var safe := o2 == null or o2.connected_wires.is_empty() or o2.has_failure_immunity()
	if not safe:
		BaseManager.break_module_with_fx(o2)
	BaseManager.health = maxf(1.0, BaseManager.health - 15.0)
	await SceneDelay.timer(self, 3.0, false).timeout
	if _cancelled:
		return
	($Player as Node).call("set_input_locked", false)
	if safe:
		await _say("Nicely done. Unplugged, it came through untouched. Plug it back in.")
	else:
		await _say("Too slow, so it broke. Fix it, then plug it back in.")
	_do("replug", "Get the Oxygen Maker running again")
	await _wait_until(func() -> bool: var m := _module("Life Support"); return m != null and not m.is_broken and m.is_powered)

func _chapter_medkit() -> void:
	if _cancelled:
		return
	_objective("")
	GameManager.inventory["Med Kit"] = maxi(GameManager.get_item_count("Med Kit"), 1)
	BaseManager.health = minf(BaseManager.health, 60.0)   # a kit does nothing at full health
	await _say("You took some hits, and health never comes back by itself. There's a Med Kit on your hotbar. Pick it with the number keys or the scroll wheel, then press {field_use}. Each one heals 45.", true, Dialogue.SCREEN, _bars_rect())
	_do("medkit", "Pick the Med Kit on your hotbar and use it  ({field_use})")
	var had := GameManager.get_item_count("Med Kit")
	await _wait_until(func() -> bool: return GameManager.get_item_count("Med Kit") < had)

# ------------------------------------------------------------------ exit
## completed=true marks the tutorial done; skipping never does.
func _leave(completed: bool) -> void:
	if _leaving:
		return
	_leaving = true
	if completed:
		_done = true
		SaveFlags.set_flag("tutorial_done")
	cancel_tutorial()
	var dest := MENU_SCENE if SaveManager.tutorial_return == "menu" else GAME_SCENE
	SaveManager.tutorial_return = "game"
	# change_scene ignores calls while another change is still fading in. Skipping in that first moment
	# used to be dropped, with the controls already locked for good.
	while Transition.transitioning:
		await get_tree().process_frame
	Transition.change_scene(dest)

## Called on any exit (skip, finish, pause-menu quit): stop waits and release held inputs.
func cancel_tutorial() -> void:
	if _cancelled:
		return
	_cancelled = true
	_ev.emit("__cancelled__")
	if is_instance_valid(_poll):
		_poll.timeout.emit()
	Dialogue.hide_dialogue()
	Dialogue.avoid_rects = []
	($Player as Node).call("set_input_locked", true)
	var tc := get_tree().root.get_node_or_null("TouchControlsAutoload")
	if tc != null and tc.has_method("_release_all"):
		tc.call("_release_all")

func _exit_tree() -> void:
	cancel_tutorial()
	Hazards.clear()
	BaseManager._batch_depth = 0
	Field.tutorial = false
	Field.reset()
	Field._apply(_saved_field)
	Field._morning = _saved_morning
	Field.sel = 0
	GameManager.inventory = _saved_inventory
	GameManager.pending_delivery = _saved_pending
	GameManager.current_phase = _saved_phase
	GameManager.mass_budget = _saved_mass
	for i in range(BaseManager.active_modules.size() - 1, -1, -1):
		var module: Node = BaseManager.active_modules[i]
		if not is_instance_valid(module) or is_ancestor_of(module):
			BaseManager.active_modules.remove_at(i)
	BaseManager.reset_for_day(GameManager.current_sol)   # no sandbox vitals leak into the run

func _process(_delta: float) -> void:
	if _objective_source != "" and is_instance_valid(_objective_label):
		var t := InputSupport.expand(_objective_source)
		if t != _objective_label.text:
			_objective(_objective_source, _objective_corner)
