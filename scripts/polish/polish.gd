extends Node
## POLISH - drop-in visual layer for the Game scene (autoload).
## Adds: bloom, ambient lighting + shadows, module glow, dust/spark particles,
## CRT/vignette post FX, themed shop UI (cutscene font), survival HUD, alerts.
## It only READS existing game state. It never edits game scripts or the cutscene.

const GAME_SCENE := "game.tscn"
## Name of the Game-node property that holds your shop CanvasLayer. If it's missing/renamed,
## Polish falls back to auto-detecting any other CanvasLayer under the Game node.
const SHOP_PROPERTY := "shop_layer"
## Buttons whose text contains one of these words get the "primary" pulse.
## (Or tag any node yourself:  node.set_meta("polish_primary", true) )
## To exclude any node + its children from Polish:  node.set_meta("no_polish", true)
const PRIMARY_WORDS := ["CONFIRM", "DEPLOY", "LAUNCH", "START", "BEGIN", "PLAY"]
const GLOW := 1.12   # HDR multiplier for glowing things (1.0 = no bloom from them)

const C_BG      := Color(0.04, 0.06, 0.09, 0.96)
const C_PANEL   := Color(0.06, 0.09, 0.13, 0.92)
const C_EDGE    := Color(0.20, 0.75, 0.95, 0.85)
const C_GREEN   := Color(0.40, 1.00, 0.55)
const C_CYAN    := Color(0.30, 0.85, 1.00)
const C_AMBER   := Color(1.00, 0.85, 0.30)
const C_RED     := Color(1.00, 0.25, 0.20)

var font: Font
var mono: Font
var ui_theme: Theme
var soft_tex: GradientTexture2D
var ring_tex: GradientTexture2D

var _scene: Node = null
var _installed := false
var _game: Node2D
var _t := 0.0

# lighting
var _modulate: CanvasModulate
var _player_light: PointLight2D
var _reactor_light: PointLight2D
var _module_lights: Dictionary = {}   # module -> PointLight2D
var _dust: CPUParticles2D
var _sparks: CPUParticles2D

# shop
var _shop_seen: CanvasLayer = null
var _shop_labels: Dictionary = {}   # Label -> [last_text, base_modulate]
var _card_idx := 0
var _fx_layer: CanvasLayer
var _fx_dust: CPUParticles2D
var _fx_bokeh: CPUParticles2D
var _fx_embers: CPUParticles2D
var _fx_size := Vector2.ZERO

# hud
var _hud: CanvasLayer
var _bars: Dictionary = {}
var _alert_box: VBoxContainer
var _crit_label: Label
var _crit_flash: ColorRect
var _crit_time := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	font = GameFont.get_font()
	mono = GameFont.get_font()
	soft_tex = _radial_tex(256, 0.0)
	ring_tex = _radial_tex(64, 0.0)
	ui_theme = _build_theme()
	get_tree().node_added.connect(_on_node_added)
	GameSettings.quality_changed.connect(_apply_quality)

func _process(delta: float) -> void:
	_t += delta
	var cs := get_tree().current_scene
	if cs != _scene:
		_scene = cs
		_installed = false
		_teardown()
		if cs != null and cs.scene_file_path.get_file() in [GAME_SCENE, "tutorial.tscn"]:
			_install(cs)
	if not _installed or get_tree().paused:
		return
	_update_depth()
	_update_lighting(delta)
	_update_particles()
	_update_shop(delta)
	_update_hud(delta)

## Depth sort against the astronaut: every standing world object (machines, reactor, breaker pole,
## workbench) draws behind the player when its base is above the player's feet, in front otherwise.
## Objects can't overlap each other, so sorting only against the player is enough and keeps the
## absolute z of overlays (meteors, prompts, build rings) untouched.
func _update_depth() -> void:
	var pl := _game.get_node_or_null("Player") as Node2D
	if pl == null:
		return
	var feet := pl.global_position.y + 28.0
	for m in get_tree().get_nodes_in_group("modules"):
		if m is BaseModule and is_instance_valid(m):
			var mm := m as BaseModule
			mm.z_as_relative = false
			mm.z_index = 1 if mm.get_footprint().end.y - 12.0 < feet else 3
	for b in get_tree().get_nodes_in_group("breaker"):
		(b as Node2D).z_as_relative = false
		(b as Node2D).z_index = 1 if (b as Node2D).global_position.y + 40.0 < feet else 3
	for b in get_tree().get_nodes_in_group("journal_bench"):
		(b as Node2D).z_as_relative = false
		(b as Node2D).z_index = 1 if (b as Node2D).global_position.y + 116.0 < feet else 3

func _teardown() -> void:
	# The root viewport outlives scenes. Reset before another scene draws.
	GameSettings.set_hdr_preference(false)
	_post_rect = null
	_post_mat = null
	_module_lights.clear()
	_shop_labels.clear()
	_shop_seen = null
	_bars.clear()
	_crit_time = 0.0

# - install -
func _install(game: Node) -> void:
	_game = game as Node2D
	_installed = true
	_setup_environment()
	_setup_lighting()
	_setup_particles()
	_setup_post_fx()
	_setup_hud()
	_apply_quality()
	# connect signals once per install
	if not EventBus.module_broken.is_connected(_on_module_broken):
		EventBus.module_broken.connect(_on_module_broken)
	if not EventBus.game_over.is_connected(_on_game_over):
		EventBus.game_over.connect(_on_game_over)
	for n in _game.get_children():
		_style_existing(n)

func _style_existing(n: Node) -> void:
	if n is Line2D:
		_bloom_wire(n)

func _on_node_added(n: Node) -> void:
	if not _installed or not is_instance_valid(_game) or not _game.is_ancestor_of(n):
		return
	if n is Control and is_instance_valid(_shop_seen) and _shop_seen.is_ancestor_of(n):
		_decorate_control.call_deferred(n)
		return
	if n is ProgressBar:
		if not (n.get_parent() is Container):   # module repair/build bars only (HUD bars are themed already)
			(n as ProgressBar).theme = ui_theme
	elif n is Line2D:
		_bloom_wire.call_deferred(n)

func _bloom_wire(l: Line2D) -> void:
	if not is_instance_valid(l):
		return
	# real wire (opaque colour) gets an HDR boost so bloom picks it up; shadow line is left alone
	if l.default_color.a > 0.9 and l.width >= 8.0:
		l.modulate = Color(GLOW, GLOW, GLOW, 1.0)

# - environment/bloom -
func _setup_environment() -> void:
	GameSettings.set_hdr_preference(true)
	var we := _game.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if we == null:
		we = WorldEnvironment.new()
		we.name = "WorldEnvironment"
		_game.add_child(we)
	var env := we.environment.duplicate() as Environment if we.environment != null else Environment.new()
	# duplicate() also copies metadata from the scene's previous environment.
	# Snapshot the configured Polish defaults, not that resource's older profile.
	if env.has_meta("crashfall_defaults"):
		env.remove_meta("crashfall_defaults")
	we.environment = env
	env.background_mode = Environment.BG_CANVAS      # required for 2D glow
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR   # keep your original colours
	env.glow_enabled = true
	env.glow_intensity = 0.4
	env.glow_strength = 0.6
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.15
	env.glow_hdr_scale = 0.9
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	for i in range(7):
		env.set_glow_level(i, 1.0 if i in [1, 2, 4] else 0.55)
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.12
	GameSettings._apply_visual_node(we)

# - lighting -
func _setup_lighting() -> void:
	_modulate = CanvasModulate.new()
	_modulate.name = "AmbientDark"
	_modulate.color = Color(0.42, 0.46, 0.58)   # a touch brighter so flat floor pieces don't fall into black
	_game.add_child(_modulate)

	# soft blob shadow under the player (fake contact shadow)
	var player := _game.get_node_or_null("Player") as Node2D
	if player != null:
		var blob := Sprite2D.new()
		blob.name = "BlobShadow"
		blob.texture = soft_tex
		blob.modulate = Color(0, 0, 0, 0.55)
		blob.scale = Vector2(0.28, 0.12)
		blob.position = Vector2(0, 30)
		blob.show_behind_parent = true
		player.add_child(blob)

		_player_light = _make_light(Color(0.75, 0.92, 1.0), 1.25, 3.2, true)
		_player_light.name = "PlayerTorch"
		_player_light.position = Vector2(0, -6)
		player.add_child(_player_light)

	var reactor := _game.get_node_or_null("Reactor") as Node2D
	if reactor != null:
		_reactor_light = _make_light(Color(0.2, 0.85, 1.0), 1.3, 4.2, false)
		_reactor_light.name = "ReactorGlow"
		_reactor_light.position = Vector2(64, 64)
		reactor.add_child(_reactor_light)
		_add_occluder_from_body(reactor)

	_build_wall_occluders_and_lamps()

func _make_light(col: Color, energy: float, scl: float, shadows: bool) -> PointLight2D:
	var l := PointLight2D.new()
	l.texture = soft_tex
	l.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	l.texture_scale = scl * 1.25   # wider + softer so pools blend into each other
	l.color = col
	l.energy = energy
	l.shadow_enabled = shadows
	if shadows:
		l.shadow_filter = Light2D.SHADOW_FILTER_PCF13
		l.shadow_filter_smooth = 10.0
		l.shadow_color = Color(0, 0, 0, 0.35)
	return l

func _add_occluder_from_body(body: Node2D) -> void:
	var cs := body.get_node_or_null("CollisionShape2D") as CollisionShape2D
	if cs == null or not (cs.shape is RectangleShape2D):
		return
	var sz := (cs.shape as RectangleShape2D).size
	var h := sz * 0.5
	var occ := LightOccluder2D.new()
	var poly := OccluderPolygon2D.new()
	poly.polygon = PackedVector2Array([
		cs.position + Vector2(-h.x, -h.y), cs.position + Vector2(h.x, -h.y),
		cs.position + Vector2(h.x, h.y), cs.position + Vector2(-h.x, h.y)])
	occ.occluder = poly
	body.add_child(occ)

const WALL_OCCLUDERS := false   ## top-down walls casting shadows made hard light cut-offs along wall edges

func _build_wall_occluders_and_lamps() -> void:
	var tm := _game.get_node_or_null("spacestation") as TileMapLayer
	if tm == null or tm.tile_set == null:
		return
	var cells := tm.get_used_cells()
	var solid := {}
	var floor_cells: Array[Vector2i] = []
	for c in cells:
		var td := tm.get_cell_tile_data(c)
		if td != null and td.get_collision_polygons_count(0) > 0:
			solid[c] = true
		else:
			floor_cells.append(c)
	var half := Vector2(tm.tile_set.tile_size) * 0.5
	var made := 0
	for c in solid.keys():
		var edge := false
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if not solid.has(c + d):
				edge = true
				break
		if not WALL_OCCLUDERS or not edge or made > 700:
			continue
		var occ := LightOccluder2D.new()
		var poly := OccluderPolygon2D.new()
		var p := tm.map_to_local(c)
		poly.polygon = PackedVector2Array([
			p + Vector2(-half.x, -half.y), p + Vector2(half.x, -half.y),
			p + Vector2(half.x, half.y), p + Vector2(-half.x, half.y)])
		occ.occluder = poly
		tm.add_child(occ)
		made += 1
	# ceiling lamps on a sparse grid over walkable floor
	var lamps := 0
	for c in floor_cells:
		if lamps >= 9:
			break
		if c.x % 7 == 0 and c.y % 6 == 0:
			var lamp := _make_light(Color(0.62, 0.80, 1.0), 0.85, 3.6, false)   # ceiling light: no hard floor shadows
			lamp.position = tm.map_to_local(c)
			tm.add_child(lamp)
			lamps += 1

func _update_lighting(delta: float) -> void:
	# keep every module glowing in its own colour, reacting to power / broken state
	for m in BaseManager.active_modules:
		if not is_instance_valid(m):
			continue
		if not _module_lights.has(m):
			var vis := m.get_node_or_null("Visual") as ColorRect
			if vis == null:
				continue
			var l := _make_light(ModuleArt.light_color(m.module_name), 0.0, 2.4, false)
			l.position = vis.position + vis.size * 0.5
			m.add_child(l)
			_module_lights[m] = l
			# Modules sit flat on the floor in this top-down view: a box occluder made them throw hard
			# square shadows / light cut-offs across the floor, so they no longer block light.
		var light: PointLight2D = _module_lights[m]
		var vis2 := m.get_node_or_null("Visual") as ColorRect
		if vis2 == null:
			continue
		if m.is_broken:
			var pulse := 0.5 + 0.5 * sin(_t * 10.0)
			light.color = light.color.lerp(Color(1.0, 0.2, 0.12), delta * 6.0)
			light.energy = 0.45 + (0.25 if GameSettings.settings.get("reduce_flashing", false) else 0.6) * pulse
			vis2.modulate = Color(1.0 + 0.3 * pulse, 1.0, 1.0)
		elif m.is_powered or (m.module_name == "Reactor" and not BaseManager.outage):
			light.color = light.color.lerp(ModuleArt.light_color(m.module_name), delta * 4.0)
			light.energy = lerpf(light.energy, 0.85 + 0.06 * sin(_t * 1.7 + m.get_instance_id() % 7), delta * 3.0)
			vis2.modulate = Color(GLOW, GLOW, GLOW)
		else:
			light.energy = lerpf(light.energy, 0.12, delta * 4.0)
			vis2.modulate = Color(1, 1, 1)
	if _reactor_light != null and is_instance_valid(_reactor_light):
		var e := clampf(BaseManager.reactor_energy / 100.0, 0.0, 1.0)
		_reactor_light.energy = 0.08 if BaseManager.outage else (0.4 + 1.1 * e) * (0.94 + 0.06 * sin(_t * 5.0))
	if _player_light != null:
		_player_light.energy = 1.15 + 0.06 * sin(_t * 2.3)
	# critical ambient: tint the whole base red when a system is nearly dead
	var danger := _danger_level()
	var target := Color(0.36, 0.40, 0.52).lerp(Color(0.46, 0.22, 0.24), danger)
	_modulate.color = _modulate.color.lerp(target, delta * 3.0)

func _danger_level() -> float:
	var worst := minf(BaseManager.oxygen_level, BaseManager.temp_level)
	return clampf(1.0 - worst / 30.0, 0.0, 1.0) if GameManager.current_phase == GameManager.Phase.SURVIVE else 0.0

# - particles -
## Ambient particles live on their own CanvasLayer (screen space), so the dark
## ambient tint can't swallow them and they always read clearly.
func _emitter(amount: int, life: float, add_mat: Material) -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.texture = ring_tex
	p.material = add_mat
	p.amount = amount
	p.lifetime = life
	p.preprocess = life
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = Vector2(960, 540)
	p.gravity = Vector2.ZERO
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.25, Color(1, 1, 1, 1))
	g.add_point(0.75, Color(1, 1, 1, 1))
	p.color_ramp = g
	return p

func _world_motes(parent: Node, pts: PackedVector2Array, amount: int, life: float, vmin: float, vmax: float, col: Color, smin: float, smax: float, mat: Material) -> CPUParticles2D:
	var e := CPUParticles2D.new()
	e.texture = ring_tex
	e.material = mat
	e.amount = amount
	e.lifetime = life
	e.preprocess = life
	e.local_coords = true                       # they move WITH the station, not with the screen
	e.emission_shape = CPUParticles2D.EMISSION_SHAPE_POINTS
	e.emission_points = pts
	e.direction = Vector2(0, -1)
	e.spread = 180.0
	e.gravity = Vector2.ZERO
	e.initial_velocity_min = vmin
	e.initial_velocity_max = vmax
	e.scale_amount_min = smin
	e.scale_amount_max = smax
	e.color = col
	e.z_index = 6
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.25, Color(1, 1, 1, 1))
	g.add_point(0.75, Color(1, 1, 1, 1))
	e.color_ramp = g
	parent.add_child(e)
	return e

func _setup_particles() -> void:
	var add_mat := CanvasItemMaterial.new()
	add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD

	# 1) dust motes: only spawn over the station floor and drift a tiny bit,
	#    so they sit in the rooms like real floating dust
	var tm := _game.get_node_or_null("spacestation") as TileMapLayer
	if tm != null and tm.tile_set != null:
		var rng := RandomNumberGenerator.new()
		rng.seed = 11
		var tsz := Vector2(tm.tile_set.tile_size)
		var floor_pts := PackedVector2Array()
		for c in tm.get_used_cells():
			var td := tm.get_cell_tile_data(c)
			if td != null and td.get_collision_polygons_count(0) == 0:
				floor_pts.append(tm.map_to_local(c) + Vector2(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5)) * tsz)
		if floor_pts.size() > 0:
			var step := maxi(1, floor_pts.size() / 600)
			var pts := PackedVector2Array()
			for i in range(0, floor_pts.size(), step):
				pts.append(floor_pts[i])
			_fx_dust = _world_motes(tm, pts, 220, 9.0, 3.0, 10.0, Color(2.2, 2.8, 3.4, 0.7), 0.04, 0.11, add_mat)

	# 2) reactor sparks live in the world and stay on the reactor
	var reactor := _game.get_node_or_null("Reactor") as Node2D
	if reactor != null:
		_sparks = _emitter(40, 2.4, add_mat)
		_sparks.name = "ReactorSparks"
		_sparks.local_coords = false
		_sparks.position = Vector2(64, 64)
		_sparks.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
		_sparks.emission_sphere_radius = 60.0
		_sparks.direction = Vector2(0, -1)
		_sparks.spread = 180.0
		_sparks.initial_velocity_min = 16.0
		_sparks.initial_velocity_max = 60.0
		_sparks.scale_amount_min = 0.05
		_sparks.scale_amount_max = 0.12
		_sparks.color = Color(1.2, 3.0, 3.6, 1.0)
		_sparks.z_index = 60
		reactor.add_child(_sparks)

func _update_particles() -> void:
	if _sparks != null and is_instance_valid(_sparks):
		_sparks.emitting = BaseManager.reactor_energy > 0.0 and GameSettings.particles_enabled()

# - post-process -
const POST_SHADER := """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float vignette = 0.30;
uniform float aberration = 0.0;
uniform bool optimize_samples = true;
uniform float scan = 0.0;
uniform float grain = 0.0;
uniform float danger = 0.0;
uniform float bloom_amount = 0.0;
float hash(vec2 p){ return fract(sin(dot(p, vec2(12.9898,78.233))) * 43758.5453); }
void fragment(){
	vec2 uv = SCREEN_UV;
	vec2 c = uv - 0.5;
	float d = dot(c, c);
	vec2 off = c * d * aberration * 0.012;
	vec3 col;
	if (optimize_samples && aberration == 0.0) {
		col = texture(screen_tex, uv).rgb;
	} else {
		col.r = texture(screen_tex, uv + off).r;
		col.g = texture(screen_tex, uv).g;
		col.b = texture(screen_tex, uv - off).b;
	}
	// Small fixed tap count; works on WebGL 2 without HDR framebuffer support.
	if (bloom_amount > 0.0) {
		vec2 px = SCREEN_PIXEL_SIZE * 5.0;
		vec3 glow = texture(screen_tex, uv + vec2(px.x, 0.0)).rgb;
		glow += texture(screen_tex, uv - vec2(px.x, 0.0)).rgb;
		glow += texture(screen_tex, uv + vec2(0.0, px.y)).rgb;
		glow += texture(screen_tex, uv - vec2(0.0, px.y)).rgb;
		glow *= 0.25;
		col += max(glow - vec3(0.62), vec3(0.0)) * bloom_amount;
	}
	float line = sin(uv.y * 900.0) * 0.5 + 0.5;
	col *= 1.0 - scan * line;
	col += (hash(uv * 900.0 + fract(TIME)) - 0.5) * grain;
	float v = smoothstep(0.15, 0.85, d * 2.2);
	col *= 1.0 - v * vignette;
	col = mix(col, col * vec3(1.4, 0.55, 0.55), danger * v * 1.5);
	COLOR = vec4(col, 1.0);
}
"""
var _post_rect: ColorRect
var _post_mat: ShaderMaterial

func _setup_post_fx() -> void:
	var layer := CanvasLayer.new()
	layer.name = "PostFX"
	layer.layer = 50
	_game.add_child(layer)
	var rect := ColorRect.new()
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = POST_SHADER
	_post_mat = ShaderMaterial.new()
	_post_mat.shader = sh
	rect.material = _post_mat
	layer.add_child(rect)
	_post_rect = rect

func _apply_quality() -> void:
	if is_instance_valid(_post_rect):
		var st: Dictionary = GameSettings.settings
		_post_rect.visible = GameSettings.post_fx_enabled()
		_post_mat.set_shader_parameter("bloom_amount", 0.55 if GameSettings.glow_enabled() else 0.0)
		_post_mat.set_shader_parameter("optimize_samples", true)
		_post_mat.set_shader_parameter("vignette", clampf(float(st.get("vignette", 30)) / 100.0, 0.0, 1.0))
		_post_mat.set_shader_parameter("grain", 0.05 if bool(st.get("film_grain", false)) else 0.0)
		_post_mat.set_shader_parameter("scan", 0.08 if bool(st.get("scanlines", false)) else 0.0)
	if is_instance_valid(_hud_panel):
		var sc := hud_scale()
		_hud_panel.pivot_offset = Vector2.ZERO
		_hud_panel.scale = Vector2(sc, sc)
		# opacity is applied to the WHOLE panel in _update_hud (self_modulate only faded the background,
		# which made the panel look half see-through behind solid text)
		_hud_panel.self_modulate.a = 1.0

# - theme -
func _build_theme() -> Theme:
	var t := Theme.new()
	t.default_font = font
	t.default_font_size = 18

	t.set_color("font_color", "Label", Color(0.85, 0.92, 0.95))
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.6))
	t.set_constant("shadow_offset_x", "Label", 1)
	t.set_constant("shadow_offset_y", "Label", 2)

	t.set_stylebox("panel", "PanelContainer", _box(C_PANEL, C_EDGE * Color(1, 1, 1, 0.45), 1, 14, 0))
	t.set_stylebox("normal", "Button", _box(Color(0.16, 0.42, 0.62, 1.0), Color(0.55, 0.8, 1.0, 1.0), 2, 12, 0))
	t.set_stylebox("hover", "Button", _box(Color(0.22, 0.55, 0.8, 1.0), Color.WHITE, 2, 12, 0))
	t.set_stylebox("pressed", "Button", _box(Color(0.12, 0.32, 0.5, 1.0), Color.WHITE, 2, 12, 0))
	t.set_stylebox("disabled", "Button", _box(Color(0.08, 0.1, 0.12, 0.7), Color(0.3, 0.3, 0.35, 0.4), 1, 4, 0))
	t.set_stylebox("focus", "Button", _box(Color(0, 0, 0, 0), C_GREEN, 2, 4, 0))
	t.set_color("font_color", "Button", Color(1, 1, 1))
	t.set_color("font_hover_color", "Button", Color(1.0, 1.0, 1.0))
	t.set_color("font_pressed_color", "Button", Color(1, 1, 1))
	t.set_color("font_disabled_color", "Button", Color(0.4, 0.45, 0.5))

	t.set_stylebox("background", "ProgressBar", _box(Color(0.02, 0.03, 0.04, 0.85), Color(1, 1, 1, 0.25), 1, 3, 0))
	t.set_stylebox("fill", "ProgressBar", _box(Color(1, 1, 1, 0.95), Color(0, 0, 0, 0), 0, 3, 0))

	var sep := StyleBoxLine.new()
	sep.color = C_EDGE * Color(1, 1, 1, 0.5)
	sep.thickness = 1
	t.set_stylebox("separator", "HSeparator", sep)
	return t

func _box(bg: Color, border: Color, bw: int, radius: int, glow: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.shadow_color = Color(border.r, border.g, border.b, 0.28 if glow > 0 else 0.0)
	s.shadow_size = glow
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s

## Smooth, diffused falloff: a long soft tail (roughly inverse-square), no visible rings.
func _radial_tex(sz: int, _unused: float) -> GradientTexture2D:
	var g := Gradient.new()
	g.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CUBIC
	var offs := PackedFloat32Array()
	var cols := PackedColorArray()
	for i in 13:
		var x := float(i) / 12.0
		var a := pow(1.0 - x, 2.4) * (1.0 - 0.15 * x)
		offs.append(x)
		cols.append(Color(1, 1, 1, a))
	g.offsets = offs
	g.colors = cols
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = sz
	tex.height = sz
	return tex

# - shop UI -
class Brackets extends Control:
	var col := Color(0.3, 0.85, 1.0, 0.9)
	var arm := 16.0
	var phase := 0.0
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	func _process(delta: float) -> void:
		phase += delta
		queue_redraw()
	func _draw() -> void:
		var a := arm + 2.0 * sin(phase * 2.0)
		var c := col
		var s := size
		var w := 2.0
		draw_line(Vector2(0, 0), Vector2(a, 0), c, w)
		draw_line(Vector2(0, 0), Vector2(0, a), c, w)
		draw_line(Vector2(s.x, 0), Vector2(s.x - a, 0), c, w)
		draw_line(Vector2(s.x, 0), Vector2(s.x, a), c, w)
		draw_line(Vector2(0, s.y), Vector2(a, s.y), c, w)
		draw_line(Vector2(0, s.y), Vector2(0, s.y - a), c, w)
		draw_line(Vector2(s.x, s.y), Vector2(s.x - a, s.y), c, w)
		draw_line(Vector2(s.x, s.y), Vector2(s.x, s.y - a), c, w)

const GRID_SHADER := """
shader_type canvas_item;
uniform vec4 top : source_color = vec4(0.10, 0.13, 0.28, 1.0);
uniform vec4 bottom : source_color = vec4(0.03, 0.04, 0.10, 1.0);
float h(vec2 p){ return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void fragment(){
	vec3 col = mix(top.rgb, bottom.rgb, UV.y);
	vec2 cell = floor(FRAGCOORD.xy / 6.0);
	float star = step(0.9965, h(cell));
	float tw = 0.5 + 0.5 * sin(TIME * 1.5 + h(cell + 3.0) * 20.0);
	col += vec3(1.0) * star * (0.3 + 0.7 * tw);
	COLOR = vec4(col, 1.0);
}
"""

func _find_shop() -> CanvasLayer:
	var v = _game.get(SHOP_PROPERTY)
	if v is CanvasLayer and is_instance_valid(v) and not v.is_queued_for_deletion():
		return v
	if v != null:
		return null
	# fallback: any CanvasLayer under Game that isn't one of ours
	for ch in _game.get_children():
		if ch is CanvasLayer and ch != _hud and ch != _fx_layer and ch.name != "PostFX" \
				and not ch.has_meta("no_polish") and not ch.is_queued_for_deletion() and ch.get_child_count() > 0:
			return ch
	return null

func _update_shop(_delta: float) -> void:
	var shop := _find_shop()
	if shop != _shop_seen:
		_shop_seen = shop
		_shop_labels.clear()
		if shop != null:
			_decorate_shop(shop)
	if shop == null:
		return
	# generic "value changed" juice for EVERY label in the shop
	for l in _shop_labels.keys():
		if not is_instance_valid(l):
			_shop_labels.erase(l)
			continue
		var info: Array = _shop_labels[l]
		if l.text != info[0]:
			info[0] = l.text
			_label_pop(l, info[1])

func _label_pop(l: Label, base: Color) -> void:
	if l.size.x < 500.0:
		l.pivot_offset = l.size * 0.5
		l.scale = Vector2(1.09, 1.09)   # halved: the day timer ticks every second
		create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).tween_property(l, "scale", Vector2.ONE, 0.25)
	l.modulate = Color(1.5, 1.5, 1.3)
	create_tween().tween_property(l, "modulate", base, 0.4)

func _is_skipped(n: Node) -> bool:
	var p := n
	while p != null and p != _shop_seen:
		if p.has_meta("no_polish"):
			return true
		p = p.get_parent()
	return false

func _decorate_shop(shop: CanvasLayer) -> void:
	_card_idx = 0
	var bg_done := false
	for k in shop.get_children():
		if not (k is Control) or k.has_meta("no_polish"):
			continue
		var c := k as Control
		var full := c.anchor_right >= 0.99 and c.anchor_bottom >= 0.99
		if c is ColorRect and full and not bg_done and c.material == null:
			bg_done = true
			var sh := Shader.new()
			sh.code = GRID_SHADER
			var sm := ShaderMaterial.new()
			sm.shader = sh
			c.material = sm
			continue
		if c.theme == null:
			c.theme = ui_theme
		c.modulate.a = 0.0
		create_tween().tween_property(c, "modulate:a", 1.0, 0.5)
	_walk_decorate(shop)
	# title = biggest label in the shop: soft glow + type-on
	var title: Label = null
	var best := 0
	for l in _shop_labels.keys():
		var fs: int = (l as Label).get_theme_font_size("font_size")
		if fs > best:
			best = fs
			title = l
	if title != null and best >= 26:
		title.modulate = Color(GLOW, GLOW, GLOW)
		_shop_labels[title][1] = title.modulate
		title.add_theme_color_override("font_shadow_color", Color(0.2, 1.0, 0.4, 0.35))
		title.add_theme_constant_override("shadow_offset_x", 0)
		title.add_theme_constant_override("shadow_offset_y", 0)

func _walk_decorate(n: Node) -> void:
	for c in n.get_children():
		if c is Control:
			_decorate_control(c)
		_walk_decorate(c)

## Decorates ONE control purely by its type - no assumptions about layout.
func _decorate_control(c: Node) -> void:
	if not is_instance_valid(c) or not (c is Control) or c.has_meta("polished") or _is_skipped(c):
		return
	c.set_meta("polished", true)
	if c is Brackets:
		return
	if c is Button:
		_juice_button(c)
	elif c is PanelContainer:
		_decorate_card(c)
	elif c is Label:
		_shop_labels[c] = [(c as Label).text, (c as Label).modulate]

func _decorate_card(card: PanelContainer) -> void:
	var delay := minf(0.1 + _card_idx * 0.08, 0.8)
	_card_idx += 1
	card.modulate.a = 0.0
	create_tween().tween_property(card, "modulate:a", 1.0, 0.35).set_delay(delay)

func _juice_button(b: Button) -> void:
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.resized.connect(func(): b.pivot_offset = b.size * 0.5)
	b.mouse_entered.connect(func():
		b.pivot_offset = b.size * 0.5
		create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).tween_property(b, "scale", Vector2(1.06, 1.06), 0.15)
		b.modulate = Color(GLOW, GLOW, GLOW))
	b.mouse_exited.connect(func():
		create_tween().tween_property(b, "scale", Vector2.ONE, 0.12)
		b.modulate = Color.WHITE)
	b.button_down.connect(func():
		b.pivot_offset = b.size * 0.5
		b.scale = Vector2(0.94, 0.94))
	b.button_up.connect(func():
		create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).tween_property(b, "scale", Vector2(1.06, 1.06), 0.18))
	var up := b.text.to_upper()
	var primary := b.has_meta("polish_primary")
	for w in PRIMARY_WORDS:
		if up.contains(w):
			primary = true
	if primary:
		var tw := b.create_tween().set_loops()
		tw.tween_property(b, "self_modulate", Color(GLOW, GLOW, GLOW), 0.9)
		tw.tween_property(b, "self_modulate", Color.WHITE, 0.9)

# - HUD -
func _setup_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "SurvivalHUD"
	_hud.layer = 20
	_game.add_child(_hud)

	_crit_flash = ColorRect.new()
	_crit_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_crit_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crit_flash.color = Color(1, 0.05, 0.05, 0.0)
	_hud.add_child(_crit_flash)

	var root := MarginContainer.new()
	root.theme = ui_theme
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for s in ["left", "top", "right", "bottom"]:
		root.add_theme_constant_override("margin_" + s, 24)
	_hud.add_child(root)

	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	panel.add_theme_stylebox_override("panel", hud_plate())
	root.add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	panel.add_child(vb)
	var head_row := HBoxContainer.new()
	head_row.add_theme_constant_override("separation", 8)
	vb.add_child(head_row)
	_hud_lamp = ColorRect.new()
	_hud_lamp.custom_minimum_size = Vector2(8, 8)
	_hud_lamp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_hud_lamp.color = C_GREEN
	head_row.add_child(_hud_lamp)
	var head := _px_label("HOW I'M DOING", 16, HUD_AMBER)
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_row.add_child(head)
	var tog := Button.new()
	tog.text = "-"
	tog.focus_mode = Control.FOCUS_NONE
	tog.custom_minimum_size = Vector2(24, 22)
	tog.add_theme_font_override("font", mono)
	tog.add_theme_font_size_override("font_size", 16)
	tog.add_theme_color_override("font_color", HUD_MUTED)
	for st in ["normal", "hover", "pressed", "focus"]:
		var bs := StyleBoxFlat.new()
		bs.bg_color = Color(0.2, 0.22, 0.32) if st == "hover" else Color(0, 0, 0, 0)
		bs.anti_aliasing = false
		bs.content_margin_left = 4
		bs.content_margin_right = 4
		bs.content_margin_top = 0
		bs.content_margin_bottom = 0
		tog.add_theme_stylebox_override(st, bs)
	head_row.add_child(tog)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 5)
	vb.add_child(body)
	var rule := ColorRect.new()
	rule.custom_minimum_size = Vector2(0, 2)
	rule.color = HUD_EDGE
	body.add_child(rule)
	_add_bar(body, "Air", "o2", Color(0.35, 0.8, 1.0))
	_add_bar(body, "Warmth", "temp", Color(1.0, 0.55, 0.22))
	_add_bar(body, "Health", "hp", Color(0.95, 0.3, 0.32))
	_add_bar(body, "Reactor", "energy", Color(0.55, 1.0, 0.45))
	_power_label = _px_label("", 12, HUD_MUTED)
	body.add_child(_power_label)
	tog.pressed.connect(func() -> void:
		GameAudio.sfx("ui_move", -12.0)
		body.visible = not body.visible
		tog.text = "-" if body.visible else "+")
	_hud_panel = panel

	_alert_box = VBoxContainer.new()
	_alert_box.theme = ui_theme
	_alert_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_alert_box.position.y = 28
	_alert_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_alert_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_alert_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_hud.add_child(_alert_box)

	_crit_label = Label.new()
	_crit_label.theme = ui_theme
	_crit_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_crit_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_crit_label.grow_vertical = Control.GROW_DIRECTION_BOTH
	_crit_label.add_theme_font_size_override("font_size", 40)
	_crit_label.add_theme_color_override("font_color", C_RED)
	_crit_label.modulate = Color(1.3, 0.7, 0.6, 0.0)
	_crit_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_crit_label.add_theme_font_override("font", mono)
	_crit_label.add_theme_font_size_override("font_size", 26)
	_crit_label.add_theme_color_override("font_color", HUD_CREAM)
	_crit_label.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_crit_label.modulate = Color.WHITE
	_crit_panel = PanelContainer.new()
	_crit_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crit_panel.add_theme_stylebox_override("panel", alert_plate(C_RED))
	_crit_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_crit_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_crit_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_crit_panel.offset_top = -160
	_crit_panel.offset_bottom = -110
	_crit_panel.modulate.a = 0.0
	_crit_panel.add_child(_crit_label)
	_hud.add_child(_crit_panel)
	_hud_panel.modulate.a = 0.0

var _hud_panel: PanelContainer
var _hud_fade := 0.0
var _crit_panel: PanelContainer

## Shared HUD plate (same as the day counter): navy body, near-black frame with a thick right edge,
## hard offset shadow, square corners.
const HUD_BG := Color(0.106, 0.114, 0.169, 0.94)
const HUD_EDGE := Color(0.047, 0.055, 0.094)
const HUD_AMBER := Color(1.0, 0.78, 0.36)
const HUD_CREAM := Color(1.0, 0.95, 0.84)
const HUD_MUTED := Color(0.55, 0.6, 0.75)
## Warning / alert plate: HUD navy body, accent-coloured frame with a thick left stripe.
static func alert_plate(accent: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.075, 0.08, 0.125, 0.95)
	sb.border_color = Color(accent.r, accent.g, accent.b, 1.0)
	sb.border_width_left = 8
	sb.border_width_top = 2
	sb.border_width_bottom = 4
	sb.border_width_right = 2
	sb.set_corner_radius_all(0)
	sb.shadow_color = Color(0, 0, 0, 0.5)
	sb.shadow_size = 1
	sb.shadow_offset = Vector2(4, 4)
	sb.anti_aliasing = false
	sb.content_margin_left = 22
	sb.content_margin_right = 18
	sb.content_margin_top = 10
	sb.content_margin_bottom = 12
	return sb

static func hud_plate() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = HUD_BG
	sb.border_color = HUD_EDGE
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
	return sb

static func hud_opacity() -> float:
	return clampf(float(GameSettings.settings.get("hud_opacity", 100)) / 100.0, 0.2, 1.0)

static func hud_scale() -> float:
	return snappedf(clampf(float(GameSettings.settings.get("hud_scale", 100)) / 100.0, 0.6, 1.6), 0.05)
var _hud_lamp: ColorRect
var _power_label: Label

## Hard-edged pixel frame: square corners, no anti-aliasing, offset hard shadow.
func pixel_frame(bg: Color, edge: Color, bw: int = 3) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(0)
	sb.anti_aliasing = false
	sb.border_color = edge
	sb.set_border_width_all(bw)
	sb.shadow_color = Color(0, 0, 0, 0.6)
	sb.shadow_offset = Vector2(bw, bw)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 10
	return sb

func _px_label(text: String, fs: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", mono)
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 1))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	return l

class StatIcon extends Control:
	## 8x8 hand-placed pixel glyph per stat, drawn at 2x with a hard drop shadow.
	const GLYPHS := {
		"o2": ["..XXXX..", ".X....X.", "X..OO..X", "X.O..X.X", "X.O..X.X", "X..XX..X", ".X....X.", "..XXXX.."],
		"temp": ["...X....", "...XX...", "..XXX...", "..XXXX.X", ".XXOXXXX", "XXOOOXXX", "XXOOOOXX", ".XXXXXX."],
		"hp": ["........", ".XX..XX.", "XOOXXXXX", "XOXXXXXX", ".XXXXXX.", "..XXXX..", "...XX...", "........"],
		"energy": ["....XXX.", "...XOX..", "..XOX...", ".XXXXXX.", "...XOX..", "..XOX...", ".XX.....", "X......."]}
	var kind := "o2"
	var col := Color.WHITE
	func _init() -> void:
		custom_minimum_size = Vector2(16, 16)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var g: Array = GLYPHS.get(kind, GLYPHS["o2"])
		for pass_i in 2:
			for y in 8:
				var row: String = g[y]
				for x in 8:
					var ch := row[x]
					if ch == ".":
						continue
					if pass_i == 0:
						draw_rect(Rect2(x * 2 + 1, y * 2 + 1, 2, 2), Color(0, 0, 0, 0.8))
					else:
						draw_rect(Rect2(x * 2, y * 2, 2, 2), col.lightened(0.45) if ch == "O" else col)

class PixelBar extends Control:
	## Segmented pixel meter: chunky cells, lit/dim colour, bevel highlight.
	const CELLS := 20
	const CW := 8
	const GAP := 2
	var value := 100.0
	var col := Color.WHITE
	var blink := false
	var t := 0.0
	func _init() -> void:
		custom_minimum_size = Vector2(CELLS * (CW + GAP) + GAP + 4, 16)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var w := size.x
		draw_rect(Rect2(0, 0, w, 16), Color(0.047, 0.055, 0.094))
		draw_rect(Rect2(2, 2, w - 4, 12), Color(0.07, 0.08, 0.13))
		var lit := int(ceil(clampf(value, 0.0, 100.0) / 100.0 * CELLS - 0.001))
		var on := Color(1.0, 0.25, 0.2) if blink and int(t * 6.0) % 2 == 0 else col
		for i in CELLS:
			var x := 2 + GAP + i * (CW + GAP)
			if i < lit:
				draw_rect(Rect2(x, 4, CW, 8), on)
				draw_rect(Rect2(x, 4, CW, 2), on.lightened(0.35))
				draw_rect(Rect2(x, 10, CW, 2), on.darkened(0.35))
			else:
				draw_rect(Rect2(x, 4, CW, 8), Color(on.darkened(0.7), 0.55))

## A plain word for how a stat feels, so the panel reads like a person, not a readout.
func _mood(key: String, v: float) -> String:
	var words: Array = []
	match key:
		"o2": words = ["Gasping", "Thin", "Okay", "Fine", "Fresh"]
		"temp": words = ["Freezing", "Chilly", "Okay", "Warm", "Cozy"]
		"hp": words = ["Dying", "Hurting", "Sore", "Fine", "Great"]
		_: words = ["Empty", "Low", "Half", "Good", "Full"]
	return words[clampi(int(v / 20.0), 0, 4)]

func _add_bar(parent: Node, text: String, key: String, col: Color) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var icon := StatIcon.new()
	icon.kind = key
	icon.col = col
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var l := _px_label(text, 14, HUD_CREAM.darkened(0.15))
	l.custom_minimum_size = Vector2(68, 0)
	row.add_child(l)
	var pb := PixelBar.new()
	pb.col = col
	pb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(pb)
	var v := _px_label("", 14, HUD_CREAM)
	v.custom_minimum_size = Vector2(104, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(v)
	_bars[key] = {"bar": pb, "val": v, "col": col, "shown": -1}

func _update_hud(delta: float) -> void:
	if _hud == null or not is_instance_valid(_hud):
		return
	var live = GameManager.current_phase == GameManager.Phase.SURVIVE or (is_instance_valid(_game) and _game.get_meta("show_hud", false))
	_hud_fade = move_toward(_hud_fade, 1.0 if live else 0.0, delta * 4.0)
	_hud_panel.modulate.a = _hud_fade * hud_opacity()
	if not live:
		return
	var vals := {
		"o2": BaseManager.oxygen_level,
		"temp": BaseManager.temp_level,
		"hp": BaseManager.health,
		"energy": BaseManager.reactor_energy}
	var worst := 100.0
	for k in vals.keys():
		var d: Dictionary = _bars[k]
		var pb: PixelBar = d["bar"]
		var v: float = vals[k]
		pb.value = move_toward(pb.value, v, delta * 60.0)
		pb.t = _t
		var low: bool = v < 25.0
		pb.blink = low and not GameSettings.reduce_flashing()
		pb.queue_redraw()
		if int(v) != int(d["shown"]):
			d["shown"] = int(v)
			(d["val"] as Label).text = "%s %d" % [_mood(k, v), int(v)]
		(d["val"] as Label).add_theme_color_override("font_color", C_RED if low else HUD_CREAM)
		worst = minf(worst, v)
	if BaseManager.total_power <= 0.0 and BaseManager.current_power_draw <= 0.0:
		_power_label.text = "Nothing's wired up yet."
	elif BaseManager.total_power <= 0.0:
		_power_label.text = "No power - I need to wire a panel."
	elif BaseManager.current_power_draw >= BaseManager.total_power:
		_power_label.text = "Using %d of %d kW - too much!" % [int(BaseManager.current_power_draw), int(BaseManager.total_power)]
	else:
		_power_label.text = "Using %d of %d kW - all good." % [int(BaseManager.current_power_draw), int(BaseManager.total_power)]
	if worst < 25.0:
		_hud_lamp.color = C_RED if int(_t * 4.0) % 2 == 0 else Color(0.25, 0.05, 0.05)
	elif worst < 50.0:
		_hud_lamp.color = C_AMBER
	else:
		_hud_lamp.color = C_GREEN
	# danger overlay + post-fx
	var danger := _danger_level()
	if _post_mat != null:
		_post_mat.set_shader_parameter("danger", danger * (0.8 if GameSettings.reduce_flashing() else 0.7 + 0.3 * sin(_t * 6.0)))
	_crit_flash.color.a = danger * (0.05 if GameSettings.reduce_flashing() else 0.10 * (0.5 + 0.5 * sin(_t * 6.0)))
	_crit_time = maxf(0.0, _crit_time - delta)
	_crit_panel.modulate.a = clampf(_crit_time, 0.0, 1.0)
	_arbitrate_warnings()
	var cs := _crit_panel.get_theme_stylebox("panel") as StyleBoxFlat
	if cs != null:   # pulse the accent edge instead of flashing the whole text
		cs.border_color = C_RED.lerp(Color(0.35, 0.05, 0.05), 0.5 + 0.5 * sin(_t * (4.0 if GameSettings.reduce_flashing() else 9.0)))
func _on_module_broken(module_name: String) -> void:
	if not _installed or _alert_box == null:
		return
	if module_name == "Reactor" and BaseManager.outage:
		return   # the outage has its own warning: the fix is outside, not "hold E"
	var it := ShopCatalog.by_id(module_name)
	Notify.push("%s BROKE" % (it.name if it != null else module_name).to_upper(),
		"Press %s next to it to repair." % InputSupport.label("interact"), "warn", "broke:" + module_name)
	var cam := get_viewport().get_camera_2d()
	if cam != null:
		var tw := create_tween()
		for i in 8:
			tw.tween_property(cam, "offset", Vector2(randf_range(-8, 8), randf_range(-8, 8)) * (1.0 - i / 8.0), 0.04)
		tw.tween_property(cam, "offset", Vector2.ZERO, 0.05)

func _on_game_over(reason: String) -> void:
	if not _installed or _crit_label == null:
		return
	_crit_label.text = reason
	_crit_time = 2.0   # re-armed every frame the condition persists

func _toast(msg: String, col: Color) -> void:
	Notify.push(msg.to_upper() if msg.length() < 28 else "NOTICE", "" if msg.length() < 28 else msg, "danger" if col == C_RED else "warn")

func _old_toast(msg: String, col: Color) -> void:
	var p := PanelContainer.new()
	p.theme = ui_theme
	p.add_theme_stylebox_override("panel", alert_plate(col))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var l := Label.new()
	l.text = msg
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", mono)
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", HUD_CREAM)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	p.add_child(l)
	_alert_box.add_child(p)
	p.modulate.a = 0.0
	var tw := p.create_tween()
	tw.tween_property(p, "modulate:a", 1.0, 0.18)
	tw.tween_interval(3.2)
	tw.tween_property(p, "modulate:a", 0.0, 0.5)
	tw.tween_callback(p.queue_free)

## Max ONE centre warning: the critical alert (out of air / cold) hides the hazard banner. Everything else is a Notify card.
func _arbitrate_warnings() -> void:
	var fx = Hazards.get("_fx")
	if fx == null or not is_instance_valid(fx):
		return
	var crit := _crit_panel != null and _crit_panel.modulate.a > 0.01
	fx.suppressed = crit
	fx.edge.modulate.a = 0.0 if crit else 1.0
	fx.toasts.visible = false   # hazard messages are Notify cards now
	if _alert_box != null:
		_alert_box.visible = false
