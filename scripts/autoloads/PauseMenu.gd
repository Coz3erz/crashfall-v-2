# CHANGELOG (2026-12-24): Debug builds (editor / debug export) have the dev console unlocked from the start; F2 or ` opens it,
# also on the main menu. Release builds still need the code below.
# CHANGELOG (2026-12-12): Encyclopedia moved to the bench in the base (Journal). Dev console unlocked with the
# code on the pause menu: up up down down left right left right (arrows, WASD or d-pad). Mobile: tap the
# "SIGNAL PAUSED" title 7 times quickly. Then F2 or the DEV CONSOLE button.
# CHANGELOG (2026-11-15): Persistent pause/options owner; frozen gameplay and survival timers; global F11 shortcut.
extends CanvasLayer

const KONAMI := [KEY_UP, KEY_UP, KEY_DOWN, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_LEFT, KEY_RIGHT]
const WASD := {KEY_W: KEY_UP, KEY_S: KEY_DOWN, KEY_A: KEY_LEFT, KEY_D: KEY_RIGHT}
const KONAMI_PAD := [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT,
	JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]
const TAPS_TO_UNLOCK := 7
var _taps := 0
var _last_tap := 0
var dev_unlocked := false
var _code_pos := 0
var _code_pad_pos := 0

var menu: Control
var panel: PanelContainer
var options: Control
var opened := false
var _quitting := false
var _fullscreen_down := false
var _quit_button: Button
var _dev_button: Button
var _dev_panel: Control
var _book: Control
var _menu_tw: Tween
var _center: Control
var _backdrop: ColorRect

## Fade + slide the pause panel instead of popping it. show=false hides it once the tween ends.
func _animate_menu(show: bool, then: Callable = Callable()) -> void:
	if _menu_tw != null and _menu_tw.is_valid():
		_menu_tw.kill()
	_menu_tw = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC)
	if show:
		menu.show()
		_center.position.y = 24.0
		_menu_tw.set_ease(Tween.EASE_OUT)
		_menu_tw.tween_property(menu, "modulate:a", 1.0, 0.22)
		_menu_tw.tween_property(_center, "position:y", 0.0, 0.26)
	else:
		_menu_tw.set_ease(Tween.EASE_IN)
		_menu_tw.tween_property(menu, "modulate:a", 0.0, 0.18)
		_menu_tw.tween_property(_center, "position:y", -24.0, 0.18)
		_menu_tw.chain().tween_callback(menu.hide)
	if then.is_valid():
		_menu_tw.chain().tween_callback(then)

func _ready() -> void:
	layer = 210   # above the Transition fade (200) so a door/scene fade never covers the pause menu
	process_mode = Node.PROCESS_MODE_ALWAYS
	menu = Control.new()
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(menu)
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.005, 0.01, 0.025, 0.86)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu.add_child(backdrop)
	_backdrop = backdrop
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu.add_child(center)
	_center = center
	panel = PanelContainer.new()
	panel.custom_minimum_size = Vector2(340, 0)
	panel.add_theme_stylebox_override("panel", GlassUI.panel())
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	panel.add_child(box)
	var title := Label.new()
	title.text = "SIGNAL PAUSED"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", GameFont.get_font())
	title.add_theme_font_size_override("font_size", 24)
	title.mouse_filter = Control.MOUSE_FILTER_STOP
	title.gui_input.connect(_on_title_input)
	box.add_child(title)
	for item in [["RESUME", resume], ["OPTIONS", open_options], ["SAVE & QUIT", quit_to_menu]]:
		var button := Button.new()
		button.text = item[0]
		button.custom_minimum_size = Vector2(300, 50)
		button.add_theme_font_override("font", GameFont.get_font())
		GlassUI.style_button(button, 20)
		button.pressed.connect(item[1])
		button.mouse_entered.connect(button.grab_focus)
		box.add_child(button)
		_quit_button = button
	_dev_button = Button.new()
	_dev_button.text = "DEV CONSOLE   [F2]"
	_dev_button.custom_minimum_size.y = 46
	_dev_button.add_theme_font_override("font", GameFont.get_font())
	GlassUI.style_button(_dev_button, 18)
	_dev_button.pressed.connect(_open_dev)
	_dev_button.visible = false
	box.add_child(_dev_button)
	dev_unlocked = false   # the code has to be entered again every launch, in the editor too
	menu.hide()

## Cutscenes (day intro card, reveal, death) run on unpausable timers: never pause over them.
func _pause_blocked() -> bool:
	if Transition.transitioning or _quitting:
		return true
	var w := get_tree().current_scene
	if w != null and "is_teleporting" in w and bool(w.is_teleporting):
		return true   # walking through the base door (inside <-> outside): no pausing mid-fade
	return w != null and "day_loop" in w and w.day_loop != null and w.day_loop.cutscene

func _can_debug() -> bool:
	if not dev_unlocked or _pause_blocked():
		return false
	var world := get_tree().current_scene
	if _on_menu():
		return true
	return world != null and world.scene_file_path == "res://scenes/main scenes/game.tscn" and world.day_loop != null \
		and not world.day_loop.ended

func _on_menu() -> bool:
	var s := get_tree().current_scene
	return s != null and s.scene_file_path.get_file() == "main_menu.tscn" and not s._busy and not s._in_options and not is_instance_valid(s._book)

## Konami code, only while the plain pause panel is showing.
func _track_code(event: InputEvent) -> void:
	if not opened or is_instance_valid(_dev_panel) or is_instance_valid(options):
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
		k = WASD.get(k, k)
		if k == KONAMI[_code_pos]:
			_code_pos += 1
		else:
			_code_pos = 1 if k == KONAMI[0] else 0
		if _code_pos >= KONAMI.size():
			_code_pos = 0
			_unlock_dev()
	elif event is InputEventJoypadButton and event.pressed:
		if event.button_index == KONAMI_PAD[_code_pad_pos]:
			_code_pad_pos += 1
		else:
			_code_pad_pos = 1 if event.button_index == KONAMI_PAD[0] else 0
		if _code_pad_pos >= KONAMI_PAD.size():
			_code_pad_pos = 0
			_unlock_dev()

## Mobile / mouse unlock: tap the pause title TAPS_TO_UNLOCK times, each within 0.6 s of the last.
func _on_title_input(event: InputEvent) -> void:
	var tap: bool = (event is InputEventScreenTouch and event.pressed) or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT)
	if not tap:
		return
	var now := Time.get_ticks_msec()
	_taps = _taps + 1 if now - _last_tap < 600 else 1
	_last_tap = now
	if _taps >= 3:
		GameAudio.sfx("ui_move", -14.0, 0.0, 0.0)
	if _taps >= TAPS_TO_UNLOCK:
		_taps = 0
		_unlock_dev()

func _unlock_dev() -> void:
	var first := not dev_unlocked
	dev_unlocked = true
	GameAudio.sfx("secret", -4.0, 0.0, 0.0)
	_dev_button.visible = _can_debug()
	var flash := ColorRect.new()
	flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.color = Color(0.4, 1.0, 0.6, 0.25)
	menu.add_child(flash)
	var tw := flash.create_tween()
	tw.tween_property(flash, "color:a", 0.0, 0.5)
	tw.tween_callback(flash.queue_free)
	if first or _can_debug():
		_open_dev.call_deferred()

func _open_dev() -> void:
	if not _can_debug() or is_instance_valid(_dev_panel):
		return
	panel.hide()
	_backdrop.color.a = 0.5
	_dev_panel = load("res://scripts/ui/DevMenu.gd").new()
	menu.add_child(_dev_panel)

func _close_dev() -> void:
	if _on_menu():
		resume()   # nothing is paused behind it
		return
	_backdrop.color.a = 0.86
	_dev_panel.hide()
	_dev_panel.queue_free()
	_dev_panel = null
	panel.show()
	_dev_button.visible = _can_debug()
	if _dev_button.visible:
		_dev_button.grab_focus()

func _input(event: InputEvent) -> void:
	_track_code(event)
	if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_F2, KEY_QUOTELEFT] and _can_debug():
		if is_instance_valid(_dev_panel):
			resume()
		elif not is_instance_valid(options) and (opened or not get_tree().paused):
			if not opened:
				pause_game()
			_open_dev()
		get_viewport().set_input_as_handled()
		return
	if is_instance_valid(_dev_panel) and (event.is_action_pressed("pause_game") or event.is_action_pressed("ui_cancel")):
		_close_dev()
		get_viewport().set_input_as_handled()
		return
	if is_instance_valid(_dev_panel):
		return   # the console has a text box: P and friends must stay letters
	if opened and _menu_tw != null and _menu_tw.is_running() and event is InputEventKey:
		get_viewport().set_input_as_handled()   # mid-transition: swallow keys
		return
	if not opened and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE and not get_tree().paused:
		var who := get_tree().get_first_node_in_group("player")
		if who != null and who.has_method("cancel_tool") and who.cancel_tool():
			get_viewport().set_input_as_handled()   # Esc puts the hammer / hoe away first; press it again to pause
			return
	if event.is_action_pressed("pause_game") and not event.is_echo():
		if opened:
			if is_instance_valid(_book):
				_book.close()
			elif is_instance_valid(options):
				options._exit_action()
			else:
				resume()
		else:
			var scene := get_tree().current_scene
			if scene != null and scene.scene_file_path.get_file() in ["game.tscn", "tutorial.tscn"] and not _pause_blocked():
				pause_game()
			else:
				return
		get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.keycode == KEY_F11 or event.physical_keycode == KEY_F11:
		if not InputSupport.desktop_window_controls():
			return
		if not _fullscreen_down:
			toggle_fullscreen()
		_fullscreen_down = true
		get_viewport().set_input_as_handled()
		return
	if event.keycode not in [KEY_ESCAPE, KEY_P]:
		return
	if _quitting:
		return
	if opened:
		get_viewport().set_input_as_handled()
		if is_instance_valid(options):
			if event.keycode == KEY_ESCAPE:
				options._exit_action()
		else:
			resume()
		return
	var scene := get_tree().current_scene
	if scene == null or Transition.transitioning:
		return
	if scene.scene_file_path not in ["res://scenes/main scenes/game.tscn", "res://scenes/main scenes/tutorial.tscn"]:
		return
	get_viewport().set_input_as_handled()
	pause_game()

## Android/mouse BACK: never quits. In a run it pauses; elsewhere it acts like ESC.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if GameManager.current_phase == GameManager.Phase.SURVIVE and not opened:
			pause_game()
		else:
			var ev := InputEventAction.new()
			ev.action = &"ui_cancel"
			ev.pressed = true
			Input.parse_input_event(ev)

func pause_game() -> void:
	if opened or _pause_blocked():
		return
	opened = true
	_code_pos = 0
	_code_pad_pos = 0
	_taps = 0
	if _dev_button != null:
		_dev_button.visible = _can_debug()
	SaveManager.flush_checkpoint()   # pausing is the most common "about to quit" moment
	# Only a real run saves; the tutorial just leaves.
	_quit_button.text = "SAVE & QUIT" if SaveManager.can_write() else "QUIT TO MENU"
	menu.modulate.a = 0.0
	_animate_menu(true)
	GameAudio.sfx("ui_slide", -10.0)
	get_tree().paused = true
	panel.get_child(0).get_child(1).grab_focus()

func resume() -> void:
	if is_instance_valid(_dev_panel):
		# Leave straight from the console: fade it out with the menu, never flash the pause panel.
		var dp := _dev_panel
		_dev_panel = null
		dp.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var restore := func() -> void:
			if is_instance_valid(dp):
				dp.queue_free()
			panel.show()
			_backdrop.color.a = 0.86
		if menu.visible and not _quitting:
			opened = false
			GameAudio.sfx("ui_back", -10.0)
			_animate_menu(false, func() -> void:
				restore.call()
				if not opened:
					get_tree().paused = false)
			return
		restore.call()
	if is_instance_valid(_book):
		_book.queue_free()
	_book = null
	if is_instance_valid(options):
		options.queue_free()
	options = null
	opened = false
	if menu.visible and not _quitting:
		GameAudio.sfx("ui_back", -10.0)
		_animate_menu(false, func() -> void:
			if not opened:
				get_tree().paused = false)
	else:
		if _menu_tw != null and _menu_tw.is_valid():
			_menu_tw.kill()
		menu.hide()
		get_tree().paused = false

func open_options() -> void:
	if not opened or is_instance_valid(options):
		return
	options = load("res://scenes/main scenes/options.tscn").instantiate()
	options.process_mode = Node.PROCESS_MODE_ALWAYS
	options.set_meta("embedded_options", true)
	options.tree_exited.connect(_options_closed)
	GameAudio.sfx("ui_select", -10.0)
	var o := options
	_animate_menu(false, func() -> void:
		if is_instance_valid(o) and not o.is_inside_tree() and opened:
			add_child(o))

func _options_closed() -> void:
	if not is_inside_tree():
		return
	var tree := get_tree()
	if tree == null:
		return
	options = null
	if opened and not _quitting:
		if is_instance_valid(menu):
			_animate_menu(true)
			panel.get_child(0).get_child(2).grab_focus()
		tree.paused = true
func quit_to_menu() -> void:
	if _quitting:
		return
	_quitting = true
	var scene := get_tree().current_scene
	if scene != null and scene.has_method("cancel_tutorial"):
		scene.cancel_tutorial()          # tutorial: stop waits, release touch holds; never checkpoint
	else:
		SaveManager.flush_checkpoint()   # before hazards/phase are torn down
	if is_instance_valid(_book):
		_book.queue_free()
	resume()
	Dialogue.hide_dialogue()
	Hazards.clear()
	GameManager.current_phase = GameManager.Phase.INTRO
	await Transition.change_scene("res://scenes/main scenes/main_menu.tscn", 0.5)
	_quitting = false

func toggle_fullscreen() -> void:
	if not InputSupport.desktop_window_controls():
		return
	var fullscreen := DisplayServer.window_get_mode() in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
	var mode := "Windowed" if fullscreen else "Fullscreen"
	GameSettings.settings["window_mode"] = mode
	GameSettings._apply_display()
	GameSettings.save_settings()

func _process(_delta: float) -> void:
	if not InputSupport.desktop_window_controls():
		return
	# Polling fallback survives any scene/custom UI consuming the original key event.
	var down := Input.is_physical_key_pressed(KEY_F11) or Input.is_key_pressed(KEY_F11)
	if down and not _fullscreen_down:
		toggle_fullscreen()
	_fullscreen_down = down
