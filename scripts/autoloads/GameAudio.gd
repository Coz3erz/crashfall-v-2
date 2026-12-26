# CHANGELOG (2026-11-15): Asset-optional connection SFX, active-machine loop, accelerating oxygen alarm and continuous title/options music.
extends Node

@export_group("Module audio overrides")
@export var plug_sfx: AudioStream
@export var unplug_sfx: AudioStream
@export var machine_loop: AudioStream
@export var oxygen_alarm_loop: AudioStream
@export_group("Title audio")
@export var title_music: AudioStream

const ORIGINAL_TITLE_TRACK := "res://sounds/music/cozy-music-complete-lite/ogg/late-night-study.ogg"
var music: AudioStreamPlayer
var hum: AudioStreamPlayer
## In-game music: the base's own pad and Crashfall Ambience 1, taking turns. It belongs to this autoload, so
## it plays on through day changes, menus, books and the pause screen.
const BASE_TRACK := "res://sounds/music/base_ambience.ogg"
const EXTRA_TRACK := "res://sounds/music/crashfall_ambience_1.mp3"
const GAMEPLAY := ["res://scenes/main scenes/game.tscn", "res://scenes/main scenes/tutorial.tscn"]
var game_music: AudioStreamPlayer
var _tracks: Array = []
var _track := 0
var alarm: AudioStreamPlayer
var _plug: AudioStream
var _unplug: AudioStream
var _flare: AudioStream
var _web_audio_unlocked := false
var _menu_requested := false
var _audio_gate: CanvasLayer

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_web_audio_unlocked = not OS.has_feature("web")
	if not _web_audio_unlocked:
		_make_audio_gate.call_deferred()
	music = _player("Music", -12.0)
	hum = _player("Ambient", -27.0)
	alarm = _player("SFX", -13.0)
	game_music = _player("Music", -8.0)
	game_music.process_mode = Node.PROCESS_MODE_ALWAYS
	game_music.finished.connect(func() -> void:
		if not _tracks.is_empty():
			_track = (_track + 1) % _tracks.size()
			game_music.stream = _tracks[_track]
			game_music.play())
	_plug = plug_sfx if plug_sfx != null else load("res://sounds/sfx/plug.wav")
	_unplug = unplug_sfx if unplug_sfx != null else load("res://sounds/sfx/unplug.wav")
	_flare = load("res://sounds/sfx/solar_flare.wav")
	hum.stream = _loop(machine_loop if machine_loop != null else load("res://sounds/sfx/machine_hum.wav"))
	alarm.stream = _loop(oxygen_alarm_loop if oxygen_alarm_loop != null else load("res://sounds/sfx/oxygen_alarm.wav"))
	if title_music != null:
		music.stream = _loop(title_music)
	elif ResourceLoader.exists(ORIGINAL_TITLE_TRACK):
		music.stream = _loop(load(ORIGINAL_TITLE_TRACK))
	else:
		music.stream = _loop(load("res://sounds/music/menu_fallback.wav"))

func _player(bus_name: String, db: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.bus = bus_name if AudioServer.get_bus_index(bus_name) >= 0 else "Master"
	player.volume_db = db
	add_child(player)
	return player

func _loop(source: AudioStream) -> AudioStream:
	if source == null:
		return null
	var stream := source.duplicate() as AudioStream
	if stream is AudioStreamWAV:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = int(stream.get_length() * stream.mix_rate)
	elif "loop" in stream:
		stream.loop = true
	return stream

func set_menu_music(enabled: bool) -> void:
	_menu_requested = enabled
	if not _web_audio_unlocked:
		return
	if enabled:
		stop_game_music()
	if enabled and not music.playing:
		music.play()
	elif not enabled:
		music.stop()

## Does nothing if it's already playing, so a new day never restarts the song.
func play_game_music(extra: AudioStream = null, db := -8.0) -> void:
	set_menu_music(false)
	if game_music.playing:
		return
	_tracks.clear()
	for s in [load(BASE_TRACK), extra if extra != null else load(EXTRA_TRACK)]:
		var st: AudioStream = s.duplicate()
		if "loop" in st:
			st.loop = false
		_tracks.append(st)
	_track = 0
	game_music.volume_db = db
	game_music.stream = _tracks[0]
	game_music.play()

func stop_game_music() -> void:
	_tracks.clear()
	game_music.stop()

func _one_shot(stream: AudioStream, db: float = -10.0) -> void:
	if stream == null:
		return
	var player := _player("SFX", db)
	player.stream = stream
	player.finished.connect(player.queue_free)
	player.play()

var _sfx_cache: Dictionary = {}
var _sfx_last: Dictionary = {}

## One-shot generated SFX (res://sounds/sfx/gen/<name>.wav) on the SFX bus, throttled per name.
func sfx(name: String, db: float = -6.0, pitch_jitter: float = 0.05, min_gap: float = 0.05) -> void:
	if (name.begins_with("ui_") or name.begins_with("bag_")) and not GameSettings.ui_sounds():
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_sfx_last.get(name, -10.0)) < min_gap:
		return
	_sfx_last[name] = now
	if not _sfx_cache.has(name):
		var path := "res://sounds/sfx/gen/%s.wav" % name
		_sfx_cache[name] = load(path) if ResourceLoader.exists(path) else null
	var st: AudioStream = _sfx_cache[name]
	if st == null:
		return
	var player := _player("SFX", db)
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	player.stream = st
	player.pitch_scale = 1.0 + randf_range(-pitch_jitter, pitch_jitter)
	player.finished.connect(player.queue_free)
	player.play()

## A generated sound set up to loop, for players that live in the world. Null if the file isn't there.
func looped(name: String) -> AudioStream:
	var path := "res://sounds/sfx/gen/%s.wav" % name
	return _loop(load(path)) if ResourceLoader.exists(path) else null

func play_plug() -> void:
	_one_shot(_plug)

func play_unplug() -> void:
	_one_shot(_unplug)

func play_flare(override_stream: AudioStream = null, db: float = -8.0) -> void:
	_one_shot(override_stream if override_stream != null else _flare, db)

func alarm_pitch(oxygen: float) -> float:
	if oxygen >= 15.0:
		return lerpf(1.0, 1.5, clampf((30.0 - oxygen) / 15.0, 0.0, 1.0))
	return lerpf(1.5, 2.0, clampf((15.0 - oxygen) / 10.0, 0.0, 1.0))

func _process(_delta: float) -> void:
	var scene := get_tree().current_scene
	var gameplay := scene != null and scene.scene_file_path in GAMEPLAY
	if scene != null and not gameplay and game_music.playing and scene.scene_file_path != "":
		stop_game_music()
	var active := false
	if gameplay:
		for module in BaseManager.active_modules:
			if is_instance_valid(module) and module.is_powered and not module.is_broken and not module.is_constructing:
				active = true
				break
	if active and not hum.playing:
		hum.play()
	elif not active:
		hum.stop()
	var critical := gameplay and GameManager.current_phase == GameManager.Phase.SURVIVE and BaseManager.oxygen_level < 30.0 and not BaseManager.day_failed_sent
	if critical:
		alarm.pitch_scale = alarm_pitch(BaseManager.oxygen_level)
		if not alarm.playing:
			alarm.play()
	else:
		alarm.stop()

func _make_audio_gate() -> void:
	_audio_gate = CanvasLayer.new()
	_audio_gate.layer = 240
	add_child(_audio_gate)
	var cover := ColorRect.new()
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cover.color = Color(0.01, 0.02, 0.04, 1.0)
	cover.mouse_filter = Control.MOUSE_FILTER_STOP
	_audio_gate.add_child(cover)
	var label := Label.new()
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text = "CRASHFALL\n\nTap, click or press a button to start"
	label.add_theme_font_size_override("font_size", 28)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cover.add_child(label)

func _input(event: InputEvent) -> void:
	if _web_audio_unlocked:
		return
	var gesture: bool = (event is InputEventScreenTouch and event.pressed) or (event is InputEventMouseButton and event.pressed) or (event is InputEventKey and event.pressed and not event.echo) or (event is InputEventJoypadButton and event.pressed)
	if not gesture:
		return
	_web_audio_unlocked = true
	if is_instance_valid(_audio_gate):
		_audio_gate.queue_free()
	set_menu_music(_menu_requested)
	get_viewport().set_input_as_handled()

func _exit_tree() -> void:
	for player in [music, hum, alarm, game_music]:
		if is_instance_valid(player):
			player.stop()
			player.stream = null
