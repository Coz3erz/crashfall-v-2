class_name Breaker
extends StaticBody2D
## Breaker pole outside, right of the exit door (spawned by game.gd). Art: sprites/hazards/breaker*.
##
## During a Power Outage the beacon flashes red. Press interact at the box to start the reset:
## three switches, one second each (3 s total). A marker sweeps across each switch's gauge and you
## press interact while it is inside the green band to throw that switch. A miss shocks you and
## starts over from switch 1. Success calls Hazards.resolve_outage().

const PX := 4.0
const REACH := 120.0
const SWITCHES := 3
const SWEEP := 1.0              ## seconds per switch
const BAND := 0.30              ## green band width (0..1 of the gauge)
const GRACE := 0.07             ## invisible extra hit margin on each side of the band

var _t := 0.0
var _near := false
var _light: PointLight2D
var _game: Minigame
var anchor := Vector2.INF      ## global point on the base wall where the power cable goes in

func _ready() -> void:
	z_index = 1
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_to_group("breaker")
	var col := CollisionShape2D.new()
	var shape := RectangleShape2D.new()
	shape.size = Vector2(44, 20)
	col.shape = shape
	col.position = Vector2(0, 34)
	add_child(col)
	_light = PointLight2D.new()
	_light.texture = Polish.soft_tex
	_light.texture_scale = 1.1
	_light.position = Vector2(0, -172)
	_light.energy = 0.0
	add_child(_light)
	Hazards.breaker = self

func _exit_tree() -> void:
	if Hazards.breaker == self:
		Hazards.breaker = null

func busy() -> bool:
	return is_instance_valid(_game)

func cancel() -> void:
	if is_instance_valid(_game):
		_game.close(false)

func _player() -> Node2D:
	return get_tree().get_first_node_in_group("player") as Node2D

func _process(delta: float) -> void:
	_t += delta
	var p := _player()
	var dd: float = p.global_position.distance_to(global_position + Vector2(0, 30)) if p != null and p.is_outside else INF
	_near = dd <= REACH and (not BaseManager.outage or Field.claim(self, dd))
	var fault := BaseManager.outage
	_light.color = Color(1.0, 0.2, 0.15) if fault else Color(0.4, 1.0, 0.5)
	_light.energy = (1.3 if fmod(_t, 0.6) < 0.3 else 0.25) if fault else 0.45
	queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if not BaseManager.outage or not _near or busy() or not event.is_action_pressed("interact"):
		return
	var p := _player()
	if p == null or p.input_locked or GameManager.current_phase != GameManager.Phase.SURVIVE:
		return
	get_viewport().set_input_as_handled()
	_game = Minigame.new()
	_game.box = self
	get_tree().current_scene.add_child(_game)

func _draw() -> void:
	var tex := PixelKit.tex("breaker")
	var glow := PixelKit.tex("breaker_glow")
	var fault := BaseManager.outage
	var f := 0 if fault else 1
	_draw_cable(fault)
	var r := Rect2(-48, -180, 96, 224)
	if tex != null:
		draw_texture_rect_region(tex, r, Rect2(f * 24, 0, 24, 56))
	if glow != null:
		var on := (fmod(_t, 0.6) < 0.3) if fault else true
		draw_texture_rect_region(glow, r, Rect2(f * 24, 0, 24, 56), Color(1.8, 1.6, 1.6) if on else Color(0.5, 0.5, 0.5))
	if not fault or busy():
		return
	var bob := PX if fmod(_t, 0.8) < 0.4 else 0.0
	if _near:
		PixelKit.plate(self, Vector2(0, -232 - bob), "%s  RESET BREAKER" % InputSupport.label("interact"), Color(1.0, 0.45, 0.32))
	else:
		PixelKit.arrow_down(self, Vector2(0, -192 - bob), Color(1.0, 0.35, 0.25))

## Sagging pixel power line from the crossarm insulator to the base wall. Sparks while the grid is down.
func _draw_cable(fault: bool) -> void:
	if anchor == Vector2.INF:
		return
	var a := Vector2(-42, -166)
	var b := to_local(anchor)
	var n := int(a.distance_to(b) / PX)
	var spark := -1
	if fault and fmod(_t, 1.3) < 0.12:
		spark = int(fmod(_t * 7.0, 1.0) * n)
	for i in n + 1:
		var k := float(i) / maxf(1.0, n)
		var p := a.lerp(b, k) + Vector2(0, sin(k * PI) * 26.0)
		var q := p.snapped(Vector2(PX, PX))
		draw_rect(Rect2(q + Vector2(PX, PX), Vector2(PX, PX)), Color(0, 0, 0, 0.25))
		draw_rect(Rect2(q, Vector2(PX, PX)), Color("1b1d2b"))
		if absi(i - spark) <= 1 and spark >= 0:
			draw_rect(Rect2(q - Vector2(0, PX), Vector2(PX, PX)), Color(1.8, 1.6, 0.8))
	var e := b.snapped(Vector2(PX, PX))
	draw_rect(Rect2(e - Vector2(PX * 2, PX * 2), Vector2(PX * 4, PX * 4)), Color("0c0e18"))   # wall gland
	draw_rect(Rect2(e - Vector2(PX, PX), Vector2(PX * 2, PX * 2)), Color("596277"))

# ==================================================================
## The 3-second switch minigame (screen space, pixel panel). Gameplay keeps running behind it.
class Minigame extends CanvasLayer:
	const S := 4.0
	var box: Breaker
	var idx := 0
	var k := 0.0                 # marker position 0..1 on the current switch
	var bands: Array[float] = []
	var thrown: Array[bool] = []
	var flash := 0.0
	var flash_col := Color.WHITE
	var done := false
	var _t := 0.0
	var _ui: Control
	var band := BAND

	func _ready() -> void:
		layer = 70
		band = BAND * (1.3 if Journal.lesson("breaker_feel") else 1.0)
		_ui = Control.new()
		_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ui.draw.connect(_draw_ui)
		add_child(_ui)
		_reset()
		var p := box._player()
		if p != null:
			p.set_input_locked(true)
		GameAudio.sfx("breaker_flip", -10.0, 0.05, 0.0)

	func _reset() -> void:
		idx = 0
		k = 0.0
		bands.clear()
		thrown.clear()
		for i in SWITCHES:
			bands.append(randf_range(0.34, 0.92 - band))
			thrown.append(false)

	func close(success: bool) -> void:
		if done:
			return
		done = true
		var p := box._player() if is_instance_valid(box) else null
		if p != null:
			p.set_input_locked(false)
		if success:
			GameAudio.sfx("reboot", -3.0, 0.0, 0.0)
			Hazards.resolve_outage()
		var tw := create_tween()
		tw.tween_property(_ui, "modulate:a", 0.0, 0.35 if success else 0.15).set_delay(0.45 if success else 0.0)
		tw.tween_callback(queue_free)

	func _miss() -> void:
		GameAudio.sfx("breaker_zap", -4.0, 0.05, 0.0)
		Hazards.shock()
		flash = 1.0
		flash_col = Color(1.0, 0.3, 0.2)
		_reset()

	func _process(delta: float) -> void:
		_t += delta
		flash = maxf(0.0, flash - delta * 3.0)
		if done or get_tree().paused:
			_ui.queue_redraw()
			return
		if not BaseManager.outage or GameManager.current_phase != GameManager.Phase.SURVIVE:
			close(false)
			return
		k += delta / SWEEP
		if k >= 1.0:
			_miss()
		_ui.queue_redraw()

	func _input(event: InputEvent) -> void:
		if done or get_tree().paused:
			return
		if event.is_action_pressed("ui_cancel") or (event is InputEventKey and event.pressed and event.keycode == KEY_BACKSPACE):
			get_viewport().set_input_as_handled()
			close(false)
			return
		var space: bool = event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_SPACE or event.physical_keycode == KEY_SPACE)
		if not space and (not event.is_action_pressed("interact") or event.is_echo()):
			return
		get_viewport().set_input_as_handled()
		if k >= bands[idx] - GRACE and k <= bands[idx] + band + GRACE:
			thrown[idx] = true
			GameAudio.sfx("breaker_flip", -4.0, 0.06, 0.0)
			flash = 0.6
			flash_col = Color(0.5, 1.0, 0.6)
			idx += 1
			k = 0.0
			if idx >= SWITCHES:
				close(true)
		else:
			_miss()

	func _r(x: float, y: float, w: float, h: float, c: Color) -> void:
		_ui.draw_rect(Rect2(x, y, w, h), c)

	func _draw_ui() -> void:
		var vs := _ui.size
		var w := 96.0 * S
		var h := 58.0 * S
		var x0 := snappedf((vs.x - w) * 0.5, S)
		var y0 := snappedf(vs.y - h - 150.0, S)
		var f := GameFont.get_font()
		var amber := Color(1.0, 0.82, 0.35)
		# frame
		_r(x0 + S, y0 + S, w, h, Color(0, 0, 0, 0.6))
		_r(x0 - S, y0 - S, w + S * 2, h + S * 2, Color("0c0e18"))
		_r(x0, y0, w, h, Color("262938"))
		_r(x0, y0, w, S, Color("596277"))
		_r(x0 + S * 2, y0 + S * 2, w - S * 4, S * 7, Color("1b1d2b"))
		_ui.draw_string(f, Vector2(x0 + S * 4, y0 + S * 7.5), "BREAKER RESET", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, amber)
		var key := InputSupport.label("interact")
		var tip := "Press %s or SPACE in the green" % key
		# three switch columns
		for i in SWITCHES:
			var cx := x0 + S * (8 + i * 28)
			var cy := y0 + S * 12
			var active := i == idx and not done
			_r(cx, cy, S * 24, S * 40, Color("1b1d2b") if not active else Color("343849"))
			_r(cx, cy, S * 24, S, Color("454b60") if not active else amber)
			# lever slot + lever
			_r(cx + S * 9, cy + S * 3, S * 6, S * 18, Color("0c0e18"))
			var up := thrown[i]
			var ly := cy + S * (4 if up else 14)
			_r(cx + S * 8, ly, S * 8, S * 6, Color("a5b0c2"))
			_r(cx + S * 8, ly, S * 8, S, Color("cbd4e0"))
			_r(cx + S * 8, ly + S * 5, S * 8, S, Color("596277"))
			# LED
			var led := Color(0.45, 1.6, 0.6) if up else (Color(1.6, 0.35, 0.25) if fmod(_t, 0.5) < 0.25 or not active else Color(0.4, 0.1, 0.1))
			_r(cx + S * 2, cy + S * 3, S * 3, S * 3, led)
			# gauge with band + sweeping marker
			var gx := cx + S * 2
			var gy := cy + S * 26
			var gw := S * 20
			_r(gx - S, gy - S, gw + S * 2, S * 6, Color("0c0e18"))
			_r(gx, gy, gw, S * 4, Color("262938"))
			var b0 := snappedf(gx + bands[i] * gw, S)
			_r(b0, gy, snappedf(band * gw, S), S * 4, Color(0.3, 0.9, 0.45) if not up else Color(0.25, 0.55, 0.3))
			if active:
				var mx := snappedf(gx + clampf(k, 0.0, 1.0) * gw, S)
				_r(mx - S, gy - S * 2, S * 2, S * 8, Color(1.0, 0.95, 0.75))
			var lab := "%d" % (i + 1)
			_ui.draw_string(f, Vector2(cx + S * 10, cy + S * 38), lab, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, amber if active else Color(0.6, 0.65, 0.75))
		if flash > 0.0:
			_r(x0, y0, w, h, Color(flash_col.r, flash_col.g, flash_col.b, flash * 0.35))
		# instructions on their own rows under the panel, centred, never over the title
		var cancel := "Backspace / B  step away"
		var tfs := Diagram.fit_size(f, tip, w, 20.0, 14, 9)
		var tw := f.get_string_size(tip, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs).x
		_ui.draw_string(f, Vector2(x0 + (w - tw) * 0.5, y0 + h + S * 7), tip, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs, Color(0.85, 0.9, 1.0))
		var cw := f.get_string_size(cancel, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		_ui.draw_string(f, Vector2(x0 + (w - cw) * 0.5, y0 + h + S * 12), cancel, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.75, 0.8, 0.9, 0.7))
