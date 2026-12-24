extends Node
## AUTOLOAD "Journal": the survivor's field journal (read at the bench, drawn by Encyclopedia.gd).
##
## Pages get WRITTEN as the run goes on (content: scripts/journal/JournalEntries.gd). A page with a
## "lesson" teaches something the moment its last line is read: a small permanent edge for the run
## (wider repair windows, less storm damage...). So reading the notebook is a real part of play.
##
## API (safe to call from anywhere, any time):
##   Journal.trigger("hazard:Meteorites")  write every page / note waiting on that event
##   Journal.pages()                        written pages in display order (Encyclopedia reads this)
##   Journal.has_unread()                   something written but not read yet (bench shows "!")
##   Journal.mark_read(id)                  the Encyclopedia calls this when a page has been read to the end
##   Journal.lesson(id) -> bool             has the player learned that lesson
##   Journal.stat(name, n)                  run tally (repairs, perfects, deaths...), shown on the TALLY page
##   Journal.present()                      flush queued "new page" notices into the Notify feed now
##   Journal.write_all() / Journal.reset()  dev console / new game
##
## Pages only get written during a real run (SaveManager armed + a game world attached), so the
## tutorial and menus never write anything. Saved in user://journal.cfg, wiped on New Game.

signal changed

const PATH := "user://journal.cfg"
const VERSION := 3
const NOTICE_DELAY := 1.5

var _pages: Dictionary = {}    # id -> {"sol": int, "read": bool, "seen": int, "notes": [[note_index, sol], ...]}
var _order: Array = []         # ids in the order they were written
var _fired: Dictionary = {}    # trigger keys that already happened
var _queue: Array = []         # [{"title": String, "note": bool}] waiting for the notice
var _lessons: Dictionary = {}  # lesson id -> sol learned
var _stats: Dictionary = {}    # name -> int
var _notice_t := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_load()
	trigger("start", true)
	EventBus.hazard_started.connect(_on_hazard)
	EventBus.module_built.connect(_on_built)
	EventBus.module_broken.connect(func(_n: String) -> void: trigger("event:first_break"))

var died := false   ## set by the death sequence: new pages are only announced after a death

func _process(delta: float) -> void:
	return   # no live "journal updated" popups any more (see game.gd: after death only)
	if _queue.is_empty() or not recording():
		_notice_t = 0.0
		return
	_notice_t += delta
	if _notice_t >= NOTICE_DELAY:
		_notice_t = 0.0
		present()

func _on_hazard(hazard_name: String) -> void:
	trigger("hazard:" + hazard_name)

func _on_built(m: BaseModule) -> void:
	if is_instance_valid(m):
		trigger("item:" + m.module_name)

## True while a real run is being played (not the tutorial, not a menu).
func recording() -> bool:
	var sm := get_node_or_null("/root/SaveManager")
	return sm != null and (bool(sm.armed) or TestMode.active) and is_instance_valid(sm.get("_world"))

func on_day_start() -> void:
	for d in range(1, GameManager.current_sol + 1):
		trigger("day:%d" % d)

# ------------------------------------------------------------------ lessons + tally
func lesson(id: String) -> bool:
	return _lessons.has(id)

func stat(name: String, n: int = 1) -> void:
	if not recording():
		return
	_stats[name] = int(_stats.get(name, 0)) + n
	_save()

func stat_max(name: String, v: int) -> void:
	if recording() and v > int(_stats.get(name, 0)):
		_stats[name] = v
		_save()

func get_stat(name: String) -> int:
	return int(_stats.get(name, 0))

func _grant_lesson(id: String, quiet: bool) -> void:
	var l: Dictionary = _entry(id).get("lesson", {})
	if l.is_empty() or _lessons.has(str(l.get("id", ""))):
		return
	_lessons[str(l["id"])] = GameManager.current_sol
	if not quiet:
		var n := get_node_or_null("/root/Notify")
		if n != null:
			n.push("LESSON LEARNED", "%s: %s" % [str(l.get("name", "")), str(l.get("effect", ""))], "journal")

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
		return it.describe() + "\n\n" + it.stat_line()
	return str(_entry(id).get("text", ""))

func _text(id: String) -> String:
	var t := _base_text(id)
	var notes: Array = _entry(id).get("notes", [])
	for n in _pages[id]["notes"]:
		var i := int(n[0])
		if i < notes.size():
			t += "\n\nLATER, SOL %d\n%s" % [int(n[1]), str((notes[i] as Dictionary).get("text", ""))]
	var l: Dictionary = _entry(id).get("lesson", {})
	if not l.is_empty():   # always the last paragraph: reading it to the end is what teaches it
		t += "\n\nLESSON - %s\n%s" % [str(l.get("name", "")).to_upper(), str(l.get("effect", ""))]
	return t

## The tally page: generated fresh every time the book opens, never "unread".
func _tally() -> Dictionary:
	var learned: Array = []
	for e in JournalEntries.ENTRIES:
		var l: Dictionary = e.get("lesson", {})
		if not l.is_empty():
			learned.append(("[x] " if _lessons.has(str(l["id"])) else "[ ] ") + (str(l["name"]) if _lessons.has(str(l["id"])) else "???"))
	var t := "Keeping score. Mostly so I stop lying to myself.\n\n"
	t += "Sol: %d of 7\nMachines fixed: %d\nPerfect hits: %d\nBest repair streak: %d\nTimes I didn't make it: %d\n\n" % [
		GameManager.current_sol, get_stat("repairs"), get_stat("perfects"), get_stat("best_streak"), get_stat("deaths")]
	t += "LESSONS\n" + "\n".join(learned) + "\n\nEvery page with a lesson teaches it once I've read it to the last line."
	return {"id": "tally", "title": "The Tally", "text": t, "diagram": [], "sol": GameManager.current_sol,
		"fresh": false, "fresh_from": t.length()}

## Written pages in display order. Each: id, title, text, diagram, sol, fresh, fresh_from
## (fresh_from = character index in `text` where the not-yet-read writing starts).
func pages() -> Array:
	var out: Array = [_tally()]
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
			"fresh": not bool(d["read"]), "fresh_from": clampi(int(d["seen"]), 0, text.length()),
			"lesson": not (_entry(id).get("lesson", {}) as Dictionary).is_empty()})
	return out

func has_unread() -> bool:
	for id in _pages:
		if not bool(_pages[id]["read"]):
			return true
	return false

func mark_read(id: String) -> void:
	if not _pages.has(id):
		return
	var was := bool(_pages[id]["read"])
	_pages[id]["read"] = true
	_pages[id]["seen"] = _text(id).length()
	_grant_lesson(id, was)
	_save()
	changed.emit()

func mark_all_read() -> void:
	for id in _pages.keys():
		mark_read(id)

# ------------------------------------------------------------------ notification
## Pushes one journal card for everything written since the last one. Returns true if it showed.
func present() -> bool:
	if _queue.is_empty():
		return false
	var titles: Array = []
	for q in _queue:
		titles.append(str(q["title"]) + (" (new note)" if bool(q["note"]) else ""))
	_queue.clear()
	_save()
	var n := get_node_or_null("/root/Notify")
	if n != null:
		n.push("JOURNAL  +%d" % titles.size(), "", "journal", "journal")
	return true

func has_news() -> bool:
	return not _queue.is_empty() or has_unread()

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
	_lessons.clear()
	_stats.clear()
	trigger("start", true)

func debug_slip() -> void:
	if _queue.is_empty():
		_queue.append({"title": "Test page", "note": false})
	present()

## Drops everything in memory and goes back to what is on disk (end of a test run).
func reload() -> void:
	_pages.clear()
	_order.clear()
	_fired.clear()
	_queue.clear()
	_lessons.clear()
	_stats.clear()
	_load()
	trigger("start", true)

func _save() -> void:
	if TestMode.active:
		return
	var cfg := ConfigFile.new()
	cfg.set_value("journal", "version", VERSION)
	cfg.set_value("journal", "pages", _pages)
	cfg.set_value("journal", "order", _order)
	cfg.set_value("journal", "fired", _fired)
	cfg.set_value("journal", "queue", _queue)
	cfg.set_value("journal", "lessons", _lessons)
	cfg.set_value("journal", "stats", _stats)
	cfg.save(PATH)

func _load() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK or int(cfg.get_value("journal", "version", 0)) not in [1, 2, VERSION]:
		return
	var p: Variant = cfg.get_value("journal", "pages", {})
	var o: Variant = cfg.get_value("journal", "order", [])
	var f: Variant = cfg.get_value("journal", "fired", {})
	var q: Variant = cfg.get_value("journal", "queue", [])
	var l: Variant = cfg.get_value("journal", "lessons", {})
	var s: Variant = cfg.get_value("journal", "stats", {})
	if p is Dictionary and o is Array and f is Dictionary and q is Array:
		_pages = p
		_order = o
		_fired = f
		_queue = q
		_lessons = l if l is Dictionary else {}
		_stats = s if s is Dictionary else {}
		for id in _pages.keys():   # forget pages that no longer exist
			if not str(id).begins_with("item:") and _entry(str(id)).is_empty():
				_pages.erase(id)
		_order = _order.filter(func(id): return _pages.has(id))
		_fired.erase("start")
		for id in _pages.keys():   # older saves: pages already read teach their lesson
			if bool(_pages[id]["read"]):
				_grant_lesson(str(id), true)
