extends Node2D
## Bare-bones briefing: move, plug a panel into the reactor, power the Oxygen Maker.
## Everything else lives in the Encyclopedia. Never saves; restores manager state on exit.
## Story entry (crash choice) continues into Day 1; How to Play replay returns to the menu.

@export var enable_tutorial_dim: bool = true
@export var enable_region_spotlights: bool = true
@export var commander_sprite: Texture2D          ## leave empty to auto-use the captain art
@export var commander_name: String = "COMMANDER"

const GAME_SCENE := "res://scenes/main scenes/game.tscn"
const MENU_SCENE := "res://scenes/main scenes/main_menu.tscn"
const CAPTAIN_FRAMES := "res://sprites/space station tileset/godot/spriteframes/captain.tres"
const HUD_AREA := Rect2(0.0, 0.0, 0.3, 0.3)

signal _ev(kind: String)

var _pending_events: Array[String] = []
var _saved_inventory: Dictionary
var _saved_pending: Dictionary
var _saved_phase: int
var _saved_mass: float
var _speaker_texture: Texture2D
var _objective_label: Label
var _objective_panel: PanelContainer
var _objective_source := ""
var _poll: Timer
var _solar: BaseModule
var _oxygen: BaseModule
var _reactor: BaseModule
var _done := false
var _cancelled := false
var _leaving := false

func _ready() -> void:
	GameAudio.set_menu_music(false)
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
	_place_training_modules()
	_build_objective_panel()
	_build_skip_button()
	EventBus.player_moved.connect(_on_player_moved)
	_run()

# ------------------------------------------------------------------ setup
func _place_training_modules() -> void:
	var rc := _reactor.get_center()
	_solar = _spawn("res://scenes/modules/solar_panel.tscn", rc + Vector2(-330.0, 300.0))
	_oxygen = _spawn("res://scenes/modules/life_support.tscn", rc + Vector2(330.0, 300.0))

func _spawn(path: String, center: Vector2) -> BaseModule:
	var m := (load(path) as PackedScene).instantiate() as BaseModule
	var col := m.get_node_or_null("CollisionShape2D") as CollisionShape2D
	m.position = center - (col.position if col != null else Vector2.ZERO)
	add_child(m)   # finished, ready to wire
	return m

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
	_objective_panel.position = Vector2(16, 16)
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
	var skip := TutorialSkip.new()
	skip.skip_requested.connect(func() -> void: _leave(false))
	add_child(skip)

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
func _objective(text: String) -> void:
	_objective_source = text
	_objective_panel.visible = text != ""
	_objective_label.text = InputSupport.expand(text)
	_objective_panel.reset_size()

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
	Dialogue.show_dialogue(text, anchor, commander_name, _speaker_texture, true)
	Dialogue._set_dim(dim and enable_tutorial_dim, spot if enable_region_spotlights else null)
	while Dialogue._line_visible and not _cancelled:
		await _poll.timeout
	if _cancelled:
		return
	Dialogue._set_dim(false, null)
	($Player as Node).call("set_input_locked", false)

func _frac(r: Rect2) -> Rect2:
	var v := get_viewport().get_visible_rect().size
	return Rect2(r.position * v, r.size * v)

# ------------------------------------------------------------------ the briefing
func _run() -> void:
	await get_tree().process_frame
	await _say("You made it down. I'll keep this quick: three things and you're ready.", true)
	# 1. move
	_objective("Walk around  ({move})")
	await _wait_event("moved")
	if _cancelled:
		return
	# 2. plug the panel into the reactor
	await _say("That's a solar panel. Walk up to it and press {interact} to grab its cable. Carry it to the reactor and press {interact} again to plug it in.", false, _solar)
	_objective("Plug the solar panel into the reactor")
	await _wait_until(func() -> bool: return _reactor.get_connected_solar_count() > 0)
	if _cancelled:
		return
	# 3. manage power: the reactor shares what the panels give it
	await _say("Good. The reactor now has power to share. Grab a cable from the reactor and plug it into the Oxygen Maker.", false, _oxygen)
	_objective("Power the Oxygen Maker")
	await _wait_until(func() -> bool: return is_instance_valid(_oxygen) and _oxygen.is_powered)
	if _cancelled:
		return
	_objective("")
	set_meta("show_hud", true)
	await _say("It's running. Powered machines keep these bars up. If air or warmth hits zero, you start losing health.", true, Dialogue.SCREEN, _frac(HUD_AREA))
	await _say("That's the basics. Heaters, shields, storms and flares are all in the Encyclopedia. Open it from the main menu or the pause menu whenever you like.", true)
	if _cancelled:
		return
	_leave(true)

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
	($Player as Node).call("set_input_locked", true)
	var tc := get_tree().root.get_node_or_null("TouchControlsAutoload")
	if tc != null and tc.has_method("_release_all"):
		tc.call("_release_all")

func _exit_tree() -> void:
	cancel_tutorial()
	Hazards.clear()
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
			_objective_label.text = t
			_objective_panel.reset_size()
