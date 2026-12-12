class_name ShaderFire
extends Node2D
## Procedural flame drawn by a canvas_item shader (scrolling fbm noise shaped into a tongue, banded into
## a few hot colours and snapped to the 4 px art grid). `intensity` 0..1 drives size + alpha, and
## fade_in()/fade_out() tween it so fires never pop on or off.
## Origin = bottom-centre of the flame.

const SHADER := """
shader_type canvas_item;
uniform float intensity = 1.0;
uniform float seed = 0.0;
uniform float px = 0.0625;   // UV size of one art pixel (snap)
float h(vec2 p){ return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float n(vec2 p){ vec2 i = floor(p); vec2 f = fract(p); f = f*f*(3.0-2.0*f);
	return mix(mix(h(i), h(i+vec2(1,0)), f.x), mix(h(i+vec2(0,1)), h(i+vec2(1,1)), f.x), f.y); }
float fbm(vec2 p){ float v = 0.0; float a = 0.5; for(int i=0;i<4;i++){ v += a*n(p); p *= 2.03; a *= 0.5; } return v; }
void fragment(){
	vec2 uv = floor(UV / px) * px + px * 0.5;
	float y = 1.0 - uv.y;                       // 0 bottom .. 1 top
	float t = TIME * 1.6 + seed * 13.0;
	float x = (uv.x - 0.5) * 2.0;
	x += (fbm(vec2(y * 3.0 - t * 0.6, seed)) - 0.5) * 0.6 * y;   // sway, more at the tip
	float body = 1.0 - smoothstep(0.0, 1.0, abs(x) / max(0.05, (1.0 - y) * 0.95));
	float noise = fbm(vec2(uv.x * 4.0, y * 3.0 - t * 2.2));
	float f = body * (noise * 1.25 + 0.25) - y * (1.15 - 0.35 * intensity);
	f *= intensity;
	if (f < 0.12) discard;
	vec3 c = f > 0.55 ? vec3(1.9, 1.7, 1.1) : (f > 0.36 ? vec3(1.8, 0.95, 0.25) : (f > 0.22 ? vec3(1.4, 0.42, 0.12) : vec3(0.7, 0.16, 0.08)));
	COLOR = vec4(c, clamp(intensity * 1.6, 0.0, 1.0));
}
"""
static var _shader: Shader

@export var size := Vector2(48, 64)
var intensity := 0.0:
	set(v):
		intensity = v
		if _mat != null:
			_mat.set_shader_parameter("intensity", v)
var _mat: ShaderMaterial
var _tw: Tween

func _ready() -> void:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = _shader
	_mat.set_shader_parameter("seed", randf() * 10.0)
	_mat.set_shader_parameter("px", 4.0 / maxf(size.x, 4.0))
	_mat.set_shader_parameter("intensity", intensity)
	material = _mat
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func _draw() -> void:
	draw_rect(Rect2(-size.x * 0.5, -size.y, size.x, size.y), Color.WHITE)

func fade_in(dur := 0.35, to := 1.0) -> void:
	_tween_to(to, dur)

func fade_out(dur := 0.7, free_after := true) -> void:
	_tween_to(0.0, dur)
	if free_after:
		_tw.tween_callback(queue_free)

func _tween_to(v: float, dur: float) -> void:
	if _tw != null and _tw.is_valid():
		_tw.kill()
	_tw = create_tween()
	_tw.tween_property(self, "intensity", v, dur).set_trans(Tween.TRANS_SINE)
