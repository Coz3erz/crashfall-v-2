# CHANGELOG (2026-11-15): Route disconnects through atomic endpoint cleanup, including direct receiver removals.
@tool
extends StaticBody2D

@export var wire_scene: PackedScene
@export var wire_color: Color = Color(0.85, 0.15, 0.15):
	set(value):
		wire_color = value
		queue_redraw()
@export var module_texture: Texture2D

var spawned_wire: Node2D = null
var parent_module: BaseModule = null
var pulse_time: float = 0.0
var _is_hovered: bool = false

var shadow_style: StyleBoxFlat
var base_plate_style: StyleBoxFlat
var inner_recess_style: StyleBoxFlat
var collar_style: StyleBoxFlat

func _ready() -> void:
	var old_sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
	if old_sprite != null:
		old_sprite.visible = false

	_init_styles()
	queue_redraw()

	if not Engine.is_editor_hint():
		add_to_group("wire_sources")
		if get_parent() is BaseModule:
			parent_module = get_parent() as BaseModule

func _exit_tree() -> void:
	if _is_hovered:
		_is_hovered = false
		WirePort.hover_count = maxi(0, WirePort.hover_count - 1)

func _init_styles() -> void:
	shadow_style = StyleBoxFlat.new()
	shadow_style.bg_color = Color(0, 0, 0, 0.4)
	shadow_style.set_corner_radius_all(3)

	base_plate_style = StyleBoxFlat.new()
	base_plate_style.bg_color = Color(0.18, 0.20, 0.24)
	base_plate_style.border_color = Color(0.08, 0.09, 0.11)
	base_plate_style.set_border_width_all(1)
	base_plate_style.set_corner_radius_all(2)

	inner_recess_style = StyleBoxFlat.new()
	inner_recess_style.bg_color = Color(0.09, 0.10, 0.13)
	inner_recess_style.set_corner_radius_all(1)

	collar_style = StyleBoxFlat.new()
	collar_style.bg_color = Color(0.26, 0.29, 0.34)
	collar_style.border_color = Color(0.12, 0.13, 0.16)
	collar_style.set_border_width_all(1)
	collar_style.set_corner_radius_all(1)

func _process(delta: float) -> void:
	pulse_time += delta
	if not Engine.is_editor_hint():
		_update_hover_state()
	queue_redraw()

func _update_hover_state() -> void:
	var can_rot := WirePort.can_rotate_port(self)
	var mouse_close = false
	if can_rot:
		var local_m := to_local(get_global_mouse_position())
		mouse_close = Rect2(-10, -14, 22, 28).has_point(local_m)

	if mouse_close and not _is_hovered:
		_is_hovered = true
		WirePort.hover_count += 1
	elif not mouse_close and _is_hovered:
		_is_hovered = false
		WirePort.hover_count = maxi(0, WirePort.hover_count - 1)

func _input(event: InputEvent) -> void:
	if Engine.is_editor_hint() or not _is_hovered:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if WirePort.can_rotate_port(self):
			WirePort.rotate_port_around_module(self)
			get_viewport().set_input_as_handled()
			queue_redraw()

func can_spawn_wire() -> bool:
	if parent_module == null and get_parent() is BaseModule:
		parent_module = get_parent() as BaseModule
	if parent_module != null:
		if parent_module.is_constructing or parent_module.is_broken:
			return false
		if parent_module.has_meta("is_ghost") and bool(parent_module.get_meta("is_ghost")):
			return false
	return spawned_wire == null or not is_instance_valid(spawned_wire)

## `restoring` lets a save restore re-attach cables to now-broken modules.
func spawn_wire(restoring := false) -> Node2D:
	if wire_scene == null:
		return null
	if not restoring and not can_spawn_wire():
		return null
	if restoring and spawned_wire != null and is_instance_valid(spawned_wire):
		return null

	var new_wire: Node2D = wire_scene.instantiate() as Node2D
	var scene := get_tree().current_scene
	if scene == null:
		scene = get_parent()
	scene.add_child(new_wire)
	if new_wire.has_method("register_ignored_rid"):
		new_wire.register_ignored_rid(get_rid())
		if parent_module != null:
			new_wire.register_ignored_rid(parent_module.get_rid())
	new_wire.setup(global_position, wire_color, self)
	spawned_wire = new_wire
	queue_redraw()
	return new_wire

## Pixel-art socket, drawn on the same 4-world-unit grid as the module sprites.
func _px(x: float, y: float, w: float, h: float, col: Color) -> void:
	var u := 4.0 / maxf(absf(global_scale.x), 0.01)
	draw_rect(Rect2(x * u, y * u, w * u, h * u), col)

func _draw() -> void:
	var has_wire_active: bool = spawned_wire != null and is_instance_valid(spawned_wire)
	var blink := fmod(pulse_time, 1.0) < 0.5
	var out := Color(0.047, 0.055, 0.094)
	var c := wire_color
	var c_hi := c.lightened(0.35)
	var c_lo := c.darkened(0.45)
	if _is_hovered:
		var hl := Color(0.48, 1.0, 0.6, 0.9 if blink else 0.5)
		_px(-8, -12, 15, 1, hl); _px(-8, 11, 15, 1, hl)
		_px(-8, -12, 1, 24, hl); _px(6, -12, 1, 24, hl)
	_px(-5, -9, 11, 20, Color(0, 0, 0, 0.35))              # drop shadow
	_px(-6, -10, 11, 20, out)                              # outline
	_px(-5, -9, 9, 18, Color(0.27, 0.29, 0.38))            # plate
	_px(-5, -9, 9, 1, Color(0.45, 0.48, 0.6))              # lit top edge
	_px(-5, -9, 1, 18, Color(0.35, 0.38, 0.47))
	_px(-5, 8, 9, 1, Color(0.16, 0.17, 0.24))
	_px(-3, -7, 5, 14, Color(0.1, 0.11, 0.17))             # recess
	_px(-3, -6, 5, 1, c_lo); _px(-3, 5, 5, 1, c_lo)        # colour bands
	_px(-3, -6, 5, 1, c if has_wire_active else c_lo)
	_px(-3, 5, 5, 1, c if has_wire_active else c_lo)
	_px(-4, -8, 1, 1, Color(0.65, 0.69, 0.78)); _px(-4, 7, 1, 1, Color(0.65, 0.69, 0.78))   # rivets
	_px(2, -4, 4, 8, out)                                  # output collar
	_px(2, -3, 3, 6, Color(0.45, 0.48, 0.6))
	_px(2, -3, 3, 1, Color(0.6, 0.64, 0.75))
	_px(3, -2, 2, 4, Color(0.05, 0.06, 0.09))              # jack hole
	var lit := c_hi if (has_wire_active or blink) else c
	_px(3, -1, 2, 2, Color(lit.r * 1.3, lit.g * 1.3, lit.b * 1.3))
	var led := Color(0.48, 1.0, 0.55) if has_wire_active else (c_hi if blink else c_lo)
	_px(-2, -1, 2, 2, Color(led.r * 1.25, led.g * 1.25, led.b * 1.25))
