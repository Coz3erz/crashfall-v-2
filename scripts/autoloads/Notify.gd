extends CanvasLayer
## AUTOLOAD "Notify": the one notification feed. Compact cards stack on the right edge, newest on
## top. Identical messages merge into one card with a "x3" counter instead of piling up, at most
## MAX cards are visible (older ones fade out early), and each card shows a thin timer line.
##
##   Notify.push("DUST STORM", "-25 health. Every cable ripped loose.", "danger")
##   kinds: info (cyan) | good (green) | warn (amber) | danger (red) | journal (paper card)
##   key: optional merge key (defaults to title + body)
##
## Warnings that need to STAY on screen (outage, incoming flare/meteors) are the single hazard
## banner in Hazards.gd, not cards. Pauses with the game, so nothing expires behind a menu.

const W := 320.0
const MAX := 2
const PAD := 12.0
const GAP := 8.0
const KINDS := {
	"info": Color(0.45, 0.9, 1.0), "good": Color(0.45, 1.0, 0.6), "warn": Color(1.0, 0.78, 0.3),
	"danger": Color(1.0, 0.4, 0.32), "journal": Color(0.62, 0.24, 0.12)}
const LIFE := {"info": 2.6, "good": 2.4, "warn": 4.0, "danger": 5.0, "journal": 4.0}

var _items: Array = []
var _ui: Control

func _ready() -> void:
	layer = 64
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_ui = Control.new()
	_ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.draw.connect(_draw_ui)
	add_child(_ui)
	get_tree().scene_changed.connect(clear)

func push(title: String, body: String = "", kind: String = "info", key: String = "") -> void:
	if kind == "info" or kind == "good":
		return   # confirmations show in the world / on the belt; only problems pop up
	if not KINDS.has(kind):
		kind = "info"
	if key == "":
		key = title + "|" + body
	for it in _items:
		if it["key"] == key and float(it["age"]) < float(it["life"]) - 0.5:
			it["count"] = int(it["count"]) + 1
			it["body"] = body
			it["lines"] = []
			it["age"] = minf(float(it["age"]), 0.3)
			it["bump"] = 1.0
			return
	if kind == "info" or kind == "good":   # minor news replaces minor news instead of stacking
		for i in range(_items.size() - 1, -1, -1):
			if _items[i]["kind"] == "info" or _items[i]["kind"] == "good":
				_items.remove_at(i)
	_items.push_front({"title": title, "body": body, "kind": kind, "key": key, "count": 1, "age": 0.0,
		"life": float(LIFE[kind]), "y": -1.0, "bump": 0.0, "lines": []})
	if kind == "danger":
		GameAudio.sfx("banner_hit", -14.0, 0.05, 0.15)
	elif kind == "journal":
		GameAudio.sfx("journal_note", -8.0, 0.0, 0.2)
	else:
		GameAudio.sfx("ui_move", -12.0, 0.05, 0.1)

func clear() -> void:
	_items.clear()

func _font() -> Font:
	return GameFont.get_font()

func _wrap(text: String, fs: int, w: float) -> Array:
	var out: Array = []
	var f := _font()
	for para in text.split("\n"):
		var cur := ""
		for word in para.split(" ", false):
			var test := word if cur == "" else cur + " " + word
			if cur != "" and f.get_string_size(test, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > w:
				out.append(cur)
				cur = word
			else:
				cur = test
		out.append(cur)
	return out

func _height(it: Dictionary) -> float:
	if (it["lines"] as Array).is_empty() and str(it["body"]) != "":
		it["lines"] = _wrap(str(it["body"]), 12, W - PAD * 2.0 - 10.0)
	return PAD * 2.0 + 16.0 + (it["lines"] as Array).size() * 16.0 + (4.0 if str(it["body"]) != "" else -2.0)

func _process(delta: float) -> void:
	for i in range(_items.size() - 1, -1, -1):
		var it: Dictionary = _items[i]
		it["age"] = float(it["age"]) + delta
		it["bump"] = maxf(0.0, float(it["bump"]) - delta * 3.0)
		if i >= MAX:   # too many: the oldest fade out early
			it["age"] = maxf(float(it["age"]), float(it["life"]) - 0.35)
		if float(it["age"]) >= float(it["life"]):
			_items.remove_at(i)
	var y := 0.0
	for it in _items:
		if float(it["y"]) < 0.0:
			it["y"] = y
		it["y"] = lerpf(float(it["y"]), y, 1.0 - exp(-14.0 * delta))
		y += _height(it) + GAP
	_ui.queue_redraw()

func _draw_ui() -> void:
	if _items.is_empty():
		return
	var vs := _ui.size
	var f := _font()
	var top := maxf(150.0, vs.y * 0.22)
	for it in _items:
		var age := float(it["age"])
		var life := float(it["life"])
		var k_in := 1.0 - pow(1.0 - clampf(age / 0.25, 0.0, 1.0), 3.0)
		var a := clampf((life - age) / 0.35, 0.0, 1.0)
		var h := _height(it)
		var x := snappedf(vs.x - W - 20.0 + (1.0 - k_in) * (W + 40.0) - float(it["bump"]) * 6.0, 2.0)
		var y := snappedf(top + float(it["y"]), 2.0)
		var kind := str(it["kind"])
		var acc: Color = KINDS[kind]
		var paper := kind == "journal"
		var bg := Color("fff1d6") if paper else Color(0.075, 0.08, 0.125, 0.94)
		var ink := Color("170e2b") if paper else Color(1.0, 0.95, 0.84)
		_ui.draw_rect(Rect2(x + 4, y + 4, W, h), Color(0, 0, 0, 0.5 * a))
		_ui.draw_rect(Rect2(x - 2, y - 2, W + 4, h + 4), Color(0.047, 0.055, 0.094, a))
		_ui.draw_rect(Rect2(x, y, W, h), Color(bg, bg.a * a))
		_ui.draw_rect(Rect2(x, y, 6, h), Color(acc, a))
		if paper:   # ruled lines + margin, like the notebook
			var ly := y + PAD + 22.0
			while ly < y + h - 6.0:
				_ui.draw_rect(Rect2(x + 10, ly, W - 14, 1), Color(0.45, 0.6, 0.78, 0.3 * a))
				ly += 16.0
		var title := str(it["title"])
		var tfs := Diagram.fit_size(f, title, W - PAD * 2.0 - 50.0, 18.0, 14, 9)
		_ui.draw_string(f, Vector2(x + PAD + 6, y + PAD + 12), title, HORIZONTAL_ALIGNMENT_LEFT, -1, tfs, Color(acc.lightened(0.15) if not paper else acc, a))
		if int(it["count"]) > 1:
			var c := "x%d" % int(it["count"])
			var cw := f.get_string_size(c, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			_ui.draw_string(f, Vector2(x + W - PAD - cw, y + PAD + 12), c, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(ink, a))
		var ly2 := y + PAD + 32.0
		for line in it["lines"]:
			_ui.draw_string(f, Vector2(x + PAD + 6, ly2), str(line), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(ink, 0.92 * a))
			ly2 += 16.0
		var left := clampf(1.0 - age / life, 0.0, 1.0)   # timer line
		_ui.draw_rect(Rect2(x + 6, y + h - 2, (W - 6) * left, 2), Color(acc, 0.6 * a))
