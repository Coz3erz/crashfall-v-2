class_name RepairKit
extends CanvasLayer
## REPAIR KIT: press interact next to a broken machine and a small random timing game opens at the
## bottom of the screen. Every machine in reach is repaired by the same session (two broken machines
## standing close together get fixed together, each at its own fix_time pace).
##
## Balance (all numbers in "work seconds": a machine needs `fix_time` of work, 2 s or 4 s):
##   passive   PASSIVE work/s just for being in reach with the kit open (nobody gets stuck)
##   GOOD hit  GOOD_WORK x streak bonus     PERFECT hit  PERFECT_WORK x streak bonus
##   streak bonus +10% per hit in a row, up to +50%.  A miss: streak reset + STUN (inputs ignored,
##   passive paused). Progress is never taken away. Mashing does nothing but miss.
## Rough results: idle ~3x fix_time, average ~1.1x fix_time, skilled ~0.6x fix_time.
##
## Input: key games use interact / SPACE / left click (tap on touch), mouse games use the mouse (or
## touch). Gamepad players never get the mouse games. Movement is NOT locked: walk out of reach for
## more than OUT_GRACE seconds and the kit closes (progress stays on the machine).
## Backspace / gamepad B puts the kit away.

const PASSIVE := 0.3
const GOOD_WORK := 0.45
const PERFECT_WORK := 0.7
const STUN := 0.35
const INTRO := 0.3
const OUT_GRACE := 1.0
const PW := 416.0
const PH := 236.0
const AREA := Vector2(392, 130)
const C_EDGE := Color("0c0e18")
const C_BODY := Color("262938")
const C_DARK := Color("161824")
const C_AMBER := Color(1.0, 0.82, 0.35)
const C_CREAM := Color(1.0, 0.95, 0.84)
const C_RED := Color(1.0, 0.35, 0.28)
const C_GREEN := Color(0.4, 1.0, 0.55)
const C_MUTED := Color(0.6, 0.65, 0.78)

static var active: RepairKit
static var _last_game := ""

var player: Node2D
var targets: Array = []
var touched: Array = []
var game: Game
var streak := 0
var best := 0
var perfects := 0
var repaired: Array[String] = []
var stun := 0.0
var t := 0.0
var out_t := 0.0
var done := false
var flash := 0.0
var flash_col := Color.WHITE
var pops: Array = []
var _ui: Control
var _area_pos := Vector2.ZERO
var _panel := Rect2()

static func is_open() -> bool:
	return is_instance_valid(active) and not active.done

static func works_on(m: Node) -> bool:
	return is_open() and active.targets.has(m)

## Opens the kit for every broken machine in reach. False if there is nothing to fix or it is open.
static func open_for(p: Node2D) -> bool:
	if is_open() or p == null:
		return false
	var scene := p.get_tree().current_scene
	if scene == null:
		return false
	var kit := RepairKit.new()
	kit.player = p
	if kit._find_targets().is_empty():
		kit.free()
		return false
	scene.add_child(kit)
	return true

func _find_targets() -> Array:
	var out: Array = []
	if not is_instance_valid(player):
		return out
	for m in BaseManager.active_modules:
		if is_instance_valid(m) and m.is_broken and not m.requires_external_reset() \
				and m.get_center().distance_to(player.global_position) <= m.interact_radius():
			out.append(m)
	return out

func _ready() -> void:
	layer = 70
	active = self
	_ui = Control.new()
	_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.draw.connect(_draw_ui)
	add_child(_ui)
	targets = _find_targets()
	touched = targets.duplicate()
	_pick_game()
	GameAudio.sfx("ratchet", -8.0, 0.1, 0.0)

func _exit_tree() -> void:
	if active == self:
		active = null

func _pick_game() -> void:
	var pool: Array[String] = ["sweet", "dial", "torque", "vent", "splice", "pulse"]
	if InputSupport.device_kind != "gamepad":
		pool.append_array(["snuff", "reroute"])
	if pool.size() > 1:
		pool.erase(_last_game)
	var id: String = pool.pick_random()
	_last_game = id
	match id:
		"sweet": game = SweetSpot.new()
		"dial": game = Dial.new()
		"torque": game = Torque.new()
		"vent": game = Vent.new()
		"splice": game = Splice.new()
		"pulse": game = Pulse.new()
		"snuff": game = Snuff.new()
		_: game = Reroute.new()
	game.kit = self
	game.A = AREA
	game.sp = 1.0 + 0.03 * float(maxi(GameManager.current_sol, 1) - 1)
	game.win = 1.25 if Journal.lesson("steady_hands") else 1.0
	game.setup()

func _player_ok() -> bool:
	return is_instance_valid(player) and bool(player.is_active) and not bool(player.input_locked) \
		and not bool(player.is_build_mode) and player.current_wire == null

func _process(delta: float) -> void:
	for i in range(pops.size() - 1, -1, -1):
		pops[i]["age"] = float(pops[i]["age"]) + delta
		if float(pops[i]["age"]) > 0.6:
			pops.remove_at(i)
	_ui.queue_redraw()
	if done:
		return
	t += delta
	flash = maxf(0.0, flash - delta * 3.0)
	stun = maxf(0.0, stun - delta)
	if not _player_ok():
		close()
		return
	targets = _find_targets()
	for m in targets:
		if not touched.has(m):
			touched.append(m)
	var left := touched.filter(func(m: Variant) -> bool: return is_instance_valid(m) and m.is_broken)
	if left.is_empty():
		close()
		return
	if targets.is_empty():
		out_t += delta
		if out_t >= OUT_GRACE:
			close()
		return
	out_t = 0.0
	if t <= INTRO:
		return
	if stun > 0.0:
		return   # a miss freezes the game briefly: no chain of misses while the hands shake
	_work(PASSIVE * delta)
	game.t += delta
	game.tick(delta)

func _work(w: float) -> void:
	for m in targets.duplicate():
		if not is_instance_valid(m) or not m.is_broken:
			continue
		m.fix_progress = minf(100.0, m.fix_progress + w * 100.0 / maxf(m.fix_time, 0.1))
		if m.fix_progress >= 100.0:
			repaired.append(_nice_name(m))
			m.repair_module()
			Journal.stat("repairs")

static func _nice_name(m: Node) -> String:
	var it := ShopCatalog.by_id(str(m.module_name))
	return it.name if it != null else str(m.module_name)

## Called by the games. q: 0 miss, 1 good, 2 perfect. `at` is local to the play area.
func result(q: int, at: Vector2) -> void:
	if done or t <= INTRO or targets.is_empty() or stun > 0.0:
		return
	var p := _area_pos + at
	if q <= 0:
		streak = 0
		stun = STUN
		flash = 0.8
		flash_col = C_RED
		pops.append({"text": "MISS", "col": C_RED, "pos": p, "age": 0.0})
		GameAudio.sfx("unpowered", -12.0, 0.05, 0.0)
		return
	streak += 1
	best = maxi(best, streak)
	if q >= 2:
		perfects += 1
	var cap := 10 if Journal.lesson("in_the_zone") else 5
	_work((PERFECT_WORK if q >= 2 else GOOD_WORK) * (1.0 + minf(streak - 1, cap) * 0.1))
	pops.append({"text": "PERFECT" if q >= 2 else "GOOD", "col": Color(0.55, 1.0, 1.0) if q >= 2 else C_GREEN, "pos": p, "age": 0.0})
	GameAudio.sfx("breaker_flip" if q >= 2 else "ratchet", -8.0, 0.08, 0.0)
	flash = 0.45
	flash_col = C_GREEN
	if best >= 5:
		Journal.trigger("event:streak5")

func close() -> void:
	if done:
		return
	done = true
	if active == self:
		active = null
	if not repaired.is_empty():
		var body := ", ".join(repaired)
		if perfects > 0 or best > 1:
			body += "\n%d perfect   best streak x%d" % [perfects, best]
		Notify.push("REPAIRED", body, "good")
	if perfects > 0:
		Journal.stat("perfects", perfects)
	Journal.stat_max("best_streak", best)
	var tw := create_tween()
	tw.tween_property(_ui, "modulate:a", 0.0, 0.2)
	tw.tween_callback(queue_free)

func _input(event: InputEvent) -> void:
	if done or get_tree().paused:
		return
	if (event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_BACKSPACE) \
			or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B):
		get_viewport().set_input_as_handled()
		close()
		return
	var press := false
	var click := Vector2.INF
	if InputSupport.device_kind == "touch":
		if event is InputEventScreenTouch and event.pressed:
			if not _panel.has_point(event.position):
				return   # joystick / other buttons: not a repair input
			press = true
			click = event.position
		elif event.is_action_pressed("interact"):
			get_viewport().set_input_as_handled()   # the on-screen button also sends a touch: count it once
			return
	else:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			press = true
			click = event.position
		elif event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_SPACE or event.physical_keycode == KEY_SPACE):
			press = true
		elif event.is_action_pressed("interact") and not event.is_echo():
			press = true
	if not press:
		return
	get_viewport().set_input_as_handled()
	if t <= INTRO or stun > 0.0 or targets.is_empty():
		return
	if game.mouse:
		if click != Vector2.INF:
			game.click(click - _area_pos)
	else:
		game.press()

func _press_word() -> String:
	match InputSupport.device_kind:
		"touch":
			return "TAP"
		"gamepad":
			return InputSupport.label("interact")
	return "%s / SPACE" % InputSupport.label("interact")

# ------------------------------------------------------------------ drawing
func _r(x: float, y: float, w: float, h: float, c: Color) -> void:
	_ui.draw_rect(Rect2(x, y, w, h), c)

func _draw_ui() -> void:
	if game == null:
		return
	var vs := _ui.size
	var f := GameFont.get_font()
	var x0 := snappedf((vs.x - PW) * 0.5, 4.0)
	var y0 := snappedf(vs.y - PH - 118.0, 4.0)
	_area_pos = Vector2(x0 + 12.0, y0 + 44.0)
	_panel = Rect2(x0, y0, PW, PH)
	# frame
	_r(x0 + 4, y0 + 4, PW, PH, Color(0, 0, 0, 0.6))
	_r(x0 - 4, y0 - 4, PW + 8, PH + 8, C_EDGE)
	_r(x0, y0, PW, PH, C_BODY)
	_r(x0, y0, PW, 4, Color("596277"))
	_r(x0 + 8, y0 + 8, PW - 16, 28, C_DARK)
	_ui.draw_string(f, Vector2(x0 + 16, y0 + 28), game.title, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, C_AMBER)
	if streak > 1:
		var st := "STREAK x%d" % streak
		var sw := f.get_string_size(st, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		_ui.draw_string(f, Vector2(x0 + PW - 16 - sw, y0 + 27), st, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.55, 1.0, 1.0))
	# play area
	var a := Rect2(_area_pos, AREA)
	_r(a.position.x - 4, a.position.y - 4, a.size.x + 8, a.size.y + 8, C_EDGE)
	_r(a.position.x, a.position.y, a.size.x, a.size.y, Color(0.06, 0.065, 0.1))
	game.draw(_ui, a.position)
	if t <= INTRO or targets.is_empty() or stun > 0.0:
		_r(a.position.x, a.position.y, a.size.x, a.size.y, Color(0.02, 0.02, 0.05, 0.55 if targets.is_empty() else 0.3))
	if targets.is_empty() and not done:
		var msg := "GET CLOSER"
		var mw := f.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		_ui.draw_string(f, a.position + Vector2((a.size.x - mw) * 0.5, a.size.y * 0.5 + 8), msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, C_RED)
	# machine progress bars (one per machine this session works on)
	var list := touched.filter(func(m: Variant) -> bool: return is_instance_valid(m))
	var n := maxi(1, list.size())
	var bw := (PW - 24.0 - 8.0 * (n - 1)) / n
	var by := y0 + 44.0 + AREA.y + 10.0
	for i in list.size():
		var m: Node = list[i]
		var bx := x0 + 12.0 + i * (bw + 8.0)
		var fixed: bool = not m.is_broken
		var k := 1.0 if fixed else clampf(m.fix_progress / 100.0, 0.0, 1.0)
		var lab := "%s  %s" % [_nice_name(m).to_upper(), "OK" if fixed else "%d%%" % int(k * 100.0)]
		var fs := Diagram.fit_size(f, lab, bw, 16.0, 11, 8)
		var on := targets.has(m) or fixed
		_ui.draw_string(f, Vector2(bx, by + 12), lab, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, C_CREAM if on else C_MUTED)
		_r(bx, by + 18, bw, 12, C_EDGE)
		_r(bx + 2, by + 20, (bw - 4) * k, 8, C_GREEN if on else C_MUTED)
	if flash > 0.0:
		_r(x0, y0, PW, PH, Color(flash_col.r, flash_col.g, flash_col.b, flash * 0.22))
	for p in pops:
		var age := float(p["age"])
		var txt := str(p["text"])
		var tw := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		var pos: Vector2 = p["pos"] + Vector2(-tw * 0.5, -18.0 - age * 40.0)
		var c: Color = p["col"]
		_ui.draw_string(f, pos + Vector2(2, 2), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0, 0, 0, 1.0 - age / 0.6))
		_ui.draw_string(f, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(c.r, c.g, c.b, 1.0 - age / 0.6))
	# instructions under the panel, centred, never on top of anything
	var verb := ("TAP" if InputSupport.device_kind == "touch" else "CLICK") if game.mouse else _press_word()
	var hint := "%s %s" % [verb, game.hint_text]
	var hfs := Diagram.fit_size(f, hint, PW, 20.0, 14, 9)
	var hw := f.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, hfs).x
	_ui.draw_string(f, Vector2(x0 + (PW - hw) * 0.5, y0 + PH + 26), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, hfs, C_CREAM)
	var sub := "Hit it right to repair faster   -   Backspace / B  put away"
	var sfs := Diagram.fit_size(f, sub, PW, 16.0, 11, 8)
	var sw2 := f.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs).x
	_ui.draw_string(f, Vector2(x0 + (PW - sw2) * 0.5, y0 + PH + 46), sub, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs, Color(C_MUTED, 0.85))

# ================================================================== the minigames
## Base: everything is in play-area local coordinates (0,0)-(A). Drawing gets the area origin `o`.
class Game extends RefCounted:
	const EDGE := Color("0c0e18")
	const TRACK := Color("262938")
	const ZONE := Color(0.3, 0.9, 0.45)
	const PERF := Color(0.65, 1.0, 0.85)
	const CREAM := Color(1.0, 0.95, 0.84)
	const HOT := Color(1.0, 0.6, 0.25)
	const AMBER := Color(1.0, 0.82, 0.35)
	var kit: RepairKit
	var A := Vector2(392, 130)
	var sp := 1.0      ## speed (rises a little each day)
	var win := 1.0     ## timing window scale (journal lesson "steady hands")
	var t := 0.0
	var title := ""
	var hint_text := ""
	var mouse := false
	func setup() -> void: pass
	func tick(_d: float) -> void: pass
	func press() -> void: pass
	func click(_p: Vector2) -> void: pass
	func draw(_ci: CanvasItem, _o: Vector2) -> void: pass

## 1. A marker sweeps back and forth, press in the green.
class SweetSpot extends Game:
	var k := 0.0
	var dir := 1.0
	var zc := 0.6
	func setup() -> void:
		title = "CALIBRATE"
		hint_text = "when the marker is in the green"
		zc = randf_range(0.35, 0.8)
	func zw() -> float:
		return 0.2 * win
	func tick(d: float) -> void:
		k += dir * d * 1.1 * sp
		if k > 1.0:
			k = 2.0 - k
			dir = -1.0
		elif k < 0.0:
			k = -k
			dir = 1.0
	func press() -> void:
		var dd := absf(k - zc)
		var at := Vector2(20.0 + k * (A.x - 40.0), A.y * 0.5)
		if dd <= zw() * 0.5 + 0.02:
			kit.result(2 if dd <= zw() * 0.15 else 1, at)
			var nz := zc
			for i in 10:
				nz = randf_range(0.1 + zw() * 0.5, 0.9 - zw() * 0.5)
				if absf(nz - k) > 0.3:
					break
			zc = nz
		else:
			kit.result(0, at)
	func draw(ci: CanvasItem, o: Vector2) -> void:
		var x0 := o.x + 20.0
		var w := A.x - 40.0
		var y := o.y + A.y * 0.5 - 14.0
		ci.draw_rect(Rect2(x0 - 4, y - 4, w + 8, 36), EDGE)
		ci.draw_rect(Rect2(x0, y, w, 28), TRACK)
		ci.draw_rect(Rect2(x0 + (zc - zw() * 0.5) * w, y, zw() * w, 28), ZONE)
		var pw := zw() * 0.3 * w
		ci.draw_rect(Rect2(x0 + zc * w - pw * 0.5, y, pw, 28), PERF)
		var inside := absf(k - zc) <= zw() * 0.5
		ci.draw_rect(Rect2(x0 + k * w - 3, y - 10, 6, 48), PERF if inside else CREAM)

## 2. A needle spins round a dial, press as it crosses the green arc. It reverses after each hit.
class Dial extends Game:
	var a := 0.0
	var dir := 1.0
	var ac := 0.0
	const R := 46.0
	func setup() -> void:
		title = "PRESSURE DIAL"
		hint_text = "when the needle is in the green"
		a = randf() * TAU
		ac = a + PI
	func aw() -> float:
		return 0.95 * win
	func tick(d: float) -> void:
		a += dir * TAU * 0.8 * sp * d
	func press() -> void:
		var diff := absf(wrapf(a - ac, -PI, PI))
		var at := A * 0.5 + Vector2(cos(a), sin(a)) * R
		if diff <= aw() * 0.5 + 0.07:
			kit.result(2 if diff <= aw() * 0.15 else 1, at)
			dir = -dir
			ac = a + dir * randf_range(1.8, 4.0)
		else:
			kit.result(0, at)
	func draw(ci: CanvasItem, o: Vector2) -> void:
		var c := o + A * 0.5
		ci.draw_arc(c, R, 0.0, TAU, 48, EDGE, 18.0)
		ci.draw_arc(c, R, 0.0, TAU, 48, TRACK, 12.0)
		ci.draw_arc(c, R, ac - aw() * 0.5, ac + aw() * 0.5, 16, ZONE, 12.0)
		ci.draw_arc(c, R, ac - aw() * 0.15, ac + aw() * 0.15, 8, PERF, 12.0)
		var inside := absf(wrapf(a - ac, -PI, PI)) <= aw() * 0.5
		ci.draw_line(c, c + Vector2(cos(a), sin(a)) * (R + 12.0), PERF if inside else CREAM, 5.0)
		ci.draw_rect(Rect2(c - Vector2(6, 6), Vector2(12, 12)), CREAM)

## 3. A ring closes in on a target band, press while it is inside the band.
class Torque extends Game:
	var p := Vector2.ZERO
	var r := -1.0
	var wait := 0.0
	const R0 := 24.0
	const R1 := 86.0
	func setup() -> void:
		title = "TORQUE"
		hint_text = "when the closing ring is on the green"
		_spawn()
	func tol() -> float:
		return 8.0 * win
	func _spawn() -> void:
		p = Vector2(randf_range(70.0, A.x - 70.0), A.y * 0.5)
		r = R1
	func tick(d: float) -> void:
		if wait > 0.0:
			wait -= d
			if wait <= 0.0:
				_spawn()
			return
		r -= d * R1 * sp / 1.05
		if r < R0 - tol() - 2.0:
			kit.result(0, p)
			r = -1.0
			wait = 0.15
	func press() -> void:
		if wait > 0.0 or r < 0.0:
			return
		var dd := absf(r - R0)
		kit.result((2 if dd <= tol() * 0.4 else 1) if dd <= tol() + 2.0 else 0, p)
		r = -1.0
		wait = 0.15
	func draw(ci: CanvasItem, o: Vector2) -> void:
		var c := o + p
		ci.draw_arc(c, R0, 0.0, TAU, 40, ZONE, tol() * 2.0)
		ci.draw_arc(c, R0, 0.0, TAU, 40, PERF, tol() * 0.8)
		ci.draw_rect(Rect2(c - Vector2(4, 4), Vector2(8, 8)), EDGE)
		if r > 0.0:
			var inside := absf(r - R0) <= tol()
			ci.draw_arc(c, r, 0.0, TAU, 48, PERF if inside else CREAM, 4.0)

## 4. Pressure climbs faster and faster, vent it while it is in the green (it bursts at the top).
class Vent extends Game:
	var lv := 0.0
	var v := 0.0
	var lo := 0.6
	var wait := 0.0
	func setup() -> void:
		title = "VENT PRESSURE"
		hint_text = "when the level is in the green"
		_reset()
	func bw() -> float:
		return 0.17 * win
	func _reset() -> void:
		lv = 0.0
		v = 0.25 * sp
		lo = randf_range(0.5, 0.86 - bw())
	func _at() -> Vector2:
		return Vector2(A.x * 0.5, A.y - 10.0 - lv * (A.y - 20.0))
	func tick(d: float) -> void:
		if wait > 0.0:
			wait -= d
			if wait <= 0.0:
				_reset()
			return
		v += 1.3 * sp * d
		lv += v * d
		if lv >= 1.0:
			lv = 1.0
			kit.result(0, _at())
			wait = 0.25
	func press() -> void:
		if wait > 0.0:
			return
		var dd := absf(lv - (lo + bw() * 0.5))
		kit.result((2 if dd <= bw() * 0.15 else 1) if dd <= bw() * 0.5 + 0.02 else 0, _at())
		wait = 0.18
	func draw(ci: CanvasItem, o: Vector2) -> void:
		var x := o.x + A.x * 0.5 - 60.0
		var top := o.y + 10.0
		var h := A.y - 20.0
		ci.draw_rect(Rect2(x - 4, top - 4, 128, h + 8), EDGE)
		ci.draw_rect(Rect2(x, top, 120, h), TRACK)
		var inside := lv >= lo and lv <= lo + bw()
		ci.draw_rect(Rect2(x, top + h * (1.0 - lv), 120, h * lv), Color(0.35, 0.75, 1.0, 0.85) if not inside else Color(0.5, 1.0, 0.8, 0.9))
		var zy := top + h * (1.0 - lo - bw())
		ci.draw_rect(Rect2(x - 12, zy, 8, h * bw()), ZONE)
		ci.draw_rect(Rect2(x + 124, zy, 8, h * bw()), ZONE)
		ci.draw_rect(Rect2(x, zy, 120, h * bw()), Color(ZONE, 0.28))
		ci.draw_rect(Rect2(x, top + h * (1.0 - lo - bw() * 0.575), 120, h * bw() * 0.15), Color(PERF, 0.5))
		ci.draw_rect(Rect2(x - 4, top + h * (1.0 - lv) - 2, 128, 4), CREAM)
		ci.draw_rect(Rect2(x, top, 120, 4), HOT)

## 5. Two sparks race along a cable from both ends at different speeds, press when they meet.
class Splice extends Game:
	var xa := 0.0
	var xb := 0.0
	var va := 0.0
	var vb := 0.0
	var wait := 0.0
	func setup() -> void:
		title = "SPLICE"
		hint_text = "when the two sparks touch"
		_reset()
	func L() -> float:
		return A.x - 48.0
	func tol() -> float:
		return 14.0 * win
	func _reset() -> void:
		xa = 0.0
		xb = L()
		va = randf_range(130.0, 270.0) * sp
		vb = randf_range(130.0, 270.0) * sp
	func _mid() -> Vector2:
		return Vector2(24.0 + (xa + xb) * 0.5, A.y * 0.5)
	func tick(d: float) -> void:
		if wait > 0.0:
			wait -= d
			if wait <= 0.0:
				_reset()
			return
		xa += va * d
		xb -= vb * d
		if xb - xa < -(tol() + 3.0):
			kit.result(0, _mid())
			wait = 0.15
	func press() -> void:
		if wait > 0.0:
			return
		var dd := absf(xb - xa)
		kit.result((2 if dd <= tol() * 0.35 else 1) if dd <= tol() + 3.0 else 0, _mid())
		wait = 0.2
	func draw(ci: CanvasItem, o: Vector2) -> void:
		var y := o.y + A.y * 0.5
		ci.draw_rect(Rect2(o.x + 20, y - 4, L() + 8, 8), EDGE)
		ci.draw_rect(Rect2(o.x + 24, y - 2, L(), 4), Color(0.75, 0.2, 0.18))
		var inside := absf(xb - xa) <= tol()
		var c := PERF if inside else HOT
		for x in [xa, xb]:
			var px: float = o.x + 24.0 + x
			ci.draw_rect(Rect2(px - 10, y - 10, 20, 20), Color(c, 0.35))
			ci.draw_rect(Rect2(px - 6, y - 6, 12, 12), c)
			ci.draw_rect(Rect2(px - 2, y - 2, 4, 4), CREAM)

## 6. Pulses scroll into a hit line, press as each one crosses it.
class Pulse extends Game:
	var notes: Array[float] = []
	var next := 0.3
	const HX := 60.0
	func setup() -> void:
		title = "PULSE"
		hint_text = "as each pulse crosses the line"
	func tol() -> float:
		return 20.0 * win
	func tick(d: float) -> void:
		next -= d
		if next <= 0.0:
			notes.append(A.x - 12.0)
			next = ([0.42, 0.55, 0.7].pick_random() as float) / sp
		for i in range(notes.size() - 1, -1, -1):
			notes[i] -= 210.0 * sp * d
			if notes[i] < HX - tol() - 3.0:
				notes.remove_at(i)
				kit.result(0, Vector2(HX, A.y * 0.5))
	func press() -> void:
		var best := -1
		var bd := INF
		for i in notes.size():
			var dd := absf(notes[i] - HX)
			if dd < bd:
				bd = dd
				best = i
		if best >= 0 and bd <= tol() + 3.0:
			notes.remove_at(best)
			kit.result(2 if bd <= tol() * 0.35 else 1, Vector2(HX, A.y * 0.5))
		else:
			kit.result(0, Vector2(HX, A.y * 0.5))
	func draw(ci: CanvasItem, o: Vector2) -> void:
		var y := o.y + A.y * 0.5
		ci.draw_rect(Rect2(o.x + 8, y - 22, A.x - 16, 44), EDGE)
		ci.draw_rect(Rect2(o.x + 12, y - 18, A.x - 24, 36), TRACK)
		ci.draw_rect(Rect2(o.x + HX - tol(), y - 18, tol() * 2.0, 36), Color(ZONE, 0.45))
		ci.draw_rect(Rect2(o.x + HX - 2, y - 26, 4, 52), PERF)
		for x in notes:
			var inside := absf(x - HX) <= tol()
			ci.draw_rect(Rect2(o.x + x - 8, y - 8, 16, 16), PERF if inside else AMBER)

## 7. (mouse) Sparks pop up around the panel, click them before they fizzle.
class Snuff extends Game:
	var sparks: Array = []
	var next := 0.0
	func setup() -> void:
		title = "SNUFF THE SPARKS"
		hint_text = "the sparks before they fizzle"
		mouse = true
	func life() -> float:
		return 1.35 / sp
	func hr() -> float:
		return 30.0 * win
	func tick(d: float) -> void:
		next -= d
		if next <= 0.0 and sparks.size() < 3:
			var p := Vector2.ZERO
			for i in 12:
				p = Vector2(randf_range(34.0, A.x - 34.0), randf_range(30.0, A.y - 30.0))
				var ok := true
				for s in sparks:
					if (s["p"] as Vector2).distance_to(p) < 70.0:
						ok = false
				if ok:
					break
			sparks.append({"p": p, "age": 0.0})
			next = 0.5 / sp
		for i in range(sparks.size() - 1, -1, -1):
			sparks[i]["age"] = float(sparks[i]["age"]) + d
			if float(sparks[i]["age"]) >= life():
				var p: Vector2 = sparks[i]["p"]
				sparks.remove_at(i)
				kit.result(0, p)
	func click(p: Vector2) -> void:
		var best := -1
		var bd := INF
		for i in sparks.size():
			var dd := (sparks[i]["p"] as Vector2).distance_to(p)
			if dd < bd:
				bd = dd
				best = i
		if best < 0 or bd > hr():
			return   # empty space: no penalty
		var s: Dictionary = sparks[best]
		sparks.remove_at(best)
		kit.result(2 if float(s["age"]) < life() * 0.45 else 1, s["p"])
	func draw(ci: CanvasItem, o: Vector2) -> void:
		for s in sparks:
			var k := float(s["age"]) / life()
			var c: Vector2 = o + (s["p"] as Vector2)
			ci.draw_arc(c, hr(), 0.0, TAU, 24, Color(1, 1, 1, 0.08), 2.0)
			var rr := lerpf(20.0, 10.0, k)
			ci.draw_rect(Rect2(c - Vector2(rr, rr), Vector2(rr, rr) * 2.0), Color(HOT, 0.35))
			ci.draw_rect(Rect2(c - Vector2(rr, rr) * 0.55, Vector2(rr, rr) * 1.1), PERF if k < 0.45 else HOT)
			ci.draw_rect(Rect2(c - Vector2(3, 3), Vector2(6, 6)), CREAM)
			ci.draw_arc(c, rr + 6.0, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - k), 20, CREAM, 2.0)

## 8. (mouse) One socket in a 3x3 grid lights up, click it before its timer runs out.
class Reroute extends Game:
	var lit := 0
	var age := 0.0
	var gap := 0.0
	func setup() -> void:
		title = "REROUTE"
		hint_text = "the lit socket before it goes dark"
		mouse = true
		lit = randi() % 9
	func limit() -> float:
		return 1.1 / sp
	func hr() -> float:
		return minf(19.0, 17.0 * win)
	func pos(i: int) -> Vector2:
		return A * 0.5 + Vector2(float(i % 3 - 1) * 74.0, float(i / 3 - 1) * 40.0)
	func _next() -> void:
		var n := lit
		while n == lit:
			n = randi() % 9
		lit = n
		age = 0.0
		gap = 0.3   # a beat between sockets, so it's a reaction test, not a click-spam race
	func tick(d: float) -> void:
		if gap > 0.0:
			gap -= d
			return
		age += d
		if age > limit():
			kit.result(0, pos(lit))
			_next()
	func click(p: Vector2) -> void:
		if gap > 0.0:
			return
		for i in 9:
			if pos(i).distance_to(p) <= hr():
				if i == lit:
					kit.result(2 if age <= limit() * 0.4 else 1, pos(i))
					_next()
				else:
					kit.result(0, pos(i))
				return
	func draw(ci: CanvasItem, o: Vector2) -> void:
		for i in 9:
			var c := o + pos(i)
			ci.draw_rect(Rect2(c - Vector2(17, 17), Vector2(34, 34)), EDGE)
			ci.draw_rect(Rect2(c - Vector2(13, 13), Vector2(26, 26)), TRACK)
			if i == lit and gap <= 0.0:
				var k := age / limit()
				ci.draw_rect(Rect2(c - Vector2(13, 13), Vector2(26, 26)), PERF if k <= 0.4 else AMBER)
				ci.draw_arc(c, 22.0, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - k), 24, CREAM, 3.0)
