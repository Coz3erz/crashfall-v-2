extends Control
class_name Encyclopedia
## Crashfall field guide, drawn in code. One real sheet turns at a time: it is rendered
## to a texture and drawn as perspective strips hinged at the spine, so it lifts toward
## you, bends, and lands on the other side. The cover opens the same way (stiff board).
##
## Entries auto-flow across pages. Diagram coordinates are 0..1 inside the diagram box:
##   rect {pos,size,fill?}  circle {pos,r}  line/arrow {from,to}  label {pos,text}

signal closed

const ENTRIES: Array = [
	{"title": "Your Goal", "text": "Rescue lands at the end of day 7. Until then, keep yourself alive.\n\nEach day has three parts. In the morning you send a supply request. The rover drops it outside, you build and wire everything, then you hold the base until sunrise (about 3 minutes and 20 seconds).\n\nThree bars matter: AIR, WARMTH and HEALTH. If air or warmth reaches zero, health starts falling. If health reaches zero, the day starts over.",
		"diagram": [{"shape": "rect", "pos": [0.04, 0.3], "size": [0.24, 0.32]}, {"shape": "label", "pos": [0.16, 0.85], "text": "Order"},
			{"shape": "arrow", "from": [0.3, 0.46], "to": [0.38, 0.46]},
			{"shape": "rect", "pos": [0.4, 0.3], "size": [0.24, 0.32]}, {"shape": "label", "pos": [0.52, 0.85], "text": "Build"},
			{"shape": "arrow", "from": [0.66, 0.46], "to": [0.74, 0.46]},
			{"shape": "rect", "pos": [0.76, 0.3], "size": [0.2, 0.32], "fill": true}, {"shape": "label", "pos": [0.86, 0.85], "text": "Survive"}]},
	{"title": "Controls", "text": "Move: {move}\nGrab, plug, drop, fix: {interact}\nBuild mode: {build_mode}\nNext machine in build mode: {cycle_module}\nRotate a socket: {rotate_port}\nMed kit: {use_medkit}\nPause and Encyclopedia: {pause_game}\n\nHold {interact} next to a broken machine to repair it.\n\nTab or RB skips the rover drop-off."},
	{"title": "Supply Requests", "text": "Every morning you pick what the rover brings. Everything has a weight, and the rover has a limit: 2400 kg on day 1, then 600 kg more each day up to 4800 kg on day 5.\n\nWeights: Solar Panel 350, Oxygen Maker 900, Space Heater 700, Comms Dish 450, Med Kit 150.\n\nLimits per request: 2 Solar Panels, 5 Med Kits.\n\nThe base is rebuilt from scratch each morning, so order what you need every day.\n\nIf you die, gear you were still carrying comes back free for the retry. Spent med kits don't.",
		"diagram": [{"shape": "rect", "pos": [0.05, 0.35], "size": [0.9, 0.25]}, {"shape": "rect", "pos": [0.05, 0.35], "size": [0.58, 0.25], "fill": true},
			{"shape": "label", "pos": [0.34, 0.85], "text": "Used"}, {"shape": "label", "pos": [0.8, 0.85], "text": "Left"}]},
	{"title": "Building", "text": "Press {build_mode}, aim, and press {interact} to place a machine. You can't build too close to the reactor or in front of the exit.\n\nA placed machine is only a blueprint. Stand inside its ring and it builds itself. Walk out and the work pauses.\n\nBuild times: Solar Panel 6 s, Oxygen Maker and Space Heater 7 s, Comms Dish 10 s.",
		"diagram": [{"shape": "circle", "pos": [0.5, 0.5], "r": 0.2}, {"shape": "rect", "pos": [0.42, 0.34], "size": [0.16, 0.32], "fill": true},
			{"shape": "label", "pos": [0.5, 0.97], "text": "Stay in the ring"}]},
	{"title": "Cables", "text": "Every power output has one cable. Walk up to it and press {interact} to grab it, carry it to a socket and press {interact} again.\n\nCables stretch as far as you like, but you slow down the farther you pull.\n\nThe reactor's input only takes Solar Panel cables, and as many as you have. Every other socket holds one cable.\n\nThe reactor has 3 outputs, so it can run at most 3 machines.\n\nIn build mode you can click a socket to rotate it to another side.",
		"diagram": [{"shape": "rect", "pos": [0.04, 0.3], "size": [0.22, 0.34]}, {"shape": "label", "pos": [0.15, 0.88], "text": "Panel"},
			{"shape": "arrow", "from": [0.28, 0.47], "to": [0.38, 0.47]},
			{"shape": "circle", "pos": [0.5, 0.47], "r": 0.1}, {"shape": "label", "pos": [0.5, 0.88], "text": "Reactor"},
			{"shape": "arrow", "from": [0.62, 0.47], "to": [0.72, 0.47]},
			{"shape": "rect", "pos": [0.74, 0.3], "size": [0.22, 0.34]}, {"shape": "label", "pos": [0.85, 0.88], "text": "Machine"}]},
	{"title": "The Reactor", "text": "The reactor makes no power by itself. It collects it from Solar Panels and shares it.\n\n1 panel: 50 kW\n2 panels: 100 kW\nEach extra panel doubles the output.\n\nMachines on the reactor get power one at a time until it runs out. A machine that doesn't fit stays off.\n\nThe reactor has an energy bar that drains faster the more power you use. When it's empty, everything on the reactor shuts down.\n\nMeteorites and outages can disable the reactor from day 5.",
		"diagram": [{"shape": "rect", "pos": [0.05, 0.12], "size": [0.2, 0.3]}, {"shape": "rect", "pos": [0.05, 0.56], "size": [0.2, 0.3]},
			{"shape": "arrow", "from": [0.27, 0.27], "to": [0.47, 0.44]}, {"shape": "arrow", "from": [0.27, 0.71], "to": [0.47, 0.54]},
			{"shape": "circle", "pos": [0.62, 0.49], "r": 0.13}, {"shape": "label", "pos": [0.62, 0.57], "text": "100"},
			{"shape": "label", "pos": [0.88, 0.57], "text": "kW"}]},
	{"title": "Solar Panels", "text": "Panels work in two ways.\n\nPANEL TO REACTOR\nAdds to the reactor and doubles its output. This is how you power several machines.\n\nPANEL STRAIGHT TO A MACHINE\nThat machine runs off the panel alone. It uses no reactor power and resists random failures. The catch: the panel now feeds only that one machine.\n\nPanels resist flares and random failures. A dust storm halves their output, but a direct link still carries 25 kW, enough for any one machine.\n\nGood trick: plug the Oxygen Maker straight into a panel to reduce failures.",
		"diagram": [{"shape": "rect", "pos": [0.04, 0.32], "size": [0.24, 0.34]}, {"shape": "label", "pos": [0.16, 0.9], "text": "Panel"},
			{"shape": "arrow", "from": [0.3, 0.4], "to": [0.58, 0.18]}, {"shape": "circle", "pos": [0.72, 0.18], "r": 0.09}, {"shape": "label", "pos": [0.72, 0.42], "text": "x2"},
			{"shape": "arrow", "from": [0.3, 0.58], "to": [0.58, 0.78]}, {"shape": "rect", "pos": [0.6, 0.64], "size": [0.22, 0.28], "fill": true}, {"shape": "label", "pos": [0.9, 0.84], "text": "safe"}]},
	{"title": "Power Budget", "text": "What each machine uses:\n\nOxygen Maker: 20 kW\nSpace Heater: 20 kW\nComms Dish: 15 kW\n\nOne panel (50 kW) runs the Oxygen Maker and the heater with 10 kW to spare.\n\nTwo panels (100 kW) run everything at once.\n\nA dust storm halves reactor output, so 100 kW becomes 50 until it passes.",
		"diagram": [{"shape": "rect", "pos": [0.08, 0.5], "size": [0.14, 0.4], "fill": true}, {"shape": "label", "pos": [0.15, 0.4], "text": "O2"},
			{"shape": "rect", "pos": [0.3, 0.5], "size": [0.14, 0.4], "fill": true}, {"shape": "label", "pos": [0.37, 0.4], "text": "Heat"},
			{"shape": "rect", "pos": [0.52, 0.4], "size": [0.14, 0.5], "fill": true}, {"shape": "label", "pos": [0.59, 0.3], "text": "Shld"},
			{"shape": "rect", "pos": [0.74, 0.6], "size": [0.14, 0.3], "fill": true}, {"shape": "label", "pos": [0.81, 0.5], "text": "Com"},
			{"shape": "line", "from": [0.04, 0.9], "to": [0.96, 0.9]}]},
	{"title": "Air and Warmth", "text": "A powered Oxygen Maker refills AIR. A powered Space Heater refills WARMTH.\n\nBefore you build your first one, its bar drains slowly. Once it's built, it drains three times faster whenever it isn't running.\n\nOn day 1, air lasts about 16 seconds with no working Oxygen Maker. Both bars drain 20% faster each day.\n\nIf either bar hits zero, health drains. Health never comes back by itself. A Med Kit restores 45 health ({use_medkit}).",
		"diagram": [{"shape": "rect", "pos": [0.04, 0.12], "size": [0.3, 0.3]}, {"shape": "arrow", "from": [0.36, 0.27], "to": [0.6, 0.27]}, {"shape": "label", "pos": [0.8, 0.32], "text": "Air"},
			{"shape": "rect", "pos": [0.04, 0.58], "size": [0.3, 0.3]}, {"shape": "arrow", "from": [0.36, 0.73], "to": [0.6, 0.73]}, {"shape": "label", "pos": [0.8, 0.78], "text": "Warmth"}]},
	{"title": "Breakdowns", "text": "Every few seconds, running machines have a chance to break.\n\nDay 1: a check every 18 s, 18% chance.\nDay 7: a check every 5 s, 60% chance, up to 3 machines at once.\n\nThe Oxygen Maker breaks a bit more often than the rest.\n\nTo repair, stand close and hold {interact}. Oxygen Maker and heater take 2 s, others 4 s. Let go and progress slowly drains.\n\nImmune to random failures: the reactor, solar panels, and anything plugged straight into a panel.",
		"diagram": [{"shape": "rect", "pos": [0.32, 0.18], "size": [0.36, 0.56]}, {"shape": "line", "from": [0.38, 0.26], "to": [0.62, 0.66]}, {"shape": "line", "from": [0.62, 0.26], "to": [0.38, 0.66]},
			{"shape": "label", "pos": [0.5, 0.95], "text": "Hold to fix"}]},
	{"title": "Dust Storms", "text": "Storms are the most common hazard. When one hits:\n\nEvery cable comes loose, even direct solar links and the one in your hand.\nYou take 25 damage.\nSolar output is halved for 20 seconds.\n\nCables stay loose after the storm ends, so plug everything back in fast. Do air first.\n\nHazards come about every 100 s on day 1, and as often as every 35 s later on.",
		"diagram": [{"shape": "line", "from": [0.05, 0.2], "to": [0.45, 0.32]}, {"shape": "line", "from": [0.1, 0.5], "to": [0.55, 0.62]}, {"shape": "line", "from": [0.05, 0.8], "to": [0.4, 0.9]},
			{"shape": "rect", "pos": [0.62, 0.3], "size": [0.3, 0.4]}, {"shape": "line", "from": [0.62, 0.5], "to": [0.52, 0.72]}]},
	{"title": "Solar Flares", "text": "A flare does 15 damage and breaks running machines, except the reactor, panels and direct solar links.\n\nA powered Comms Dish gives 8 seconds of warning. Unplug machines before impact to protect them."},
	{"title": "Meteorites", "text": "From day 5, expect at most one meteor shower OR power outage per day.\n\nDodge the rings. A hit costs 15 health and halves speed for 2 seconds. Even solar panels and the reactor can break on impact. Repair them with {interact}.\n\nEach spot burns for 4 seconds. Touching fire costs 10 health over 4 seconds, even if you move away."},
	{"title": "Power Outage", "text": "From day 5 an outage can shut down the reactor and even direct solar links. Go outside to reset the breaker.\n\nUse {interact} for three one-second beats: HOLD, RELEASE, HOLD. Match the prompt at the end of each beat. Stay outside until the reset finishes."},
	{"title": "Field Notes", "text": "Order 2 panels whenever you can. Doubling is the best deal in the game.\n\nPlug the Oxygen Maker straight into a panel. This protects it from flares.\n\nBuild the heater next to the reactor so storm reconnects are short.\n\nUse the Comms Dish warning to unplug before flares.\n\nAlways carry a med kit or two. They weigh almost nothing."},
]

const PAPER := Color(0.93, 0.88, 0.78)
const PAPER_EDGE := Color(0.72, 0.64, 0.5)
const INK := Color(0.22, 0.16, 0.12)
const INK_SOFT := Color(0.45, 0.38, 0.32)
const LEATHER := Color(0.27, 0.25, 0.2)   ## olive canvas cover
const GOLD := Color(0.86, 0.68, 0.36)
const FLIP_TIME := 0.7
const OPEN_TIME := 1.0
const OPEN_DELAY := 0.35
const STRIPS := 18
const CURL := 0.55          ## how far the free edge lags the spine (paper). Cover uses 0.
const CAM_DIST := 4.0       ## camera distance in page widths; lower = stronger perspective
const OVERSAMPLE := 1.5

static var _rustle_wav: AudioStreamWAV

var _pages: Array = []      # faces: 0 = inside of the cover, then contents, then entries
var _page_size := Vector2.ZERO
var _spread := 0
var _target := 0
var _flip := 0.0            # 0 idle, else 0..1
var _warm := 0              # frames to wait for offscreen pages to render
var _open_t := -OPEN_DELAY / OPEN_TIME
var _closing := false
var _appear := 0.0
var _font: Font
var _title_font: Font
var _rustle: AudioStreamPlayer
var _hits: Array = []
var _views: Array[SubViewport] = []

class PageCanvas extends Control:
	var book: Encyclopedia
	var face := -99
	var side := 0
	func _draw() -> void:
		if book != null and face != -99:
			book._draw_face(self, face, size, side, Color.WHITE, Vector2.INF)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = GameFont.get_font()
	_title_font = load("res://resources/fonts/Cynatar.otf")
	if _title_font == null:
		_title_font = _font
	for i in 2:
		var vp := SubViewport.new()
		vp.transparent_bg = true
		vp.disable_3d = true
		vp.gui_disable_input = true
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		var pc := PageCanvas.new()
		pc.book = self
		vp.add_child(pc)
		add_child(vp)
		_views.append(vp)
	if _rustle_wav == null:
		_rustle_wav = _make_rustle()
	_rustle = AudioStreamPlayer.new()
	_rustle.bus = &"SFX"
	_rustle.stream = _rustle_wav
	_rustle.volume_db = -10.0
	add_child(_rustle)

func close() -> void:
	if _closing:
		return
	_closing = true
	if _spread == 0 and _flip == 0.0 and _open_t > 0.0:
		_rustle.pitch_scale = 0.8
		_rustle.play()

# ------------------------------------------------------------------ pagination
func _metrics(ps: Vector2) -> Dictionary:
	var bfs := int(ps.x * 0.04)
	return {"pad": ps.x * 0.11, "hfs": int(ps.x * 0.062), "bfs": bfs, "lh": _font.get_height(bfs) * 1.2,
		"diag_h": ps.y * 0.3, "bottom": ps.y - ps.x * 0.11 * 0.95}

func _wrap(text: String, max_w: float, fs: int) -> Array:
	var out: Array = []
	for para in text.split("\n"):
		if para.strip_edges() == "":
			out.append("")
			continue
		var cur := ""
		for w in para.split(" ", false):
			var test := cur + (" " if cur != "" else "") + w
			if cur != "" and _font.get_string_size(test, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > max_w:
				out.append(cur)
				cur = w
			else:
				cur = test
		out.append(cur)
	return out

## Written entries, then one page per supply-sheet item (from data/shop_items).
func _entries() -> Array:
	var out: Array = ENTRIES.duplicate()
	for it in ShopCatalog.items():
		var text := it.describe() + "\n\n" + it.stat_line()
		if it.fact != "":
			text += "\n\nWHY IT MATTERS\n" + it.fact
		out.append({"title": it.name, "text": text, "diagram": it.diagram})
	return out

func _build_pages(ps: Vector2) -> void:
	_page_size = ps
	var m := _metrics(ps)
	var width: float = ps.x - m.pad * 2.0
	var body: Array = []
	var first_body := []
	var entries := _entries()
	for e in entries:
		first_body.append(body.size())
		var lines := _wrap(InputSupport.expand(str(e.get("text", ""))), width, m.bfs)
		var diagram: Array = e.get("diagram", [])
		var first := true
		while first or not lines.is_empty():
			var top: float = m.pad + (m.hfs * 2.1 if first else m.bfs * 2.2)
			if first and not diagram.is_empty():
				top += m.diag_h + m.pad * 0.45
			var cap := maxi(1, int((m.bottom - top) / m.lh))
			var rem := lines.size() - cap
			if rem > 0 and rem < 3:
				cap = maxi(1, cap - (3 - rem))   # never strand 1-2 lines on their own page
			while not lines.is_empty() and lines[0] == "":
				lines.pop_front()   # no blank line at the top of a page
			var chunk := lines.slice(0, cap)
			lines = lines.slice(cap)
			# a heading (or trailing blank) never sits alone at the foot of a page
			while chunk.size() > 1 and not lines.is_empty() \
					and (chunk[-1] == "" or chunk[-1] == "WHY IT MATTERS"):
				lines.push_front(chunk.pop_back())
			body.append({"kind": "entry", "title": str(e.get("title", "")), "cont": not first,
				"diagram": diagram if first else [], "lines": chunk, "top": top})
			first = false
	var per_contents := maxi(1, int((ps.y - m.pad * 2.0 - m.hfs * 2.6) / (m.bfs * 1.75)))
	var n_contents := maxi(1, ceili(float(entries.size()) / per_contents))
	_pages = [{"kind": "endpaper"}]
	for c in n_contents:
		var items: Array = []
		for i in range(c * per_contents, mini((c + 1) * per_contents, entries.size())):
			items.append([str(entries[i].title), 1 + n_contents + int(first_body[i])])
		_pages.append({"kind": "contents", "items": items, "first": c == 0})
	_pages.append_array(body)
	if _pages.size() % 2 == 1:
		_pages.append({"kind": "blank"})
	_spread = clampi(_spread, 0, _pages.size() / 2 - 1)
	_target = _spread
	for vp in _views:
		(vp.get_child(0) as PageCanvas).face = -99   # force re-render

# ------------------------------------------------------------------ animation
func _process(delta: float) -> void:
	var ps := _calc_page_size()
	if ps.x < 60.0:
		return
	if ps.distance_to(_page_size) > 1.0 and _flip == 0.0:
		_build_pages(ps)
	if _closing:
		var cover_closes := _spread == 0 and _flip == 0.0 and _open_t > 0.0
		if cover_closes:
			_open_t = maxf(0.0, _open_t - delta / OPEN_TIME)
		if not cover_closes or _open_t <= 0.0:
			_appear = maxf(0.0, _appear - delta * 2.6)
			if _appear <= 0.0:
				closed.emit()
				queue_free()
				return
	else:
		_appear = minf(1.0, _appear + delta * 2.6)
		if _open_t < 1.0:
			_view_tex(0, -1, 1, ps)
			_view_tex(1, 0, 0, ps)
			var was := _open_t
			_open_t = minf(1.0, _open_t + delta / OPEN_TIME)
			if was <= 0.0 and _open_t > 0.0:
				_rustle.pitch_scale = 0.75   # heavier board
				_rustle.play()
		elif _target != _spread:
			if _warm > 0:
				_warm -= 1
			else:
				_flip += delta / FLIP_TIME
				if _flip >= 1.0:
					_flip = 0.0
					_spread = _target
	queue_redraw()

func _turn_to(spread: int) -> void:
	spread = clampi(spread, 0, _pages.size() / 2 - 1)
	if spread == _spread or _flip > 0.0 or _target != _spread or _open_t < 1.0 or _closing:
		return
	_target = spread
	var fwd := spread > _spread
	var s: int = _spread if fwd else spread
	var t: int = spread if fwd else _spread
	_view_tex(0, s * 2 + 1, 1, _page_size)
	_view_tex(1, t * 2, 0, _page_size)
	_warm = 2
	_rustle.pitch_scale = randf_range(0.95, 1.15)
	_rustle.play()

static func _smooth(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)

static func _ease_io(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return 4.0 * x * x * x if x < 0.5 else 1.0 - pow(-2.0 * x + 2.0, 3.0) * 0.5

func _calc_page_size() -> Vector2:
	var w := minf(size.x * 0.4, size.y * 0.78 / 1.32)
	return Vector2(w, w * 1.32).floor()

# ------------------------------------------------------------------ drawing
func _draw() -> void:
	var ps := _page_size
	if ps.x < 60.0 or _pages.is_empty():
		return
	var vs := size
	var a := _smooth(_appear)
	var mod := Color.WHITE   # the book is never translucent; it slides in/out as one object
	var slide := pow(1.0 - clampf(_appear, 0.0, 1.0), 3.0) * (vs.y * 0.5 + ps.y)
	_hits.clear()
	draw_rect(Rect2(Vector2.ZERO, vs), Color(0.0, 0.0, 0.01, 0.72 * a))
	var o := _ease_io(_open_t)
	# Closed, the cover sits centered; it slides left as it opens so the spine ends up centered.
	var spine := Vector2(roundf(vs.x * 0.5 - ps.x * 0.5 * (1.0 - o)), roundf((vs.y - ps.y) * 0.5 + slide))
	var open_full := _open_t >= 1.0
	# shadow on the table + boards + page block thickness
	var left_w := ps.x if open_full or _flip > 0.0 else 0.0
	draw_rect(Rect2(spine + Vector2(-left_w + 10.0, 14.0), Vector2(ps.x + left_w + 4.0, ps.y + 4.0)), Color(0, 0, 0, 0.35))
	draw_rect(Rect2(spine + Vector2(-left_w - 6.0, -6.0), Vector2(ps.x + left_w + 12.0, ps.y + 12.0)), LEATHER.darkened(0.3) * mod)
	for i in 3:
		var d := 3.0 - i
		draw_rect(Rect2(spine + Vector2(-left_w - d, d), Vector2(ps.x + left_w + d * 2.0, ps.y)), Color(PAPER_EDGE.darkened(0.1 * i), 1.0))
	if not open_full:
		var ang := o * PI
		_face_at(1, spine, ps, 1, mod)
		if ang <= 0.0005:
			_face_at(-1, spine, ps, 1, mod)
		else:
			_sheet(spine, ps, ang, -1, 0, mod, 1.0, 0.0)
	elif _flip > 0.0 or _target != _spread:
		var f := _ease_io(_flip)
		var fwd := _target > _spread
		var s: int = _spread if fwd else _target
		var t: int = _target if fwd else _spread
		_face_at(s * 2, spine, ps, 0, mod)
		_face_at(t * 2 + 1, spine, ps, 1, mod)
		_sheet(spine, ps, (f if fwd else 1.0 - f) * PI, s * 2 + 1, t * 2, mod, 1.0 if fwd else -1.0, CURL)
	else:
		_face_at(_spread * 2, spine, ps, 0, mod, true)
		_face_at(_spread * 2 + 1, spine, ps, 1, mod, true)
		_draw_nav(spine, ps, mod)
	var txt := "Close  " + ({"gamepad": "B", "touch": ""}.get(InputSupport.device_kind, "Esc") as String)
	var fs := 18
	var tw := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var cp := Vector2(vs.x - tw - 28.0, vs.y - 52.0)
	draw_string(_font, cp, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.93, 0.9, 0.86, 0.75 * a))
	_hits.append([Rect2(cp + Vector2(-14, -fs - 10), Vector2(tw + 28, fs + 24)), "close", 0])

## A page lying flat on side 0 (left) or 1 (right).
func _face_at(face: int, spine: Vector2, ps: Vector2, side: int, mod: Color, interactive := false) -> void:
	if face < -1 or face >= _pages.size():
		return
	var origin := spine + Vector2(-ps.x if side == 0 else 0.0, 0.0)
	draw_set_transform(origin)
	_draw_face(self, face, ps, side, mod, origin if interactive else Vector2.INF)
	draw_set_transform(Vector2.ZERO)

## Renders a face into an offscreen texture so the turning sheet can be drawn in perspective.
func _view_tex(i: int, face: int, side: int, ps: Vector2) -> Texture2D:
	var vp: SubViewport = _views[i]
	var pc: PageCanvas = vp.get_child(0)
	var px := Vector2i((ps * OVERSAMPLE).ceil())
	if vp.size != px or pc.face != face or pc.side != side:
		vp.size = px
		vp.canvas_transform = Transform2D.IDENTITY.scaled(Vector2.ONE * OVERSAMPLE)
		pc.size = ps
		pc.face = face
		pc.side = side
		pc.queue_redraw()
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	return vp.get_texture()

## One physical sheet hinged at the spine. angle 0 = flat on the right, PI = flat on the left.
## Each strip has real depth, so the lifted edge grows toward the camera; with curl the free
## edge lags the spine and the paper bends. There is no point where the view "switches".
func _sheet(spine: Vector2, ps: Vector2, angle: float, front: int, back: int, mod: Color, dir: float, curl: float) -> void:
	var tf := _view_tex(0, front, 1, ps)
	var tb := _view_tex(1, back, 0, ps)
	var lift := sin(angle)
	var cy := spine.y + ps.y * 0.5
	var cam := ps.x * CAM_DIST
	var xs := PackedFloat32Array([0.0])
	var zs := PackedFloat32Array([0.0])
	var ang := PackedFloat32Array([angle])
	var x := 0.0
	var z := 0.0
	var du := 1.0 / STRIPS
	for i in STRIPS:
		var a := angle - dir * curl * lift * (i + 0.5) * du
		x += cos(a) * du * ps.x
		z += sin(a) * du * ps.x
		xs.append(x)
		zs.append(z)
		ang.append(a)
	# soft shadow the lifted sheet throws on the page below
	var tip := xs[STRIPS]
	var reach := clampf(absf(tip) + zs[STRIPS] * 0.35, 0.0, ps.x)
	var sgn := 1.0 if tip >= 0.0 else -1.0
	var sa := 0.3 * lift * mod.a
	draw_polygon(PackedVector2Array([spine, spine + Vector2(sgn * reach, 0), spine + Vector2(sgn * reach, ps.y), spine + Vector2(0, ps.y)]),
		PackedColorArray([Color(0, 0, 0, sa), Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, sa)]))
	for i in STRIPS:
		var s0 := cam / (cam - zs[i])
		var s1 := cam / (cam - zs[i + 1])
		var x0 := spine.x + xs[i] * s0
		var x1 := spine.x + xs[i + 1] * s1
		var h0 := ps.y * 0.5 * s0
		var h1 := ps.y * 0.5 * s1
		var pts := PackedVector2Array([Vector2(x0, cy - h0), Vector2(x1, cy - h1), Vector2(x1, cy + h1), Vector2(x0, cy + h0)])
		var u0 := i * du
		var u1 := u0 + du
		var am := (ang[i] + ang[i + 1]) * 0.5
		var lit := 0.8 + 0.2 * absf(cos(am))   # flat = full brightness, edge-on = dimmer
		var col := Color(lit, lit * 0.99, lit * 0.97, mod.a)
		var cols := PackedColorArray([col, col, col, col])
		if x1 >= x0:
			draw_primitive(pts, cols, PackedVector2Array([Vector2(u0, 0), Vector2(u1, 0), Vector2(u1, 1), Vector2(u0, 1)]), tf)
		else:   # back face: its spine edge is the texture's right edge
			draw_primitive(pts, cols, PackedVector2Array([Vector2(1.0 - u0, 0), Vector2(1.0 - u1, 0), Vector2(1.0 - u1, 1), Vector2(1.0 - u0, 1)]), tb)

## Draws one face in local page space onto `ci`. face -1 = the front cover.
func _draw_face(ci: CanvasItem, face: int, ps: Vector2, side: int, mod: Color, screen_origin: Vector2) -> void:
	if face == -1:
		_draw_cover(ci, ps, mod)
		return
	if face < 0 or face >= _pages.size():
		return
	var page: Dictionary = _pages[face]
	if page.kind == "endpaper":
		ci.draw_rect(Rect2(Vector2.ZERO, ps), LEATHER * mod)
		ci.draw_rect(Rect2(Vector2(7, 7), ps - Vector2(14, 14)), PAPER.darkened(0.04) * mod)
		_ornament(ci, ps * 0.5, mod)
		return
	ci.draw_rect(Rect2(Vector2.ZERO, ps), PAPER * mod)
	var gx := ps.x if side == 0 else 0.0
	for i in 6:
		var w := 4.0 + i * 5.0
		ci.draw_rect(Rect2(Vector2(gx - (w if side == 0 else 0.0), 0), Vector2(w, ps.y)), Color(0.35, 0.25, 0.15, 0.035 * mod.a))
	var m := _metrics(ps)
	match String(page.kind):
		"contents":
			_draw_contents(ci, page, ps, m, mod, screen_origin)
		"entry":
			_draw_entry(ci, page, ps, m, mod)
		_:
			_ornament(ci, ps * 0.5, mod)
	var n := str(face)
	var nw := _font.get_string_size(n, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	ci.draw_string(_font, Vector2(ps.x * 0.5 - nw * 0.5, ps.y - m.pad * 0.4), n, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, INK_SOFT * mod)

## A worn canvas field notebook: weave, rubbed corners, a taped paper label, an elastic strap.
func _draw_cover(ci: CanvasItem, ps: Vector2, mod: Color) -> void:
	var a := mod.a
	ci.draw_rect(Rect2(Vector2.ZERO, ps), LEATHER * mod)
	var x := -ps.y
	while x < ps.x:   # canvas weave
		ci.draw_line(Vector2(maxf(x, 0.0), maxf(-x, 0.0)), Vector2(minf(x + ps.y, ps.x), minf(ps.y, ps.x - x)), Color(1, 1, 1, 0.022 * a), 1.0)
		x += 5.0
	var hx := ps.x * 0.055   # hinge crease
	ci.draw_rect(Rect2(Vector2(hx, 0), Vector2(2, ps.y)), Color(0, 0, 0, 0.28 * a))
	ci.draw_rect(Rect2(Vector2(hx + 2.0, 0), Vector2(1, ps.y)), Color(1, 1, 1, 0.06 * a))
	ci.draw_rect(Rect2(Vector2(1, 1), ps - Vector2(2, 2)), Color(1, 1, 1, 0.07 * a), false, 2.0)
	var k := ps.x * 0.07   # rubbed corners
	var wear := Color(0.42, 0.39, 0.32, 0.55 * a)
	ci.draw_colored_polygon(PackedVector2Array([Vector2(ps.x, 0), Vector2(ps.x - k, 0), Vector2(ps.x, k)]), wear)
	ci.draw_colored_polygon(PackedVector2Array([Vector2(ps.x, ps.y), Vector2(ps.x - k, ps.y), Vector2(ps.x, ps.y - k)]), wear)
	# coffee ring
	ci.draw_arc(Vector2(ps.x * 0.64, ps.y * 0.72), ps.x * 0.11, 0.4, 5.3, 40, Color(0.16, 0.1, 0.05, 0.28 * a), 3.0, true)
	ci.draw_arc(Vector2(ps.x * 0.64, ps.y * 0.72), ps.x * 0.105, 5.6, 6.1, 8, Color(0.16, 0.1, 0.05, 0.18 * a), 2.0, true)
	# paper label
	var lab := Rect2(ps.x * 0.17, ps.y * 0.22, ps.x * 0.64, ps.y * 0.3)
	ci.draw_rect(Rect2(lab.position + Vector2(3, 4), lab.size), Color(0, 0, 0, 0.3 * a))
	ci.draw_rect(lab, Color(0.9, 0.86, 0.76, a))
	ci.draw_line(lab.position + Vector2(0, lab.size.y * 0.3), lab.position + Vector2(lab.size.x, lab.size.y * 0.3), Color(0.8, 0.35, 0.3, 0.45 * a), 1.0)
	for i in 3:
		var ly := lab.position.y + lab.size.y * (0.52 + 0.17 * i)
		ci.draw_line(Vector2(lab.position.x + 6.0, ly), Vector2(lab.end.x - 6.0, ly), Color(0.45, 0.6, 0.78, 0.35 * a), 1.0)
	var pad := lab.size.x * 0.07
	var tfs := Diagram.fit_size(_font, "FIELD NOTES", lab.size.x - pad * 2.0, lab.size.y * 0.3, int(ps.x * 0.085), 12)
	ci.draw_string(_font, lab.position + Vector2(pad, lab.size.y * 0.24), "FIELD NOTES", HORIZONTAL_ALIGNMENT_LEFT, -1, tfs, INK * Color(1, 1, 1, a))
	var hfs := int(lab.size.y * 0.12)
	var pen := Color(0.16, 0.2, 0.34, 0.9 * a)
	ci.draw_string(_font, Vector2(lab.position.x + pad, lab.position.y + lab.size.y * 0.5), "HELLAS BASIN", HORIZONTAL_ALIGNMENT_LEFT, -1, hfs, pen)
	ci.draw_string(_font, Vector2(lab.position.x + pad, lab.position.y + lab.size.y * 0.67), "SOLS 1 - 7", HORIZONTAL_ALIGNMENT_LEFT, -1, hfs, pen)
	Diagram.stroke(ci, Vector2(lab.position.x + pad, lab.position.y + lab.size.y * 0.72), _font.get_string_size("SOLS 1 - 7", HORIZONTAL_ALIGNMENT_LEFT, -1, hfs).x, pen, 4, 1.5)
	ci.draw_arc(Vector2(lab.end.x - lab.size.x * 0.17, lab.position.y + lab.size.y * 0.66), lab.size.y * 0.15, 0.2, TAU + 0.5, 28, pen, 1.5, true)   # doodled planet
	ci.draw_arc(Vector2(lab.end.x - lab.size.x * 0.17, lab.position.y + lab.size.y * 0.66), lab.size.y * 0.24, 3.4, 5.9, 18, pen, 1.2, true)
	var tape := Color(0.94, 0.9, 0.74, 0.7 * a)   # tape strips
	var tw := lab.size.x * 0.16
	ci.draw_colored_polygon(PackedVector2Array([lab.position + Vector2(-tw * 0.3, 2), lab.position + Vector2(tw * 0.55, -10), lab.position + Vector2(tw * 0.68, 6), lab.position + Vector2(-tw * 0.17, 18)]), tape)
	ci.draw_colored_polygon(PackedVector2Array([Vector2(lab.end.x - tw * 0.6, lab.position.y - 9), Vector2(lab.end.x + tw * 0.3, lab.position.y + 3), Vector2(lab.end.x + tw * 0.18, lab.position.y + 19), Vector2(lab.end.x - tw * 0.72, lab.position.y + 7)]), tape)
	# stamp
	var st := "PROPERTY OF HELLAS BASE"
	var sfs := clampi(int(ps.x * 0.026), 9, 13)
	var sw := _font.get_string_size(st, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs).x
	var sp := Vector2(ps.x * 0.14, ps.y * 0.88)
	var red := Color(0.62, 0.2, 0.16, 0.55 * a)
	Diagram.hand_rect(ci, Rect2(sp + Vector2(-6, -sfs - 5), Vector2(sw + 12, sfs + 12)), red, 9, 1.5)
	ci.draw_string(_font, sp, st, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs, red)
	# elastic strap
	var bx := ps.x * 0.86
	ci.draw_rect(Rect2(Vector2(bx, 0), Vector2(ps.x * 0.035, ps.y)), Color(0.1, 0.09, 0.085, a))
	ci.draw_line(Vector2(bx + 2.0, 0), Vector2(bx + 2.0, ps.y), Color(1, 1, 1, 0.08 * a), 1.0)

func _draw_contents(ci: CanvasItem, page: Dictionary, ps: Vector2, m: Dictionary, mod: Color, origin: Vector2) -> void:
	var pad: float = m.pad
	var bfs: int = m.bfs
	var y: float = pad + m.hfs
	if page.first:
		ci.draw_string(_font, Vector2(pad, y), "Contents", HORIZONTAL_ALIGNMENT_LEFT, -1, m.hfs, INK * mod)
		_stroke(ci, Vector2(pad, y + m.hfs * 0.35), ps.x * 0.38, Color(INK, 0.6 * mod.a), 2)
	y += m.hfs * 1.6
	for it in page.items:
		var title: String = it[0]
		var num := str(it[1])
		var nw := _font.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, bfs).x
		var tw := _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, bfs).x
		ci.draw_string(_font, Vector2(pad, y), title, HORIZONTAL_ALIGNMENT_LEFT, -1, bfs, INK * mod)
		ci.draw_string(_font, Vector2(ps.x - pad - nw, y), num, HORIZONTAL_ALIGNMENT_LEFT, -1, bfs, INK_SOFT * mod)
		var dx := pad + tw + 8.0
		while dx < ps.x - pad - nw - 8.0:
			ci.draw_circle(Vector2(dx, y - 3.0), 1.0, Color(INK_SOFT, 0.55 * mod.a))
			dx += 7.0
		if origin != Vector2.INF:
			_hits.append([Rect2(origin + Vector2(pad - 6.0, y - bfs - 4.0), Vector2(ps.x - pad * 2.0 + 12.0, bfs + 12.0)), "page", int(it[1])])
		y += bfs * 1.75

func _draw_entry(ci: CanvasItem, page: Dictionary, ps: Vector2, m: Dictionary, mod: Color) -> void:
	var pad: float = m.pad
	if page.cont:
		ci.draw_string(_font, Vector2(pad, pad + m.bfs), "%s, continued" % page.title, HORIZONTAL_ALIGNMENT_LEFT, ps.x - pad * 2.0, m.bfs, INK_SOFT * mod)
	else:
		ci.draw_string(_font, Vector2(pad, pad + m.hfs), page.title, HORIZONTAL_ALIGNMENT_LEFT, ps.x - pad * 2.0, m.hfs, INK * mod)
		var tw := minf(_font.get_string_size(page.title, HORIZONTAL_ALIGNMENT_LEFT, -1, m.hfs).x, ps.x - pad * 2.0)
		_stroke(ci, Vector2(pad, pad + m.hfs * 1.35), tw, Color(INK, 0.6 * mod.a), page.title.length())
	if not page.diagram.is_empty():
		var box := Rect2(Vector2(pad, pad + m.hfs * 2.1), Vector2(ps.x - pad * 2.0, m.diag_h))
		Diagram.hand_rect(ci, box, Color(INK_SOFT, 0.45 * mod.a), page.title.length(), 1.2)
		_draw_diagram(ci, page.diagram, box, mod)
	var y: float = page.top + m.bfs
	for line in page.lines:
		if line != "":
			var heading: bool = line == line.to_upper() and line.length() > 3 and not line.contains(":")
			ci.draw_string(_font, Vector2(pad, y), line, HORIZONTAL_ALIGNMENT_LEFT, -1, m.bfs, (Color(0.55, 0.2, 0.1) if heading else INK) * mod)
		y += m.lh

func _draw_diagram(ci: CanvasItem, shapes: Array, box: Rect2, mod: Color) -> void:
	var expanded: Array = []
	for sh in shapes:
		if sh is Dictionary and str(sh.get("shape", "")) == "label":
			var d: Dictionary = sh.duplicate()
			d["text"] = InputSupport.expand(str(sh.get("text", "")))
			expanded.append(d)
		else:
			expanded.append(sh)
	Diagram.draw(ci, expanded, box.grow(-6.0), Color(INK, 0.85 * mod.a), _font)

func _draw_nav(spine: Vector2, ps: Vector2, mod: Color) -> void:
	var count := _pages.size() / 2
	var cy := spine.y + ps.y * 0.5
	for dir: int in [-1, 1]:
		var enabled := (dir < 0 and _spread > 0) or (dir > 0 and _spread < count - 1)
		var cx := spine.x + dir * (ps.x + 36.0)
		var col := Color(0.93, 0.9, 0.86, (0.8 if enabled else 0.15) * mod.a)
		draw_line(Vector2(cx - dir * 6.0, cy - 14.0), Vector2(cx + dir * 6.0, cy), col, 3.0, true)
		draw_line(Vector2(cx + dir * 6.0, cy), Vector2(cx - dir * 6.0, cy + 14.0), col, 3.0, true)
		if enabled:
			_hits.append([Rect2(cx - 26.0, cy - 30.0, 52.0, 60.0), "turn", dir])

func _stroke(ci: CanvasItem, from: Vector2, length: float, col: Color, seed_i: int) -> void:
	var pts := PackedVector2Array()
	for k in 9:
		var f := k / 8.0
		pts.append(from + Vector2(f * length, sin(f * 5.0 + seed_i * 1.3) * 1.1 - f))
	ci.draw_polyline(pts, col, 2.0, true)

func _ornament(ci: CanvasItem, c: Vector2, mod: Color) -> void:
	var col := Color(INK_SOFT, 0.5 * mod.a)
	ci.draw_line(c + Vector2(-34, 0), c + Vector2(-8, 0), col, 1.5, true)
	ci.draw_line(c + Vector2(8, 0), c + Vector2(34, 0), col, 1.5, true)
	ci.draw_arc(c, 4.0, 0.0, TAU, 16, col, 1.5, true)

# ------------------------------------------------------------------ input
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	get_viewport().set_input_as_handled()   # the book is modal
	if _closing:
		return
	event = InputSupport.menu_event(event)
	var pos := Vector2.INF
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_DOWN:
				_turn_to(_spread + 1)
			MOUSE_BUTTON_WHEEL_UP:
				_turn_to(_spread - 1)
			MOUSE_BUTTON_LEFT:
				pos = event.position
	elif event is InputEventScreenTouch and event.pressed:
		pos = event.position
	if pos != Vector2.INF:
		for h in _hits:
			if (h[0] as Rect2).has_point(pos):
				match String(h[1]):
					"close":
						close()
					"turn":
						_turn_to(_spread + int(h[2]))
					"page":
						_turn_to(int(h[2]) / 2)
				return
		_turn_to(_spread + (1 if pos.x > size.x * 0.5 else -1))
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_RIGHT, KEY_D, KEY_PAGEDOWN:
				_turn_to(_spread + 1)
			KEY_LEFT, KEY_A, KEY_PAGEUP:
				_turn_to(_spread - 1)
			KEY_ESCAPE, KEY_BACKSPACE:
				close()

# ------------------------------------------------------------------ sound
static func _make_rustle() -> AudioStreamWAV:
	var rate := 22050
	var n := int(rate * 0.32)
	var s := PackedFloat32Array()
	s.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / rate
		var env := sin(clampf(t / 0.32, 0.0, 1.0) * PI) * (0.7 + 0.3 * sin(t * 90.0))
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.35)
		s[i] = lp * env * 0.55
	return SynthSfx._wav(s, rate)
