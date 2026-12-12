extends Node

signal quality_changed

const SAVE_PATH := "user://settings.cfg"

var dirty: bool = false

var default_settings: Dictionary = {
	# graphics
	"particles": true,
	"particle_density": 100,       # % of each emitter's authored amount
	"glow": true,
	"shadows": true,               # dynamic Light2D shadows
	"shadow_quality": "Soft",      # Soft = PCF13, Fast = PCF5, Hard = unfiltered
	"post_fx": true,               # vignette / danger tint overlay
	"vignette": 30,
	"film_grain": false,
	"scanlines": false,
	"low_detail": false,
	"graphics_quality": "Normal",  # High / Normal / Low (Low = cheap pixel fire, no glow/particles)
	"mobile_quality": "Auto",
	"msaa": "Off",
	# display
	"resolution": "1280x720",
	"vsync": true,
	"max_fps": 0,
	"background_fps": 30,          # cap while the window is unfocused (0 = no cap)
	"window_mode": "Windowed",
	"brightness": 100,
	"contrast": 100,
	"saturation": 100,
	"show_fps": false,
	# audio
	"master_volume": 100,
	"sfx_volume": 100,
	"music_volume": 100,
	"ambient_volume": 100,
	"ui_sounds": true,
	"mute_unfocused": false,
	# gameplay / accessibility
	"screen_shake": 100,           # % intensity (old saves stored a bool)
	"camera_smoothing": true,
	"text_speed": "Normal",
	"reduce_flashing": false,
	"hud_scale": 100,
	"hud_opacity": 100,
	"auto_pause": true,
}

var settings: Dictionary = {}
var _default_input_map: Dictionary = {}

var _brightness_layer: CanvasLayer
var _brightness_rect: ColorRect
var _brightness_mat: ShaderMaterial

const BRIGHTNESS_SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float brightness = 1.0;
uniform float contrast = 1.0;
uniform float saturation = 1.0;

void fragment() {
	vec4 col = texture(screen_tex, SCREEN_UV);
	vec3 adj = col.rgb * brightness;
	if (brightness > 1.0) {
		adj += vec3((brightness - 1.0) * 0.12);
	}
	adj = (adj - 0.5) * contrast + 0.5;
	float l = dot(adj, vec3(0.299, 0.587, 0.114));
	adj = mix(vec3(l), adj, saturation);
	COLOR = vec4(clamp(adj, 0.0, 1.0), col.a);
}
"""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_audio_buses()
	_cache_default_inputs()
	_setup_brightness_overlay()
	settings = default_settings.duplicate(true)
	load_settings()
	load_player_input_map()
	apply_settings()
	get_tree().node_added.connect(_on_node_added)
	get_tree().tree_changed.connect(invalidate_group_cache)

func _ensure_audio_buses() -> void:
	for bus_name in ["SFX", "Music", "Ambient"]:
		if AudioServer.get_bus_index(bus_name) < 0:
			var idx := AudioServer.bus_count
			AudioServer.add_bus(idx)
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "SFX" if bus_name == "Ambient" else "Master")

func _setup_brightness_overlay() -> void:
	_brightness_layer = CanvasLayer.new()
	_brightness_layer.layer = 120
	add_child(_brightness_layer)

	_brightness_rect = ColorRect.new()
	_brightness_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_brightness_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = BRIGHTNESS_SHADER
	_brightness_mat = ShaderMaterial.new()
	_brightness_mat.shader = sh
	_brightness_rect.material = _brightness_mat
	_brightness_layer.add_child(_brightness_rect)

func _cache_default_inputs() -> void:
	for action in InputMap.get_actions():
		var act_str := str(action)
		if act_str.begins_with("ui_") and act_str not in ["ui_left", "ui_right", "ui_up", "ui_down"]:
			continue
		_default_input_map[act_str] = InputMap.action_get_events(action).duplicate()

func _on_node_added(node: Node) -> void:
	if node is AudioStreamPlayer or node is AudioStreamPlayer2D or node is AudioStreamPlayer3D:
		var p: Node = node
		if p.bus == &"Master":
			var nm := p.name.to_lower()
			if nm.contains("music") or nm.contains("ambient") or nm.contains("audio_player"):
				p.bus = &"Music"
			else:
				p.bus = &"SFX"
	if node is Camera2D:
		_apply_camera.call_deferred(node)
	if node is CPUParticles2D or node is GPUParticles2D or node is WorldEnvironment or node is Light2D:
		# Factories often assign material/environment/emission AFTER add_child().
		_apply_visual_node.call_deferred(node)

func apply_settings() -> void:
	_apply_audio()
	_apply_display()
	_apply_graphics_and_gameplay()

func _apply_audio() -> void:
	_set_bus_percent("Master", float(settings.get("master_volume", 100)))
	_set_bus_percent("SFX", float(settings.get("sfx_volume", 100)))
	_set_bus_percent("Music", float(settings.get("music_volume", 100)))
	_set_bus_percent("Ambient", float(settings.get("ambient_volume", 100)))
	if _unfocused and bool(settings.get("mute_unfocused", false)):
		AudioServer.set_bus_mute(0, true)

# - focus handling: background fps cap, mute and auto-pause when alt-tabbed -
var _unfocused := false

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_unfocused = true
		var bg := int(settings.get("background_fps", 30))
		if bg > 0:
			Engine.max_fps = bg
		_apply_audio()
		if bool(settings.get("auto_pause", true)):
			var pm := get_node_or_null("/root/PauseMenu")
			var scene := get_tree().current_scene
			if pm != null and scene != null and scene.scene_file_path.get_file() in ["game.tscn", "tutorial.tscn"] \
					and not pm.opened and not get_tree().paused and pm.has_method("pause_game"):
				pm.pause_game()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_unfocused = false
		Engine.max_fps = maxi(0, int(settings.get("max_fps", 0)))
		_apply_audio()

func shake_scale() -> float:
	var v: Variant = settings.get("screen_shake", 100)
	if v is bool:
		return 1.0 if v else 0.0
	return clampf(float(v) / 100.0, 0.0, 1.5)

func shadows_enabled() -> bool:
	return bool(settings.get("shadows", true)) and not reduced_detail() and not mobile_quality()

func post_fx_enabled() -> bool:
	return bool(settings.get("post_fx", true)) and not reduced_detail() and not mobile_quality()

func reduce_flashing() -> bool:
	return bool(settings.get("reduce_flashing", false))

func ui_sounds() -> bool:
	return bool(settings.get("ui_sounds", true))

func text_cps() -> float:
	match str(settings.get("text_speed", "Normal")):
		"Slow": return 18.0
		"Fast": return 60.0
		"Instant": return 0.0
	return 30.0

func _set_bus_percent(bus_name: String, pct: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx == -1:
		return
	var clamped := clampf(pct, 0.0, 100.0)
	AudioServer.set_bus_mute(idx, clamped <= 0.5)
	if clamped > 0.5:
		AudioServer.set_bus_volume_db(idx, linear_to_db(clamped / 100.0))

func _apply_display() -> void:
	var b_val: float = clampf(float(settings.get("brightness", 100)) / 100.0, 0.15, 2.0)
	var c_val: float = clampf(float(settings.get("contrast", 100)) / 100.0, 0.5, 1.5)
	var s_val: float = clampf(float(settings.get("saturation", 100)) / 100.0, 0.0, 1.5)
	if _brightness_mat != null:
		_brightness_mat.set_shader_parameter("brightness", b_val)
		_brightness_mat.set_shader_parameter("contrast", c_val)
		_brightness_mat.set_shader_parameter("saturation", s_val)
		_brightness_rect.visible = not ultra_enabled() and not (is_equal_approx(b_val, 1.0) and is_equal_approx(c_val, 1.0) and is_equal_approx(s_val, 1.0))
	var fps := get_node_or_null("/root/Fps")
	if fps != null:
		fps.visible = bool(settings.get("show_fps", false))
	var dlg := get_node_or_null("/root/Dialogue")
	if dlg != null and "characters_per_second" in dlg:
		dlg.characters_per_second = text_cps()

	# The ONLY owner of frame pacing. Quality and device checks never change this.
	Engine.max_fps = maxi(0, int(settings.get("max_fps", 0)))
	var vsync_on: bool = bool(settings.get("vsync", true))
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync_on else DisplayServer.VSYNC_DISABLED)
	if InputSupport.desktop_window_controls():
		var w_mode: String = str(settings.get("window_mode", "Windowed"))
		var fullscreen := w_mode in ["Fullscreen", "Borderless"]
		var target_mode := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != target_mode:
			DisplayServer.window_set_mode(target_mode)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, w_mode == "Borderless")
		var res := str(settings.get("resolution", "1280x720"))
		if fullscreen:
			_applied_res = ""
		elif res != _applied_res and DisplayServer.get_name() != "headless":
			_applied_res = res
			var parts := res.split("x")
			if parts.size() == 2:
				var want := Vector2i(int(parts[0]), int(parts[1]))
				var screen := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
				if screen.size.x > 0:
					want = want.min(screen.size)
					DisplayServer.window_set_size(want)
					DisplayServer.window_set_position(screen.position + (screen.size - want) / 2)

	var msaa_str: String = "Off" if reduced_detail() else str(settings.get("msaa", "Off"))
	var vp := get_viewport()
	if vp != null:
		match msaa_str:
			"2x": vp.msaa_2d = Viewport.MSAA_2X
			"4x": vp.msaa_2d = Viewport.MSAA_4X
			"8x": vp.msaa_2d = Viewport.MSAA_8X
			_: vp.msaa_2d = Viewport.MSAA_DISABLED

var _applied_res := ""
var _quality_key: Array = []
var _group_cache: Dictionary = {}
var _hdr_preference := false

## Engine-side optimisations (cached group lookups, reused query shapes) are always on now.
func baseline_enabled() -> bool:
	return true

## Ultra mode was removed; kept as a stub so older call sites stay valid.
func ultra_enabled() -> bool:
	return false

func graphics_quality() -> String:
	var q := str(settings.get("graphics_quality", "Normal"))
	return q if q in ["High", "Normal", "Low"] else "Normal"

func reduced_detail() -> bool:
	return graphics_quality() == "Low" or bool(settings.get("low_detail", false))

func mobile_quality() -> bool:
	var preference: Variant = settings.get("mobile_quality", "Auto")
	# Accept boolean values from code/integration tools as well as the Options selector.
	if preference is bool:
		return preference or InputSupport.is_mobile_device()
	match str(preference):
		"On": return true
		"Off": return false
	return InputSupport.is_mobile_device()

func particles_enabled() -> bool:
	return bool(settings.get("particles", true)) and not reduced_detail()

func glow_enabled() -> bool:
	return bool(settings.get("glow", true)) and not reduced_detail()

func particle_scale() -> float:
	var d := clampf(float(settings.get("particle_density", 100)) / 100.0, 0.1, 1.0)
	return d * (0.25 if mobile_quality() else 1.0)

func set_hdr_preference(enabled: bool) -> void:
	_hdr_preference = enabled and RenderingServer.get_current_rendering_method() != "gl_compatibility"
	get_viewport().use_hdr_2d = _hdr_preference and not reduced_detail()

func invalidate_group_cache() -> void:
	_group_cache.clear()

func group_nodes(group: StringName) -> Array[Node]:
	if not baseline_enabled():
		return get_tree().get_nodes_in_group(group)
	if not _group_cache.has(group):
		_group_cache[group] = get_tree().get_nodes_in_group(group)
	return _group_cache[group]

func _apply_graphics_and_gameplay() -> void:
	var key: Array = [reduced_detail(), graphics_quality(), particles_enabled(), glow_enabled(), mobile_quality(),
		particle_scale(), shadows_enabled(), str(settings.get("shadow_quality", "Soft")), post_fx_enabled(),
		int(settings.get("vignette", 30)), bool(settings.get("film_grain", false)), bool(settings.get("scanlines", false)),
		reduce_flashing(), bool(settings.get("camera_smoothing", true)), int(settings.get("hud_scale", 100)), int(settings.get("hud_opacity", 100))]
	if key == _quality_key:
		return # Audio/brightness/FPS edits do not traverse the scene tree.
	_quality_key = key
	invalidate_group_cache()
	get_viewport().use_hdr_2d = _hdr_preference and not reduced_detail()
	_apply_recursive(get_tree().root)
	quality_changed.emit()

func _apply_recursive(node: Node) -> void:
	if not is_instance_valid(node) or not node.is_inside_tree():
		return
	_apply_visual_node(node)
	for child in node.get_children():
		_apply_recursive(child)

func _apply_visual_node(node: Node) -> void:
	if not is_instance_valid(node) or not node.is_inside_tree():
		return
	if node is CPUParticles2D or node is GPUParticles2D:
		_apply_particle(node, particles_enabled())
	elif node is WorldEnvironment:
		var env := (node as WorldEnvironment).environment
		if env == null:
			return
		# Keep the original resource intact: disabling then enabling is lossless.
		if not env.has_meta("crashfall_defaults"):
			var original := {}
			for prop in ["glow_enabled", "ssao_enabled", "ssil_enabled", "sdfgi_enabled", "fog_enabled", "volumetric_fog_enabled", "adjustment_enabled", "tonemap_mode"]:
				original[prop] = env.get(prop)
			env.set_meta("crashfall_defaults", original)
		var defaults: Dictionary = env.get_meta("crashfall_defaults")
		for prop in defaults:
			if prop == "glow_enabled":
				env.set(prop, defaults[prop] and glow_enabled())
			elif ultra_enabled():
				env.set(prop, Environment.TONE_MAPPER_LINEAR if prop == "tonemap_mode" else false)
			else:
				env.set(prop, defaults[prop])
	elif node is Light2D:
		var light := node as Light2D
		if not light.has_meta("quality_shadow"):
			light.set_meta("quality_shadow", light.shadow_enabled)
		light.shadow_enabled = bool(light.get_meta("quality_shadow")) and shadows_enabled()
		if light.shadow_enabled:
			match str(settings.get("shadow_quality", "Soft")):
				"Hard": light.shadow_filter = Light2D.SHADOW_FILTER_NONE
				"Fast": light.shadow_filter = Light2D.SHADOW_FILTER_PCF5
				_: light.shadow_filter = Light2D.SHADOW_FILTER_PCF13
	elif node is Camera2D:
		_apply_camera(node)

func _apply_camera(node: Node) -> void:
	if not is_instance_valid(node) or not (node is Camera2D):
		return
	var cam := node as Camera2D
	if not cam.has_meta("quality_smoothing"):
		cam.set_meta("quality_smoothing", cam.position_smoothing_enabled)
	cam.position_smoothing_enabled = bool(cam.get_meta("quality_smoothing")) and bool(settings.get("camera_smoothing", true))

func reset_settings_to_default() -> void:
	settings = default_settings.duplicate(true)
	apply_settings()
	dirty = false

func reset_inputs_to_default() -> void:
	InputSupport.invalidate_labels()
	for act_str in _default_input_map.keys():
		if InputMap.has_action(act_str):
			InputMap.action_erase_events(act_str)
			for ev in _default_input_map[act_str]:
				InputMap.action_add_event(act_str, ev)
	dirty = false

func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	if cfg.has_section_key("settings", "baseline_optimizations"):
		cfg.erase_section_key("settings", "baseline_optimizations")
	for k in settings.keys():
		cfg.set_value("settings", k, settings[k])
	cfg.save(SAVE_PATH)
	dirty = false

func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK:
		return
	if cfg.has_section("settings"):
		for k in default_settings.keys():
			if cfg.has_section_key("settings", k):
				settings[k] = cfg.get_value("settings", k, default_settings[k])
		if cfg.has_section_key("settings", "graphics_tier_initialized"):
			settings["graphics_tier_initialized"] = cfg.get_value("settings", "graphics_tier_initialized")
	# migrate: screen shake used to be a bool, shadow quality used other names
	if settings.get("screen_shake") is bool:
		settings["screen_shake"] = 100 if settings["screen_shake"] else 0
	if str(settings.get("shadow_quality", "Soft")) not in ["Soft", "Fast", "Hard"]:
		settings["shadow_quality"] = "Soft"
	dirty = false

func save_player_input_map() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SAVE_PATH)
	if cfg.has_section("inputs"):
		cfg.erase_section("inputs")
	for action in InputMap.get_actions():
		var act_str := str(action)
		if act_str.begins_with("ui_") and act_str not in ["ui_left", "ui_right", "ui_up", "ui_down"]:
			continue
		var serialized: Array = []
		for ev in InputMap.action_get_events(action):
			serialized.append(var_to_str(ev))
		cfg.set_value("inputs", act_str, serialized)
	cfg.save(SAVE_PATH)

func load_player_input_map() -> void:
	InputSupport.invalidate_labels()
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) != OK or not cfg.has_section("inputs"):
		return
	for act_str in cfg.get_section_keys("inputs"):
		if not InputMap.has_action(act_str):
			InputMap.add_action(act_str)
		InputMap.action_erase_events(act_str)
		var arr: Array = cfg.get_value("inputs", act_str, [])
		for s in arr:
			var ev = str_to_var(str(s))
			if ev is InputEvent:
				InputMap.action_add_event(act_str, ev)

func _apply_particle(particle: Node, enabled: bool) -> void:
	if not particle.has_meta("quality_amount"):
		particle.set_meta("quality_amount", particle.amount)
	var count := maxi(1, int(float(particle.get_meta("quality_amount")) * particle_scale()))
	if particle.amount != count:
		particle.amount = count
	if not enabled:
		if not particle.has_meta("settings_emitting"):
			particle.set_meta("settings_emitting", particle.emitting)
			particle.set_meta("settings_visible", particle.visible)
			particle.set_meta("settings_process_mode", particle.process_mode)
		particle.visible = false
		particle.emitting = false
		particle.process_mode = Node.PROCESS_MODE_DISABLED
	elif particle.has_meta("settings_emitting"):
		particle.visible = bool(particle.get_meta("settings_visible"))
		particle.process_mode = int(particle.get_meta("settings_process_mode"))
		# Never replay an old one-shot burst when quality is restored.
		particle.emitting = bool(particle.get_meta("settings_emitting")) and not particle.one_shot
		for key in ["settings_emitting", "settings_visible", "settings_process_mode"]:
			particle.remove_meta(key)
