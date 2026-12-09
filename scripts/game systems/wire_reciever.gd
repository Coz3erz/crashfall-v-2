# CHANGELOG (2026-11-15): Route disconnects through atomic endpoint cleanup, including direct receiver removals.
@tool
extends StaticBody2D
class_name WireReceiver

@export var standby_color: Color = Color(0.25, 0.75, 1.0):
	set(value):
		standby_color = value
		queue_redraw()
@export var accepted_sources: PackedStringArray = PackedStringArray()
@export var capacity: int = 1
@export var target_module: BaseModule

var receiver_point: Marker2D = null
var connected_wire: Node2D = null
var connected_wires: Array[Node2D] = []
var pulse_time: float = 0.0
var _is_hovered: bool = false

var shadow_style: StyleBoxFlat
var housing_style: StyleBoxFlat
var well_style: StyleBoxFlat
var flange_style: StyleBoxFlat

func _ready() -> void:
	var old_sprite: Sprite2D = get_node_or_null("Sprite2D") as Sprite2D
	if old_sprite != null:
		old_sprite.visible = false

	receiver_point = get_node_or_null("ReceiverPoint") as Marker2D
	if receiver_point == null:
		receiver_point = get_node_or_null("RecieverPoint") as Marker2D

	_init_styles()
	queue_redraw()

	if not Engine.is_editor_hint():
		add_to_group("wire_receivers")
		if target_module == null and get_parent() is BaseModule:
			target_module = get_parent() as BaseModule

func _exit_tree() -> void:
	if _is_hovered:
		_is_hovered = false
		WirePort.hover_count = maxi(0, WirePort.hover_count - 1)

func _init_styles() -> void:
	shadow_style = StyleBoxFlat.new()
	shadow_style.bg_color = Color(0, 0, 0, 0.42)
	shadow_style.set_corner_radius_all(6)

	housing_style = StyleBoxFlat.new()
	housing_style.bg_color = Color(0.17, 0.19, 0.23)
	housing_style.border_color = Color(0.07, 0.08, 0.10)
	housing_style.set_border_width_all(2)
	housing_style.set_corner_radius_all(5)

	well_style = StyleBoxFlat.new()
	well_style.bg_color = Color(0.08, 0.09, 0.12)
	well_style.border_color = Color(0.25, 0.28, 0.33)
	well_style.set_border_width_all(1)
	well_style.set_corner_radius_all(3)

	flange_style = StyleBoxFlat.new()
	flange_style.bg_color = Color(0.24, 0.27, 0.32)
	flange_style.border_color = Color(0.09, 0.10, 0.12)
	flange_style.set_border_width_all(1)
	flange_style.set_corner_radius_all(2)

func _process(delta: float) -> void:
	pulse_time += delta
	if not Engine.is_editor_hint():
		_update_hover_state()
	queue_redraw()

func _update_hover_state() -> void:
	var can_rot := WirePort.can_rotate_port(self)
	var mouse_close := false
	if can_rot:
		var local_m := to_local(get_global_mouse_position())
		mouse_close = Rect2(-22, -36, 44, 72).has_point(local_m)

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

func _clean_wires() -> void:
	for i in range(connected_wires.size() - 1, -1, -1):
		if not is_instance_valid(connected_wires[i]):
			connected_wires.remove_at(i)
	connected_wire = connected_wires.back() if not connected_wires.is_empty() else null

func get_receiver_position() -> Vector2:
	if receiver_point != null:
		return receiver_point.global_position
	return global_position

func accepts_wire(wire_node: Node2D = null) -> bool:
	if target_module == null and get_parent() is BaseModule:
		target_module = get_parent() as BaseModule
	if wire_node == null:
		return true
	if "source_module" in wire_node and is_instance_valid(wire_node.source_module):
		var src_mod: BaseModule = wire_node.source_module
		if src_mod == target_module:
			return false
		if target_module != null and target_module.module_name == "Reactor":
			return src_mod.module_name == "Solar Panel"
		if not accepted_sources.is_empty() and not accepted_sources.has(src_mod.module_name):
			return false
	return true

func can_accept_wire(wire_node: Node2D = null) -> bool:
	_clean_wires()
	if target_module == null and get_parent() is BaseModule:
		target_module = get_parent() as BaseModule
	if target_module == null:
		return false
	if target_module.is_constructing or target_module.is_broken or not target_module.can_accept_wires:
		return false

	# Reactor has infinite capacity for Solar Panel wires; other modules obey capacity
	var is_reactor: bool = (target_module.module_name == "Reactor")
	if not is_reactor and connected_wires.size() >= maxi(1, capacity):
		return false

	return accepts_wire(wire_node)

func accept_wire(wire_node: Node2D) -> void:
	if not is_instance_valid(wire_node):
		return
	if wire_node.is_plugged and wire_node.plugged_receiver == self:
		return
	if not can_accept_wire(wire_node):
		return
	if wire_node.is_plugged:
		wire_node.disconnect_wire(wire_node.hand_pos)
	_clean_wires()
	if target_module == null and get_parent() is BaseModule:
		target_module = get_parent() as BaseModule
	if not connected_wires.has(wire_node):
		connected_wires.append(wire_node)
	connected_wire = wire_node
	if target_module != null:
		target_module.accept_wire(wire_node)
	wire_node.plug_in(self) # emits only after both logical endpoints are committed
	queue_redraw()

## Restore-only: attaches even when the target is now broken; no sound, no signals, no capacity tests.
func restore_wire(wire_node: Node2D) -> void:
	if not is_instance_valid(wire_node):
		return
	if target_module == null and get_parent() is BaseModule:
		target_module = get_parent() as BaseModule
	if not connected_wires.has(wire_node):
		connected_wires.append(wire_node)
	connected_wire = wire_node
	if target_module != null and not target_module.connected_wires.has(wire_node):
		target_module.connected_wires.append(wire_node)
	wire_node.restore_plugged(self)
	BaseManager.calculate_power()
	queue_redraw()

func remove_wire(wire_node: Node2D) -> void:
	if is_instance_valid(wire_node) and wire_node.is_plugged and wire_node.plugged_receiver == self:
		wire_node.disconnect_wire(get_receiver_position())
		return
	connected_wires.erase(wire_node)
	_clean_wires()
	if target_module != null:
		target_module.remove_wire(wire_node)
	queue_redraw()

func _get_active_color() -> Color:
	_clean_wires()
	if connected_wire != null and is_instance_valid(connected_wire) and "wire_color" in connected_wire:
		return connected_wire.wire_color
	if target_module != null and target_module.is_broken:
		return Color(1.0, 0.15, 0.15)
	return standby_color

## Pixel-art inlet, on the same 4-world-unit grid as the module sprites.
func _px(x: float, y: float, w: float, h: float, col: Color) -> void:
	var u := 4.0 / maxf(absf(global_scale.x), 0.01)
	draw_rect(Rect2(x * u, y * u, w * u, h * u), col)

func _draw() -> void:
	_clean_wires()
	var is_plugged_in: bool = not connected_wires.is_empty()
	var c: Color = _get_active_color()
	var blink := fmod(pulse_time, 1.0) < 0.5
	var out := Color(0.047, 0.055, 0.094)
	var steel := Color(0.27, 0.29, 0.38)
	var steel_hi := Color(0.45, 0.48, 0.6)
	var steel_lo := Color(0.16, 0.17, 0.24)
	if _is_hovered:
		var hl := Color(0.48, 1.0, 0.6, 0.9 if blink else 0.5)
		_px(-7, -13, 14, 1, hl); _px(-7, 12, 14, 1, hl)
		_px(-7, -13, 1, 26, hl); _px(6, -13, 1, 26, hl)
	# The art grid is centred on the node; the jack sits toward +x like the old socket.
	_px(-4, -10, 10, 22, Color(0, 0, 0, 0.35))
	_px(-6, -9, 3, 18, out)                     # back flange
	_px(-5, -8, 1, 16, steel_lo)
	_px(-5, -11, 10, 22, out)                   # housing
	_px(-4, -10, 8, 20, steel)
	_px(-4, -10, 8, 1, steel_hi)
	_px(-4, -10, 1, 20, Color(0.35, 0.38, 0.47))
	_px(-4, 9, 8, 1, steel_lo)
	_px(-3, -9, 1, 1, Color(0.65, 0.69, 0.78)); _px(2, -9, 1, 1, Color(0.65, 0.69, 0.78))
	_px(-3, 8, 1, 1, Color(0.65, 0.69, 0.78)); _px(2, 8, 1, 1, Color(0.65, 0.69, 0.78))
	# well + jack
	_px(-2, -6, 6, 12, Color(0.1, 0.11, 0.17))
	var rail := c if is_plugged_in else (c.darkened(0.3) if blink else c.darkened(0.6))
	_px(-2, -6, 6, 1, rail)
	_px(-2, 5, 6, 1, rail)
	_px(0, -3, 4, 6, out)
	_px(1, -2, 2, 1, c.lightened(0.3) if is_plugged_in else Color(0.03, 0.04, 0.05))
	_px(1, 1, 2, 1, c.lightened(0.3) if is_plugged_in else Color(0.03, 0.04, 0.05))
	# status LEDs
	var led := c.lightened(0.25) if is_plugged_in else Color(0.2, 0.22, 0.28)
	led = Color(led.r * 1.25, led.g * 1.25, led.b * 1.25) if is_plugged_in else led
	_px(-2, -8, 1, 1, led)
	_px(-2, 7, 1, 1, led)
	if target_module != null and target_module.is_broken and blink:
		_px(-2, -8, 1, 1, Color(1.4, 0.3, 0.25)); _px(-2, 7, 1, 1, Color(1.4, 0.3, 0.25))
