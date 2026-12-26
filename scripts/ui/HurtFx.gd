class_name HurtFx
extends CanvasLayer
## What getting hurt looks and sounds like. Hazards._hurt() calls hit() for every hit and drip() for damage that
## comes in every frame (fire, no air, storm). Also runs with CAN'T DIE on, so hits can be tested.

const VIGNETTE := """
shader_type canvas_item;
uniform float k = 0.0;
uniform vec3 col : source_color = vec3(0.85, 0.07, 0.1);
float h(vec2 p){ p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
void fragment(){
	vec2 res = 1.0 / SCREEN_PIXEL_SIZE;
	vec2 cell = floor(UV * res / 4.0);                 // same 4 px squares as the rest of the art
	vec2 n = res / 4.0;
	float edge = min(min(cell.x, n.x - 1.0 - cell.x), min(cell.y, n.y - 1.0 - cell.y));
	float rough = h(floor(cell / 3.0)) * 7.0 + h(cell) * 3.0;
	float depth = k * 44.0;
	float d = depth - edge - rough;
	if (d < 0.0) discard;
	float a = d > depth * 0.62 ? 0.8 : d > depth * 0.3 ? 0.5 : 0.26;
	COLOR = vec4(d > depth * 0.62 ? col * 0.6 : col, a * min(1.0, k * 2.5));
}"""
const RED := Color(0.85, 0.07, 0.1)

var _rect: ColorRect
var _mat: ShaderMaterial
var _k := 0.0
var _acc := 0.0           ## damage dripped in since the last little hit
var _acc_t := 0.0
var _beat := 0.0
var _stopping := false

func _ready() -> void:
	layer = 19   # over the world, under the gauges, clock and hotbar: you still have to read those
	_rect = ColorRect.new()
	_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = Shader.new()
	_mat.shader.code = VIGNETTE
	_rect.material = _mat
	_rect.hide()
	add_child(_rect)

func _player() -> Node2D:
	return get_tree().get_first_node_in_group("player") as Node2D

func flash(strength: float, col := RED) -> void:
	_mat.set_shader_parameter("col", Vector3(col.r, col.g, col.b))
	_k = maxf(_k, strength * (0.6 if GameSettings.reduce_flashing() else 1.0))

## One hit. `amount` is what it really cost after resistances.
func hit(amount: float, col := RED) -> void:
	var big := amount >= 20.0
	flash(clampf(0.35 + amount / 60.0, 0.4, 1.0), col)
	Hazards.shake(clampf(4.0 + amount * 0.5, 5.0, 26.0))
	GameAudio.sfx("hurt_big" if big else "hurt", -3.0 if big else -5.0, 0.08, 0.08)
	var p := _player()
	if p == null:
		return
	_blink(p, 3 if big else 2)
	_number(p, amount, big)
	var c := Chips.new()
	c.amount = clampi(int(4 + amount * 0.4), 5, 20)
	p.get_parent().add_child(c)
	c.global_position = p.global_position + Vector2(0, -8)
	if big:
		_hit_stop()

## Damage per frame: adds up, and shows as one small hit every 0.7 s.
func drip(amount: float, col := RED) -> void:
	_acc += amount
	flash(0.3, col)
	if _acc_t > 0.0:
		return
	_acc_t = 0.7
	GameAudio.sfx("hurt_tick", -8.0, 0.1, 0.1)
	var p := _player()
	if p != null and _acc >= 0.5:
		_blink(p, 1)
		_number(p, _acc, false)
		_acc = 0.0

func _blink(p: Node2D, n: int) -> void:
	var s: Variant = p.get("sprite")
	if not (s is CanvasItem):
		return
	var tw := (s as CanvasItem).create_tween()
	for i in n:   # hard on/off, no fading
		tw.tween_property(s, "self_modulate", Color(1.0, 0.25, 0.25), 0.0)
		tw.tween_interval(0.07)
		tw.tween_property(s, "self_modulate", Color.WHITE, 0.0)
		tw.tween_interval(0.05)

func _number(p: Node2D, amount: float, big: bool) -> void:
	var n := Number.new()
	n.text = "-%d" % maxi(1, roundi(amount))
	n.big = big
	p.get_parent().add_child(n)
	n.global_position = p.global_position + Vector2(randf_range(-14, 14), -52)

func _hit_stop() -> void:
	if _stopping:
		return
	_stopping = true
	var was := Engine.time_scale
	Engine.time_scale = was * 0.08
	await get_tree().create_timer(0.07, true, false, true).timeout
	Engine.time_scale = was
	_stopping = false

func _process(d: float) -> void:
	_acc_t = maxf(0.0, _acc_t - d)
	_k = maxf(0.0, _k - d * 1.5)
	var live := GameManager.current_phase == GameManager.Phase.SURVIVE
	if not live:
		_acc = 0.0
	var low := live and BaseManager.health < 30.0 and BaseManager.health > 0.0
	var k := _k
	if low:   # close to death: the edges pulse with your heart
		_beat += d
		var per := lerpf(0.65, 1.1, BaseManager.health / 30.0)
		if _beat >= per:
			_beat = 0.0
			GameAudio.sfx("heartbeat", -6.0, 0.0, 0.2)
		k = maxf(k, 0.34 if _beat < 0.14 or (_beat > 0.22 and _beat < 0.32) else 0.24)
	_rect.visible = k > 0.02
	_mat.set_shader_parameter("k", snappedf(k, 0.02))

func clear() -> void:
	_k = 0.0
	_acc = 0.0

## "-20" that pops up over your head.
class Number extends Node2D:
	var text := ""
	var big := false
	var _t := 0.0
	func _ready() -> void:
		z_as_relative = false
		z_index = 310
	func _process(d: float) -> void:
		_t += d
		if _t > 0.9:
			queue_free()
		queue_redraw()
	func _draw() -> void:
		var f := GameFont.get_font()
		var fs := 26 if big else 18
		var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var y := -roundf(minf(_t * 5.0, 1.0) * 6.0 + _t * 4.0) * 4.0
		if _t > 0.7 and fmod(_t, 0.08) < 0.04:
			return
		for o in [Vector2(-3, 0), Vector2(3, 0), Vector2(0, -3), Vector2(0, 3)]:
			draw_string(f, Vector2(-w * 0.5, y) + o, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.1, 0.02, 0.05))
		draw_string(f, Vector2(-w * 0.5, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.96, 0.88) if _t < 0.08 else Color(1.0, 0.36, 0.32))

## Chips of suit knocked off you, on the 4 px grid.
class Chips extends Node2D:
	const COLS := [Color("e2eefa"), Color("c0cad8"), Color("d8323c"), Color("8a1626")]
	var amount := 8
	var _b: Array = []
	var _t := 0.0
	func _ready() -> void:
		z_as_relative = false
		z_index = 75
		for i in amount if GameSettings.particles_enabled() else 0:
			var a := randf() * TAU
			_b.append([Vector2.ZERO, Vector2(cos(a), sin(a) * 0.7) * randf_range(120, 320) + Vector2(0, -120), COLS.pick_random(), [4.0, 4.0, 8.0].pick_random()])
	func _process(d: float) -> void:
		_t += d
		for q in _b:
			q[1].y += 700.0 * d
			q[0] += q[1] * d
		if _t > 0.55:
			queue_free()
		queue_redraw()
	func _draw() -> void:
		for q in _b:
			draw_rect(Rect2(q[0].snapped(Vector2(4, 4)), Vector2(q[3], q[3]) if _t < 0.35 else Vector2(4, 4)), q[2])
