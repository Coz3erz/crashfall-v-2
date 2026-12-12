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
## Normal / High: smooth fire built like the cutscene sun (domain-warped fbm, white-hot core ->
## gold -> orange -> deep red edges, additive glow and rising licks). Low keeps the pixel shader above.
const REAL_SHADER := """
shader_type canvas_item;
render_mode blend_add;
uniform float intensity = 1.0;
uniform float seed = 0.0;
uniform int octaves = 5;
float hash21(vec2 p){ vec3 p3 = fract(vec3(p.xyx) * 0.1031); p3 += dot(p3, p3.yzx + 33.33); return fract((p3.x + p3.y) * p3.z); }
float noise(vec2 p){ vec2 i = floor(p); vec2 f = fract(p); vec2 u = f*f*(3.0-2.0*f);
	return mix(mix(hash21(i), hash21(i+vec2(1,0)), u.x), mix(hash21(i+vec2(0,1)), hash21(i+vec2(1,1)), u.x), u.y); }
float fbm(vec2 p){ float v = 0.0; float a = 0.5; for (int i = 0; i < 6; i++){ if (i >= octaves) break; v += a*noise(p); p = p*2.03 + vec2(3.1, 7.3); a *= 0.5; } return v; }
void fragment(){
	vec2 uv = UV;
	float y = 1.0 - uv.y;
	float t = TIME + seed * 17.0;
	// domain warp (the sun's surface trick) so licks curl instead of scrolling straight up
	vec2 q = vec2(fbm(vec2(uv.x * 3.0, y * 2.0 - t * 1.3)), fbm(vec2(uv.x * 3.0 + 5.2, y * 2.0 - t * 1.1)));
	float n = fbm(vec2(uv.x * 4.0, y * 3.0 - t * 2.6) + q * 1.6);
	float x = (uv.x - 0.5) * 2.0 + (q.x - 0.5) * 0.5 * y;
	float width = mix(0.95, 0.12, pow(y, 0.8));
	float shape = 1.0 - smoothstep(width * 0.55, width, abs(x));
	float base = smoothstep(0.0, 0.08, y);
	float f = shape * base * (n * 1.5 - y * (1.25 - 0.4 * intensity));
	f *= intensity;
	f = clamp(f, 0.0, 1.0);
	vec3 deep = vec3(0.55, 0.06, 0.02);
	vec3 orange = vec3(1.0, 0.42, 0.08);
	vec3 gold = vec3(1.0, 0.82, 0.38);
	vec3 core = vec3(1.0, 0.98, 0.9);
	vec3 c = mix(deep, orange, smoothstep(0.05, 0.3, f));
	c = mix(c, gold, smoothstep(0.3, 0.55, f));
	c = mix(c, core, smoothstep(0.6, 0.85, f));
	float glow = shape * base * 0.18 * intensity * (1.0 - y);   // soft heat bloom around the flame
	COLOR = vec4(c * (f * 1.6 + glow), 1.0);
}
"""
static var _shader: Shader
static var _real: Shader
var _is_real := false

@export var size := Vector2(48, 64)
var intensity := 0.0:
	set(v):
		intensity = v
		if _mat != null:
			_mat.set_shader_parameter("intensity", v)
var _mat: ShaderMaterial
var _tw: Tween

func _ready() -> void:
	_is_real = GameSettings.graphics_quality() != "Low"
	if _is_real:
		if _real == null:
			_real = Shader.new()
			_real.code = REAL_SHADER
		_mat = ShaderMaterial.new()
		_mat.shader = _real
		_mat.set_shader_parameter("octaves", 6 if GameSettings.graphics_quality() == "High" else 4)
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	else:
		if _shader == null:
			_shader = Shader.new()
			_shader.code = SHADER
		_mat = ShaderMaterial.new()
		_mat.shader = _shader
	_mat.set_shader_parameter("seed", randf() * 10.0)
	_mat.set_shader_parameter("px", 4.0 / maxf(size.x, 4.0))
	_mat.set_shader_parameter("intensity", intensity)
	material = _mat
	if not _is_real:
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func _draw() -> void:
	# real fire gets a taller, wider canvas so the licks and glow have room
	var sz := size * (Vector2(1.5, 1.35) if _is_real else Vector2.ONE)
	draw_rect(Rect2(-sz.x * 0.5, -sz.y, sz.x, sz.y), Color.WHITE)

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
