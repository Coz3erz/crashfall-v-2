# CHANGELOG (2026-12-09): Pixel-art DayCard (sunrise over the base, tally board, steel banners), generated stings.
# CHANGELOG (2026-11-16): Banner skip support. Any input (space/enter/esc/click/tap
# /any gamepad button) after a 0.4s arming delay skips the current cinematic banner.
extends CanvasLayer
class_name DayLoop

const TAGLINES := [
	"Build the base and get the power on.",
	"Machines fail more often today.",
	"Conditions are worsening. Hazards strike more often.",
	"Halfway there. Don't let anything slip.",
	"Hazards hit harder now. Stay sharp.",
	"Almost there. Keep everything running.",
	"Last day. Hold on until the rescue team lands."
]
const AMBER := Color(1.0, 0.82, 0.35)
const CYAN := Color(0.4, 0.9, 1.0)
const RED := Color(1.0, 0.35, 0.3)
const MUTED := Color(0.65, 0.72, 0.82)

var win_scene: String = ""

var sfx_card_slam: AudioStream
var sfx_type: AudioStream
var sfx_card_out: AudioStream
var sfx_timer_start: AudioStream
var sfx_volume_db: float = -4.0
static var debug_mode: bool = false
var _cover: ColorRect
var _intro_card: Control
var time_left: float = 0.0
var running: bool = false
var ended: bool = false
var _leaving := false

# ── SKIP
var _banner_active := false
var _banner_armed_msec := 0
var _skip_banner_requested := false
@export var show_skip_hint: bool = true

var font
var panel: PanelContainer
var day_lbl: Label
## True while a non-interactive sequence plays (day intro, reveal, death). PauseMenu refuses to open.
var cutscene := false
var _entered := false   ## timer panel finished its entrance tween; HUD scale/opacity apply from then on
var dev_lbl: Label
var save_icon: SaveIcon

## Tiny pixel floppy disk next to the day counter: pops in, spins its shutter, fades out on every save.
class SaveIcon extends Control:
	var t := 99.0
	func _init() -> void:
		custom_minimum_size = Vector2(20, 20)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
	func play() -> void:
		t = 0.0
	func _process(d: float) -> void:
		if t < 2.0:
			t += d
			queue_redraw()
	func _draw() -> void:
		if t >= 2.0:
			return
		var a := clampf(t / 0.15, 0.0, 1.0) * clampf((2.0 - t) / 0.5, 0.0, 1.0)
		var s := 2.0
		var bob := -s if fmod(t, 0.4) < 0.2 and t < 1.2 else 0.0
		var o := Vector2(2, 2 + bob)
		var body := Color(0.45, 0.85, 1.0, a)
		draw_rect(Rect2(o, Vector2(8, 8) * s), Color(0.047, 0.055, 0.094, a))
		draw_rect(Rect2(o + Vector2(1, 1) * s, Vector2(6, 6) * s), body)
		var sh := int(t * 8.0) % 2   # shutter slides while writing
		draw_rect(Rect2(o + Vector2(2 + sh, 1) * s, Vector2(3, 2) * s), Color(0.85, 0.92, 1.0, a))
		draw_rect(Rect2(o + Vector2(2, 5) * s, Vector2(4, 2) * s), Color(0.106, 0.114, 0.169, a))
var time_lbl: Label
var bar: ProgressBar
var kit_lbl: Label
var _t: float = 0.0
var _shown_kits := -1
var _shown_secs := -1

func _ready() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_PAUSABLE
	font = GameFont.get_font()
	_cover = ColorRect.new()
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cover.color = Color.BLACK
	_cover.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_cover)
	time_left = GameManager.day_length
	_build_panel()
	GameManager.day_failed.connect(_on_failed)

func _exit_tree() -> void:
	if GameManager.day_failed.is_connected(_on_failed):
		GameManager.day_failed.disconnect(_on_failed)
	_leaving = true
	for child in get_children():
		if child is Timer:
			child.stop()
			child.timeout.emit()

# ── SKIP: input handler fires before any UI / player input
func _input(event: InputEvent) -> void:
	if not _banner_active or _skip_banner_requested or _leaving:
		return
	if Time.get_ticks_msec() < _banner_armed_msec:
		return
	var do_skip := false
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE, KEY_ENTER, KEY_KP_ENTER, KEY_ESCAPE, KEY_E:
				do_skip = true
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		do_skip = true
	elif event is InputEventScreenTouch and event.pressed:
		do_skip = true
	elif event is InputEventJoypadButton and event.pressed:
		do_skip = true
	if do_skip:
		_skip_banner_requested = true
		get_viewport().set_input_as_handled()

# ── SKIP: public method for external triggers (kept for extensibility)
func request_skip_banner() -> void:
	if _banner_active and Time.get_ticks_msec() >= _banner_armed_msec:
		_skip_banner_requested = true

func _lbl(size: int, col: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0.047, 0.055, 0.094, 0.95))
	l.add_theme_constant_override("shadow_offset_x", maxi(2, size / 8))
	l.add_theme_constant_override("shadow_offset_y", maxi(2, size / 8))
	l.add_theme_constant_override("shadow_outline_size", 0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _build_panel() -> void:
	panel = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.offset_top = 16
	panel.offset_right = -16
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.106, 0.114, 0.169, 0.94)
	sb.border_color = Color(0.047, 0.055, 0.094)
	sb.set_border_width_all(4)
	sb.border_width_right = 8
	sb.set_corner_radius_all(0)
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 1
	sb.shadow_offset = Vector2(4, 4)
	sb.anti_aliasing = false
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", sb)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	panel.add_child(vb)
	day_lbl = _lbl(16, AMBER)
	day_lbl.text = ("ENDLESS  DAY %d" % GameManager.shown_day()) if GameManager.endless else "DAY %d / %d" % [GameManager.current_sol, GameManager.total_days]
	day_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var day_row := HBoxContainer.new()
	day_row.alignment = BoxContainer.ALIGNMENT_END
	day_row.add_theme_constant_override("separation", 10)
	day_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dev_lbl = _lbl(12, Color(0.45, 1.0, 0.55))
	dev_lbl.text = "TEST RUN, NOT SAVED  [F2]" if TestMode.active else "DEV CONSOLE  [F2]"
	dev_lbl.visible = PauseMenu.dev_unlocked
	day_row.add_child(dev_lbl)
	save_icon = SaveIcon.new()
	day_row.add_child(save_icon)
	if not SaveManager.saved_toast.is_connected(save_icon.play):
		SaveManager.saved_toast.connect(save_icon.play)
	day_row.add_child(day_lbl)
	vb.add_child(day_row)
	time_lbl = _lbl(32, Color(1.0, 0.95, 0.84))
	time_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vb.add_child(time_lbl)
	bar = ProgressBar.new()
	bar.custom_minimum_size = Vector2(168, 8)
	bar.show_percentage = false
	bar.max_value = 100.0
	bar.value = 100.0
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.047, 0.055, 0.094)
	bg.anti_aliasing = false
	var fill := StyleBoxFlat.new()
	fill.bg_color = AMBER
	fill.border_color = Color(1.0, 0.95, 0.7)
	fill.border_width_top = 4
	fill.anti_aliasing = false
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	vb.add_child(bar)
	kit_lbl = _lbl(16, Color(1.0, 0.55, 0.6))
	kit_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	kit_lbl.visible = false
	vb.add_child(kit_lbl)
	if debug_mode:
		var dbg := _lbl(16, Color(0.6, 1.0, 0.6))
		dbg.text = "DEBUG  [N] SKIP DAY"
		dbg.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		vb.add_child(dbg)
	panel.visible = false
	add_child(panel)

const GEN := "res://sounds/sfx/gen/"
static var _gen_cache: Dictionary = {}

static func gen_sfx(name: String) -> AudioStream:
	if not _gen_cache.has(name):
		var path := GEN + name + ".wav"
		_gen_cache[name] = load(path) if ResourceLoader.exists(path) else null
	return _gen_cache[name]

## One card. solid = the DAY N intro (stays up until reveal()); sting picks the music hit:
## "" none, "clear" day cleared, "rescue" the rescue lander scene, "klaxon" survival alarm.
func _card(title: String, sub: String, col: Color, hold: float, solid: bool, dismiss: bool = false, sting: String = "") -> void:
	# ── SKIP: arm flag for this card
	_banner_active = true
	_banner_armed_msec = Time.get_ticks_msec() + 400
	_skip_banner_requested = false

	var card := DayCard.new()
	card.mode = "dawn" if solid else ("rescue" if sting == "rescue" else "banner")
	card.title = title
	card.sub = sub
	card.col = col
	card.day = GameManager.shown_day()
	card.total = 0 if GameManager.endless else maxi(GameManager.total_days, 1)
	card.show_hint = show_skip_hint
	card.hint_text = "TAP TO SKIP" if InputSupport.has_touch() else "PRESS ANY KEY TO SKIP"
	var build_t := card.build_time()
	card.duration = build_t + hold
	card.typed_char.connect(func() -> void: _play(sfx_type, randf_range(0.95, 1.08), -8.0))
	card.stamped.connect(func() -> void: _play(sfx_card_slam if sfx_card_slam != null else gen_sfx("banner_hit"), 1.0, -2.0))
	card.scratched.connect(func() -> void: _play(gen_sfx("scratch"), randf_range(0.95, 1.05), -1.0))
	add_child(card)
	match card.mode:
		"dawn":
			_play(gen_sfx("sting_dawn"), 1.0, -3.0)
		"rescue":
			_play(gen_sfx("sting_rescue"), 1.0, -2.0)
	if sting == "clear":
		_play(gen_sfx("sting_clear"), 1.0, -3.0)
	elif sting == "klaxon":
		_play(gen_sfx("klaxon"), 1.0, -6.0)

	# ── SKIP: interruptible wait loop
	var _wait_elapsed := 0.0
	while _wait_elapsed < build_t + hold and not _skip_banner_requested and not _leaving:
		await get_tree().process_frame
		_wait_elapsed += get_process_delta_time()
	if _leaving:
		_banner_active = false
		return

	if solid:
		_intro_card = card
		_banner_active = false
		if _skip_banner_requested:
			return   # keep the card; play_intro will close the blast doors over it
		if get_node_or_null("/root/Transition") == null:
			var out := create_tween()
			out.tween_property(card, "exit_k", 1.0, 0.5)
			await out.finished
		return

	if dismiss:
		_play(sfx_card_out if sfx_card_out != null else gen_sfx("card_out"), 1.0, -4.0)
		var ex := create_tween()
		ex.tween_property(card, "exit_k", 1.0, 0.18 if _skip_banner_requested else 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		await ex.finished
		if _leaving:
			_banner_active = false
			return
		card.queue_free()

	_banner_active = false

func banner(title: String, sub: String, col: Color, hold: float = 2.0, sting: String = "") -> void:
	await _card(title, sub, col, hold, false, true, sting)
	if _leaving:
		return

func survive_sub() -> String:
	return "Keep air, heat and power running until sunrise"

func play_intro() -> void:
	cutscene = true
	var trans := get_node_or_null("/root/Transition")
	if trans != null:
		if trans.overlay.modulate.a > 0.0:
			trans.fade_from_black(0.35)
		if trans.shutter_progress > 0.0:
			trans.shutter_open(0.7)
	var day := GameManager.current_sol
	var tag: String = TAGLINES[clampi(day - 1, 0, TAGLINES.size() - 1)]
	if GameManager.endless:
		tag = "Endless. " + (" + ".join(GameManager.forecast) if not GameManager.forecast.is_empty() else "No one is coming.")
	await _card("DAY %d" % GameManager.shown_day(day), tag, CYAN, 2.4, true)
	if _leaving:
		return
	if trans != null:
		await trans.shutter_close(0.55)
		if _leaving:
			return

## Test runs: no day card, straight into the day.
func skip_intro() -> void:
	_cover.queue_free()
	cutscene = false

func reveal() -> void:
	await _reveal_inner()
	cutscene = false

func _reveal_inner() -> void:
	var trans := get_node_or_null("/root/Transition")
	if trans != null and trans.shutter_progress > 0.99:
		if is_instance_valid(_intro_card):
			_intro_card.queue_free()
		_cover.queue_free()
		await get_tree().process_frame
		if _leaving:
			return
		await trans.shutter_open(0.85)
		if _leaving:
			return
		return
	await SceneDelay.timer(self, 0.5, false).timeout
	if _leaving:
		return
	var tw := create_tween()
	tw.tween_property(_cover, "modulate:a", 0.0, 0.9)
	await tw.finished
	if _leaving:
		return
	_cover.queue_free()
	if is_instance_valid(_intro_card):
		_intro_card.queue_free()

var timer_starts := 0   ## diagnostics: must be exactly 1 per day

func start_timer() -> void:
	timer_starts += 1
	_play(sfx_timer_start if sfx_timer_start != null else gen_sfx("timer_start"), 1.0, -6.0)
	running = true
	panel.visible = true
	panel.modulate = Color(2.2, 2.2, 2.2, 0.0)
	await get_tree().process_frame
	if _leaving:
		return
	panel.pivot_offset = Vector2(panel.size.x, 0.0)
	panel.scale = Vector2(0.7, 0.7)
	var tw := create_tween().set_parallel(true)
	var sc: float = Polish.hud_scale()
	tw.tween_property(panel, "scale", Vector2(sc, sc), 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(panel, "modulate", Color(1, 1, 1, Polish.hud_opacity()), 0.5)
	tw.chain().tween_callback(func() -> void: _entered = true)

func _process(delta: float) -> void:
	if panel != null and panel.visible and not (is_instance_valid(_intro_card)):
		var sc: float = Polish.hud_scale()
		if _entered:
			panel.pivot_offset = Vector2(panel.size.x, 0.0)
			panel.scale = Vector2(sc, sc)
			panel.modulate.a = Polish.hud_opacity()
	if dev_lbl != null:
		dev_lbl.visible = PauseMenu.dev_unlocked
	if _leaving:
		return
	_t += delta
	if not is_instance_valid(kit_lbl) or not is_instance_valid(time_lbl) or not is_instance_valid(bar):
		return
	# Only touch Controls when the shown value changes (text/theme writes re-layout).
	var kits := GameManager.get_item_count(_kit().id)
	if kits != _shown_kits:
		_shown_kits = kits
		kit_lbl.visible = kits > 0
		if kits > 0:
			kit_lbl.text = "MED KITS %d  [H] USE" % kits
	if not running or ended:
		return
	if not Hazards.dev_freeze_clock:
		time_left = maxf(0.0, time_left - delta)
	var secs := int(ceil(time_left))
	if secs != _shown_secs:
		_shown_secs = secs
		time_lbl.text = "%02d:%02d" % [floori(secs / 60.0), secs % 60]
	bar.value = time_left / maxf(GameManager.day_length, 1.0) * 100.0
	if time_left <= 30.0:
		var p := 0.5 + 0.5 * sin(_t * 8.0)
		time_lbl.add_theme_color_override("font_color", Color.WHITE.lerp(RED, 0.5 + 0.5 * p))
	elif _shown_secs > 30 and time_lbl.has_theme_color_override("font_color"):
		time_lbl.remove_theme_color_override("font_color")
	if time_left <= 0.0:
		_end_day()

func _unhandled_input(event: InputEvent) -> void:
	if debug_mode and running and not ended and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_N:
		_end_day()
		return
	if ended or GameManager.current_phase != GameManager.Phase.SURVIVE:
		return
	if event.is_action_pressed("use_medkit") and not event.is_echo():
		if GameManager.get_item_count(_kit().id) <= 0:
			return
		if BaseManager.health >= 99.0:
			_popup("You are already healthy!", MUTED)
			return
		GameManager.remove_from_inventory(_kit().id)
		if int(GameManager.equipped_loadout.get(_kit().id, 0)) > GameManager.get_item_count(_kit().id):
			GameManager.equipped_loadout[_kit().id] = GameManager.get_item_count(_kit().id)   # spent kits never come back
		var heal := _kit().effect_value + (15.0 if Journal.lesson("medic") else 0.0)
		BaseManager.health = minf(100.0, BaseManager.health + heal)
		SaveManager.request_checkpoint("medkit")
		_popup("+%d health" % int(heal), Color(1.0, 0.5, 0.55))

## The carried healing item (effect_type "heal") from the shop data.
func _kit() -> ShopItem:
	return ShopCatalog.first_of("heal")

func _popup(msg: String, col: Color) -> void:
	var l := _lbl(26, col)
	l.text = msg
	l.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	l.grow_horizontal = Control.GROW_DIRECTION_BOTH
	l.position.y = 140
	add_child(l)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(l, "position:y", 100.0, 1.0).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.6).set_delay(0.6)
	tw.chain().tween_callback(l.queue_free)

func _end_day() -> void:
	if ended:
		return
	ended = true
	running = false
	GameManager.current_phase = GameManager.Phase.DEBRIEF
	var day := GameManager.current_sol
	var trans := get_node_or_null("/root/Transition")
	if day >= GameManager.total_days and not GameManager.endless:
		SaveManager.end_run()   # run complete: nothing left to continue (even if quit mid-card)
		if not TestMode.active:
			GameManager.unlock_endless()
		# ...except Endless: leave a day-8 endless checkpoint so "Continue" keeps this survivor going.
		var f0 := get_node_or_null("/root/Field")
		if f0 != null:
			f0.on_night()
		GameManager.endless = true
		SaveManager.armed = true
		SaveManager.save_day_start({}, day + 1)
		SaveManager.armed = false
		GameManager.endless = false
		await _card("RESCUE TEAM LANDED", "You held the base for all %d days" % day, AMBER, 3.2, false, false, "rescue")
		if _leaving:
			return
		GameManager.restart_all()
		var path := win_scene
		if path == "" or not ResourceLoader.exists(path):
			path = "res://scenes/main scenes/cutscene.tscn"
		if trans != null:
			await trans.change_scene(path, 1.2)
			if _leaving:
				return
		else:
			get_tree().change_scene_to_file(path)
		return
	var field := get_node_or_null("/root/Field")
	if field != null:
		field.on_night()   # crops grow, brews keep; becomes tomorrow's morning state
	if GameManager.endless:
		GameManager.record_endless(day + 1)
	SaveManager.save_day_start({}, day + 1)   # single authoritative next-day checkpoint, written before the card
	await _card("DAY %d CLEAR" % GameManager.shown_day(day), "Nice work! Tomorrow is harder." if not GameManager.endless else "Still alone. Still alive.", CYAN, 2.4, false, false, "clear")
	if _leaving:
		return
	GameManager.advance_day()
	await _reload()
	if _leaving:
		return

func _on_failed(reason: String) -> void:
	if ended:
		return
	ended = true
	running = false
	# Equipped gear the player still owns; checkpointed before anything resets.
	var loadout := {}   # retry = same morning; the last rover order is pre-ticked in the shop instead
	Journal.trigger("death")
	Journal.stat("deaths")
	SaveManager.save_day_start(loadout)   # retry checkpoint first, so quitting mid-sequence is safe
	GameManager.current_phase = GameManager.Phase.DEBRIEF
	Hazards.clear()
	for p in get_tree().get_nodes_in_group("player"):
		if p.has_method("set_input_locked"):
			p.set_input_locked(true)
	await _death_sequence(reason)
	if _leaving:
		return
	GameManager.restart_day(loadout)
	await Transition.change_scene(get_tree().current_scene.scene_file_path, 0.5)
	if _leaving:
		return

func _death_shake(v: float, cam: Camera2D) -> void:
	if is_instance_valid(cam):
		var sv := v * GameSettings.shake_scale()
		cam.offset = Vector2(randf_range(-sv, sv), randf_range(-sv, sv))

## Visor cracks: jagged lines radiating from an impact point, plus a few rings. Pure _draw, no assets.
class GlassCracks extends Control:
	## Visor shatter: a crushed impact pit, jagged spokes (dark core + bright edge),
	## ring fractures between the spokes, and loose shards that drop out of the frame.
	var spokes: Array = []   # [PackedVector2Array, width]
	var rings: Array = []    # [PackedVector2Array]
	var shards: Array = []   # {poly, vel, rot, spin, delay}
	var pit: PackedVector2Array
	var c := Vector2.ZERO
	var k := 0.0             # 0..1 reveal
	var fall := 0.0
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _jag(r: RandomNumberGenerator, a: Vector2, b: Vector2, n: int) -> PackedVector2Array:
		var out := PackedVector2Array([a])
		var nrm := (b - a).orthogonal().normalized()
		for i in range(1, n):
			var t := float(i) / n
			out.append(a.lerp(b, t) + nrm * r.randf_range(-1.0, 1.0) * (b - a).length() * 0.05)
		out.append(b)
		return out
	func build(sz: Vector2) -> void:
		var r := RandomNumberGenerator.new()
		r.randomize()
		c = Vector2(sz.x * r.randf_range(0.38, 0.62), sz.y * r.randf_range(0.35, 0.58))
		# impact pit: a small crushed star polygon
		pit = PackedVector2Array()
		for i in 14:
			var rad := r.randf_range(10.0, 22.0) if i % 2 == 0 else r.randf_range(4.0, 9.0)
			pit.append(c + Vector2.from_angle(TAU * i / 14.0) * rad)
		var n := r.randi_range(11, 15)
		var angs: Array = []
		var reach := sz.length()
		for i in n:
			var ang := TAU * float(i) / n + r.randf_range(-0.2, 0.2)
			angs.append(ang)
			var pts := PackedVector2Array([c])
			var p := c
			var run := 0.0
			var dir := ang
			while run < reach * r.randf_range(0.45, 0.8):
				dir = ang + r.randf_range(-0.12, 0.12)
				var step := r.randf_range(28.0, 70.0)
				p += Vector2.from_angle(dir) * step
				run += step
				pts.append(p)
				if r.randf() < 0.18:
					var q := p + Vector2.from_angle(dir + r.randf_range(-0.9, 0.9)) * r.randf_range(25.0, 70.0)
					spokes.append([_jag(r, p, q, 3), 1.0])
			spokes.append([pts, 3.0 if i % 3 == 0 else 2.0])
		for ring: float in [38.0, 90.0, 170.0, 280.0]:
			for i in n:
				if r.randf() > 0.75:
					continue
				var a0: float = angs[i]
				var a1: float = angs[(i + 1) % n] + (TAU if i == n - 1 else 0.0)
				var p0 := c + Vector2.from_angle(a0) * ring * r.randf_range(0.85, 1.15)
				var p1 := c + Vector2.from_angle(a1) * ring * r.randf_range(0.85, 1.15)
				rings.append(_jag(r, p0, p1, 3))
				# the wedge between the first rings can come loose
				if ring <= 90.0 and r.randf() < 0.45:
					var inner := ring * 0.55
					var poly := PackedVector2Array([
						c + Vector2.from_angle(a0) * inner, p0, p1, c + Vector2.from_angle(a1) * inner])
					shards.append({"poly": poly, "vel": Vector2(r.randf_range(-40, 40), r.randf_range(-60, 0)),
						"rot": 0.0, "spin": r.randf_range(-2.0, 2.0), "delay": r.randf_range(0.25, 1.1), "off": Vector2.ZERO})
	func _process(delta: float) -> void:
		if k < 1.0 or shards.is_empty():
			return
		fall += delta
		for sh in shards:
			if fall < sh["delay"]:
				continue
			sh["vel"] += Vector2(0, 900.0) * delta
			sh["off"] += sh["vel"] * delta
			sh["rot"] += sh["spin"] * delta
		queue_redraw()
	func _part(pts: PackedVector2Array) -> PackedVector2Array:
		var m := maxi(2, int(ceil(pts.size() * k)))
		return pts.slice(0, mini(m, pts.size()))
	func _draw() -> void:
		var dark := Color(0.05, 0.07, 0.1, 0.95)
		var edge := Color(0.88, 0.94, 1.0, 0.95)
		var glow := Color(0.6, 0.75, 1.0, 0.25)
		for l in spokes:
			var sub := _part(l[0])
			draw_polyline(sub, glow, l[1] + 4.0)
			draw_polyline(sub, dark, l[1] + 1.0)
			draw_polyline(_shift(sub, Vector2(-1, -1)), edge, maxf(1.0, l[1] - 1.0))
		if k > 0.5:
			var rk := clampf((k - 0.5) * 2.0, 0.0, 1.0)
			for rp in rings:
				draw_polyline(rp, Color(dark, dark.a * rk), 2.0)
				draw_polyline(_shift(rp, Vector2(-1, -1)), Color(edge, 0.8 * rk), 1.0)
		for sh in shards:
			if fall < sh["delay"]:
				continue
			var poly: PackedVector2Array = sh["poly"]
			var mid := (poly[0] + poly[2]) * 0.5
			var xf := Transform2D(sh["rot"], mid + sh["off"]) * Transform2D(0.0, -mid)
			var moved := xf * poly
			draw_colored_polygon(poly, Color(0, 0, 0, 1))   # the hole it leaves behind
			draw_colored_polygon(moved, Color(0.55, 0.68, 0.85, 0.35))
			var outline := moved.duplicate()
			outline.append(moved[0])
			draw_polyline(outline, edge, 1.0)
		draw_colored_polygon(pit, Color(0.92, 0.96, 1.0, 0.9 * k))
		var pr := pit.duplicate()
		pr.append(pit[0])
		draw_polyline(pr, dark, 2.0)
	func _shift(pts: PackedVector2Array, o: Vector2) -> PackedVector2Array:
		var out := PackedVector2Array()
		for p in pts:
			out.append(p + o)
		return out

func _death_sequence(reason: String) -> void:
	cutscene = true
	Journal.died = true
	if PauseMenu.opened:
		PauseMenu.resume()
	var layer_fx := CanvasLayer.new()
	layer_fx.layer = 95
	layer_fx.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(layer_fx)
	# 1. sudden black. no fade.
	var black := ColorRect.new()
	black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	black.color = Color(0, 0, 0, 1)
	black.mouse_filter = Control.MOUSE_FILTER_STOP
	layer_fx.add_child(black)
	# 2. visor cracks over the black
	var cracks := GlassCracks.new()
	cracks.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer_fx.add_child(cracks)
	cracks.build(get_viewport().get_visible_rect().size)
	var flash := ColorRect.new()
	flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	flash.color = Color(1, 1, 1, 0.8)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer_fx.add_child(flash)
	# 3. centred terminal log
	var term := Label.new()
	term.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	term.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	term.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	term.add_theme_font_override("font", font)
	term.add_theme_font_size_override("font_size", 18)
	term.add_theme_color_override("font_color", Color(0.55, 1.0, 0.6))
	term.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 1))
	term.add_theme_constant_override("shadow_offset_x", 2)
	term.add_theme_constant_override("shadow_offset_y", 2)
	term.visible_characters = 0
	var tip := "new notes in the journal. read them at the bench." if Journal.has_news() \
		else "check the journal on the bench to learn what hit you."
	term.text = "> SUIT TELEMETRY ....... NO RESPONSE\n> VISOR INTEGRITY ...... 0%%\n> VITALS ............... FLATLINE\n> CAUSE: %s\n\nASTRONAUT DECEASED - SOL %d\n\n> rewinding to the morning of day %d_\n\n%s" % [
		reason.to_upper(), GameManager.shown_day(), GameManager.shown_day(), tip]
	layer_fx.add_child(term)
	var snd := AudioStreamPlayer.new()
	snd.stream = gen_sfx("glass_shatter")
	snd.volume_db = 0.0
	if AudioServer.get_bus_index("SFX") != -1:
		snd.bus = &"SFX"
	layer_fx.add_child(snd)
	snd.play()
	var cam := get_viewport().get_camera_2d()
	if is_instance_valid(cam):
		cam.offset = Vector2.ZERO
	var tw := create_tween()
	tw.tween_property(flash, "color:a", 0.0, 0.12)
	tw.parallel().tween_property(cracks, "k", 1.0, 0.22).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_method(func(_v: float) -> void: cracks.queue_redraw(), 0.0, 1.0, 0.22)
	tw.tween_interval(0.5)
	tw.tween_callback(func() -> void: _play(gen_sfx("sting_fail"), 1.0, -8.0))
	var n := term.get_total_character_count()
	tw.tween_method(func(v: float) -> void:
		var prev := term.visible_characters
		term.visible_characters = int(v)
		if int(v) > prev and int(v) % 3 == 0:
			_play(sfx_type, randf_range(0.95, 1.1), -14.0), 0.0, float(n), n * 0.028)
	tw.parallel().tween_property(cracks, "modulate:a", 0.35, 1.5)
	tw.tween_callback(Journal.present)
	tw.tween_interval(2.4)
	await tw.finished
	if _leaving:
		return

func _reload(col: Color = CYAN) -> void:
	var trans := get_node_or_null("/root/Transition")
	if trans != null:
		await trans.shutter_close(0.7, col)
		if _leaving:
			return
	await Transition.change_scene(get_tree().current_scene.scene_file_path, 0.5)
	if _leaving:
		return

func _play(stream: AudioStream, pitch: float = 1.0, extra_db: float = 0.0) -> void:
	if stream == null:
		return
	var pl := AudioStreamPlayer.new()
	pl.bus = &"SFX"
	pl.stream = stream
	pl.pitch_scale = pitch
	pl.volume_db = sfx_volume_db + extra_db
	if AudioServer.get_bus_index("SFX") != -1:
		pl.bus = &"SFX"
	add_child(pl)
	pl.finished.connect(pl.queue_free)
	pl.play()
