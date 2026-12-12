extends Node
## AUTOLOAD "Journal": the survivor's field journal, shown to the player as the Encyclopedia.
##
## The book is written as the run goes on. Nothing is "locked": a page simply hasn't been
## written yet. Content lives in scripts/journal/JournalEntries.gd (pure data, edit there).
##
## API (safe to call from anywhere, any time):
##   Journal.trigger("hazard:Meteorites")  write every page / note waiting on that event
##   Journal.pages()                        written pages in writing order (the Encyclopedia reads this)
##   Journal.has_unread()                   a page or note not read yet (the bench notebook shows "!")
##   Journal.mark_read(id)                  the Encyclopedia calls this once a page has been written out
##   Journal.present() -> bool              show the "Encyclopedia updated" slip for queued pages.
##                                          Only call at quiet moments: death, day clear, morning.
##   Journal.on_day_start()                 fires day:1..day:N (game.gd calls it)
##   Journal.write_all() / Journal.reset()  dev console / new game
##
## Pages only get written during a real run (SaveManager armed + a game world attached),
## so the tutorial and the menus never write anything. Progress is saved in user://journal.cfg
## and wiped when a New Game starts.

signal changed

const PATH := "user://journal.cfg"
const VERSION := 2

var _pages: Dictionary = {}    # id -> {"sol": int, "read": bool, "seen": int, "notes": [[note_index, sol], ...]}
var _order: Array = []         # ids in the order they were written
var _fired: Dictionary = {}    # trigger keys that already happened
var _queue: Array = []         # [{"title": String, "note": bool}] waiting for present()
var _layer: CanvasLayer

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_layer = CanvasLayer.new()
	_layer.layer = 125
	add_child(_layer)
	_load()
	trigger("start", true)
	EventBus.hazard_started.connect(_on_hazard)
	EventBus.module_built.connect(_on_built)
	EventBus.module_broken.connect(func(_n: String) -> void: trigger("event:first_break"))

func _on_hazard(hazard_name: String) -> void:
	trigger("hazard:" + hazard_name)

func _on_built(m: BaseModule) -> void:
	if is_instance_valid(m):
		trigger("item:" + m.module_name)

## True while a real run is being played (not the tutorial, not a menu).
func recording() -> bool:
	var sm := get_node_or_null("/root/SaveManager")
	return sm != null and bool(sm.armed) and is_instance_valid(sm.get("_world"))

func on_day_start() -> void:
	for d in range(1, GameManager.current_sol + 1):
		trigger("day:%d" % d)

# ------------------------------------------------------------------ writing
func trigger(key: String, force: bool = false) -> void:
	if _fired.has(key):
		return
	if not force and not recording():
		return
	_fired[key] = true
	var sol: int = GameManager.current_sol
	var quiet := key == "start"
	for e in JournalEntries.ENTRIES:
		var id := str(e.get("id", ""))
		if id == "":
			continue
		if str(e.get("unlock", "")) == key and not _pages.has(id):
			_write(id, sol, quiet)
			_announce(str(e.get("title", id)), false, quiet)
		elif _pages.has(id):
			var notes: Array = e.get("notes", [])
			for i in notes.size():
				if str((notes[i] as Dictionary).get("unlock", "")) == key and not _has_note(id, i):
					(_pages[id]["notes"] as Array).append([i, sol])
					_pages[id]["read"] = false
					_announce(str(e.get("title", id)), true, quiet)
	if key.begins_with("item:"):
		var item := ShopCatalog.by_id(key.substr(5))
		if item != null and not _pages.has(key):
			_write(key, sol, quiet)
			_announce(item.name, false, quiet)
	_save()
	changed.emit()

func _write(id: String, sol: int, quiet: bool) -> void:
	var notes_now: Array = []
	var notes: Array = _entry(id).get("notes", [])
	for i in notes.size():
		if _fired.has(str((notes[i] as Dictionary).get("unlock", ""))):
			notes_now.append([i, sol])   # its event already happened: write it in straight away
	_pages[id] = {"sol": sol, "read": quiet, "seen": 0, "notes": notes_now}
	_order.append(id)
	if quiet:
		_pages[id]["seen"] = _text(id).length()

func _has_note(id: String, i: int) -> bool:
	for n in _pages[id]["notes"]:
		if int(n[0]) == i:
			return true
	return false

func _announce(title: String, note: bool, quiet: bool) -> void:
	if quiet:
		return
	for q in _queue:
		if str(q["title"]) == title:
			return
	_queue.append({"title": title, "note": note})

# ------------------------------------------------------------------ reading
func _entry(id: String) -> Dictionary:
	for e in JournalEntries.ENTRIES:
		if str(e.get("id", "")) == id:
			return e
	return {}

func _base_text(id: String) -> String:
	if id.begins_with("item:"):
		var it := ShopCatalog.by_id(id.substr(5))
		if it == null:
			return ""
		var t := it.describe() + "\n\n" + it.stat_line()
		if it.fact != "":
			t += "\n\nWHY IT MATTERS\n" + it.fact
		return t
	return str(_entry(id).get("text", ""))

func _text(id: String) -> String:
	var t := _base_text(id)
	var notes: Array = _entry(id).get("notes", [])
	for n in _pages[id]["notes"]:
		var i := int(n[0])
		if i < notes.size():
			t += "\n\nLATER, SOL %d\n%s" % [int(n[1]), str((notes[i] as Dictionary).get("text", ""))]
	return t

## Written pages in writing order. Each: id, title, text, diagram, sol, fresh, fresh_from
## (fresh_from = character index in `text` where the not-yet-read writing starts).
func pages() -> Array:
	var out: Array = []
	for id in _order:
		if not _pages.has(id):
			continue
		var d: Dictionary = _pages[id]
		var title := ""
		var diagram: Array = []
		if str(id).begins_with("item:"):
			var it := ShopCatalog.by_id(str(id).substr(5))
			if it == null:
				continue
			title = it.name
			diagram = it.diagram
		else:
			var e := _entry(id)
			if e.is_empty():
				continue
			title = str(e.get("title", id))
			diagram = e.get("diagram", [])
		var text := _text(id)
		out.append({"id": id, "title": title, "text": text, "diagram": diagram, "sol": int(d["sol"]),
			"fresh": not bool(d["read"]), "fresh_from": clampi(int(d["seen"]), 0, text.length())})
	return out

func has_unread() -> bool:
	for id in _pages:
		if not bool(_pages[id]["read"]):
			return true
	return false

func mark_read(id: String) -> void:
	if not _pages.has(id):
		return
	_pages[id]["read"] = true
	_pages[id]["seen"] = _text(id).length()
	_save()
	changed.emit()

func mark_all_read() -> void:
	for id in _pages.keys():
		mark_read(id)

# ------------------------------------------------------------------ notification
## Shows the paper slip for everything written since the last one. Returns true if it showed.
func present() -> bool:
	if _queue.is_empty():
		return false
	var slip := Slip.new()
	slip.items = _queue.duplicate()
	_queue.clear()
	_save()
	_layer.add_child(slip)
	return true

func has_news() -> bool:
	return not _queue.is_empty()

# ------------------------------------------------------------------ dev / new game
func write_all() -> void:
	var keys: Array = []
	for e in JournalEntries.ENTRIES:
		keys.append(str(e.get("unlock", "")))
		for n in e.get("notes", []):
			keys.append(str((n as Dictionary).get("unlock", "")))
	for it in ShopCatalog.items():
		keys.append("item:" + it.id)
	for k in keys:
		if k != "":
			trigger(k, true)

func reset() -> void:
	_pages.clear()
	_order.clear()
	_fired.clear()
	_queue.clear()
	trigger("start", true)

func debug_slip() -> void:
	if _queue.is_empty():
		_queue.append({"title": "Test page", "note": false})
	present()

func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("journal", "version", VERSION)
	cfg.set_value("journal", "pages", _pages)
	cfg.set_value("journal", "order", _order)
	cfg.set_value("journal", "fired", _fired)
	cfg.set_value("journal", "queue", _queue)
	cfg.save(PATH)

func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK or int(cfg.get_value("journal", "version", 0)) not in [1, VERSION]:
		return
	var p: Variant = cfg.get_value("journal", "pages", {})
	var o: Variant = cfg.get_value("journal", "order", [])
	var f: Variant = cfg.get_value("journal", "fired", {})
	var q: Variant = cfg.get_value("journal", "queue", [])
	if p is Dictionary and o is Array and f is Dictionary and q is Array:
		_pages = p
		_order = o
		_fired = f
		_queue = q
		# v1 saves: keep what was written, forget pages that no longer exist, re-run "start"
		for id in _pages.keys():
			if not str(id).begins_with("item:") and _entry(str(id)).is_empty():
				_pages.erase(id)
		_order = _order.filter(func(id): return _pages.has(id))
		_fired.erase("start")

# ==================================================================
## The "Encyclopedia updated" paper slip: slides in bottom-right, holds, slides out.
class Slip extends Control:
	const HOLD := 6.5
	const S := 3.0
	var items: Array = []
	var t := 0.0
	var _scribbled := false
	var _font: Font

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST   # crisp pixel icon
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_font = GameFont.get_font()
		GameAudio.sfx("journal_note", -5.0, 0.0, 0.0)

	func _process(d: float) -> void:
		t += d
		if t > 0.4 and not _scribbled:
			_scribbled = true
			GameAudio.sfx("scribble", -12.0, 0.1, 0.0)
		if t > HOLD + 0.7:
			queue_free()
		queue_redraw()

	func _lines() -> Array:
		var out: Array = []
		for i in mini(items.size(), 4):
			var it: Dictionary = items[i]
			out.append(("+ %s  (new note)" if bool(it["note"]) else "+ %s") % str(it["title"]))
		if items.size() > 4:
			out.append("+ %d more" % (items.size() - 4))
		return out

	func _draw() -> void:
		var head := "JOURNAL UPDATED"
		var foot := "Read it at the bench in the base"
		var lines := _lines()
		var tw := _font.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		tw = maxf(tw, _font.get_string_size(foot, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x)
		for l in lines:
			tw = maxf(tw, _font.get_string_size(str(l), HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x)
		var icon_w := 16.0 * S
		var w := snappedf(icon_w + tw + 18.0 * S, S)
		var h := snappedf(30.0 + lines.size() * 20.0 + 34.0, S)
		var k_in := 1.0 - pow(1.0 - clampf(t / 0.35, 0.0, 1.0), 3.0)
		var k_out := pow(clampf((t - HOLD) / 0.5, 0.0, 1.0), 2.0)
		var x := snappedf(size.x - w - 24.0 + (1.0 - k_in + k_out) * (w + 48.0), S)
		var y := snappedf(size.y - h - 120.0, S)
		var ink := Color("170e2b")
		var paper := Color("fff1d6")
		draw_rect(Rect2(x + S, y + S, w, h), Color(0, 0, 0, 0.55))
		draw_rect(Rect2(x - S, y - S, w + S * 2.0, h + S * 2.0), Color("0c0e18"))
		draw_rect(Rect2(x, y, w, h), paper)
		draw_rect(Rect2(x, y + h - S, w, S), Color("e2cfae"))
		var ly := y + 30.0
		while ly < y + h - 8.0:   # ruled lines
			draw_rect(Rect2(x + S * 2.0, ly + 4.0, w - S * 4.0, 1.0), Color(0.45, 0.6, 0.78, 0.25))
			ly += 20.0
		draw_rect(Rect2(x + icon_w + 8.0 * S, y, 1.0, h), Color(0.8, 0.35, 0.3, 0.35))   # margin line
		draw_rect(Rect2(x + w * 0.42, y - S * 3.0, S * 14.0, S * 5.0), Color(0.94, 0.9, 0.74, 0.75))   # tape
		var icon := PixelKit.tex("journal")
		if icon != null:
			draw_texture_rect(icon, Rect2(x + S * 3.0, y + S * 4.0, icon_w, 11.0 * S), false)
		var tx := x + icon_w + 11.0 * S
		draw_string(_font, Vector2(tx, y + 22.0), head, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.55, 0.2, 0.1))
		var n := clampi(int((t - 0.35) / 0.18) + 1, 0, lines.size())   # lines get "written" one by one
		for i in n:
			draw_string(_font, Vector2(tx, y + 44.0 + i * 20.0), str(lines[i]), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, ink)
		draw_string(_font, Vector2(tx, y + h - 10.0), foot, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(ink, 0.6))
