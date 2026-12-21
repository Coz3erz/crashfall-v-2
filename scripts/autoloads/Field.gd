extends Node
## AUTOLOAD "Field". The Field Kit: carried items, timed status effects, and the Martian Garden.
##
## Carried items (ShopItem effect_type "carry") arrive in the rover crate like everything else and are
## used from a small hotbar: [Q] next, [F] use, [B] brew (inside the base).
## The garden is six soil plots outside the airlock. Every plant carries 2-3 GENES (status effects).
## Its name and its pixel colours come from those genes, so you can read a plant by looking at it.
## Harvest = 2 pods + 1 seed. A mature neighbour cross-pollinates the seed; solar flares mutate.
## Eat a pod raw (good genes at half strength, bad ones full) or brew two pods together inside:
## opposite genes cancel, duplicates concentrate, VOLATILE doubles everything and sets you on fire.
## Garden + seeds + pods + brews are the ONLY things that survive the night (saved in extensions.field).

const GOOD := ["SWIFT", "WARM", "BREATH", "MEND", "STEADY", "SPARK", "SIGHT"]
const BAD := ["BITTER", "DROWSY", "CHILL"]
const COL := {
	"SWIFT": Color(0.4, 0.9, 1.0), "WARM": Color(1.0, 0.55, 0.25), "BREATH": Color(0.55, 1.0, 0.6),
	"MEND": Color(1.0, 0.5, 0.62), "STEADY": Color(0.62, 0.68, 0.85), "SPARK": Color(1.0, 0.9, 0.3),
	"SIGHT": Color(0.78, 0.56, 1.0), "BITTER": Color(0.6, 0.62, 0.2), "DROWSY": Color(0.45, 0.32, 0.6),
	"CHILL": Color(0.82, 0.95, 1.0), "VOLATILE": Color(1.0, 0.28, 0.18), "AIRBURN": Color(0.9, 0.6, 0.5)}
const PRE := {"SWIFT": "Dash", "WARM": "Ember", "BREATH": "Lung", "MEND": "Balm", "STEADY": "Iron",
	"SPARK": "Volt", "SIGHT": "Seer", "BITTER": "Gall", "DROWSY": "Dusk", "CHILL": "Frost", "VOLATILE": "Flare"}
const SUF := {"SWIFT": "Sprint", "WARM": "Glow", "BREATH": "Leaf", "MEND": "Bloom", "STEADY": "Root",
	"SPARK": "Coil", "SIGHT": "Bud", "BITTER": "Thorn", "DROWSY": "Moss", "CHILL": "Rime", "VOLATILE": "Burst"}
## What each gene does (seconds at strength 1). Shown in the journal-style HUD tooltip.
const INFO := {"SWIFT": "+20% speed", "WARM": "+warmth", "BREATH": "+oxygen", "MEND": "+health",
	"STEADY": "-40% hazard damage", "SPARK": "+reactor charge", "SIGHT": "see next hazard",
	"BITTER": "-health", "DROWSY": "-30% speed", "CHILL": "-warmth", "VOLATILE": "x2 all, ignites you"}
const DUR := {"SWIFT": 8.0, "WARM": 20.0, "BREATH": 20.0, "MEND": 15.0, "STEADY": 30.0, "SPARK": 20.0,
	"SIGHT": 60.0, "BITTER": 10.0, "DROWSY": 10.0, "CHILL": 15.0, "AIRBURN": 20.0}
const CANCEL := [["WARM", "CHILL"], ["SWIFT", "DROWSY"], ["MEND", "BITTER"]]
const PLOTS := 6
const COLS := 3
const GROW_SECONDS := 100.0     ## daytime seconds per growth stage (plus one stage every night)
const REACH := 110.0

var plots: Array = []           ## [{genes: [], stage: 0..3, grow: float}]
var store := {"seeds": [], "pods": [], "brews": []}
var flare_today := false
var _morning: Dictionary = {}
var effects: Dictionary = {}    ## name -> {t, k}
var _crash_pending := false     ## stacked Speed Potion -> DROWSY when it wears off
var overclock_left := 0.0
var magnet_id := ""
var sel := 0
var _hud: Control
var _layer: CanvasLayer

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	for a in [["field_next", KEY_Q, JOY_BUTTON_RIGHT_STICK], ["field_use", KEY_F, JOY_BUTTON_LEFT_STICK], ["field_brew", KEY_B, JOY_BUTTON_BACK]]:
		if not InputMap.has_action(a[0]):
			InputMap.add_action(a[0], 0.22)
			var k := InputEventKey.new()
			k.physical_keycode = a[1]
			InputMap.action_add_event(a[0], k)
			var j := InputEventJoypadButton.new()
			j.button_index = a[2]
			InputMap.action_add_event(a[0], j)
	reset()
	EventBus.hazard_started.connect(_on_hazard)
	_layer = CanvasLayer.new()
	_layer.layer = 29
	add_child(_layer)
	_hud = Control.new()
	_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.draw.connect(_draw_hud)
	_layer.add_child(_hud)

# ================================================================ persistence
func reset() -> void:
	plots.clear()
	for i in PLOTS:
		plots.append({"genes": [], "stage": 0, "grow": 0.0})
	store = {"seeds": [_rand_seed(), _rand_seed()], "pods": [], "brews": []}   # the crash left a pouch of seeds
	flare_today = false
	_clear_day()
	_morning = _now()

func _now() -> Dictionary:
	return {"plots": plots.duplicate(true), "store": store.duplicate(true), "flare": flare_today}

func _apply(d: Variant) -> void:
	if not (d is Dictionary) or not (d.get("plots") is Array):
		return
	plots.clear()
	for p in d["plots"]:
		if p is Dictionary:
			plots.append({"genes": _genes(p.get("genes")), "stage": clampi(int(p.get("stage", 0)), 0, 3), "grow": float(p.get("grow", 0.0))})
	while plots.size() < PLOTS:
		plots.append({"genes": [], "stage": 0, "grow": 0.0})
	var s: Variant = d.get("store", {})
	store = {"seeds": [], "pods": [], "brews": []}
	if s is Dictionary:
		for k in ["seeds", "pods"]:
			for g in (s.get(k, []) if s.get(k) is Array else []):
				store[k].append(_genes(g))
		for b in (s.get("brews", []) if s.get("brews") is Array else []):
			if b is Dictionary:
				store["brews"].append(b)
	flare_today = bool(d.get("flare", false))

func _genes(v: Variant) -> Array:
	var out: Array = []
	if v is Array:
		for g in v:
			if COL.has(str(g)) and not out.has(str(g)):
				out.append(str(g))
	return out

func save_state(morning: bool) -> Dictionary:
	return {"now": _morning.duplicate(true) if morning else _now(), "morning": _morning.duplicate(true), "magnet": "" if morning else magnet_id}

func load_state(d: Variant) -> void:
	if not (d is Dictionary) or not d.has("now"):
		reset()
		return
	_apply(d.get("morning"))
	_morning = _now()
	_apply(d.get("now"))
	magnet_id = str(d.get("magnet", ""))

func revert_to_morning() -> void:
	_apply(_morning)
	_clear_day()

## End of a cleared day: crops grow one stage (two on a GROWTH SURGE), then this is the new morning.
func on_night() -> void:
	var n := 2 if GameManager.has_cond("GROWTH SURGE") else 1
	for p in plots:
		if not p["genes"].is_empty():
			p["stage"] = mini(3, int(p["stage"]) + n)
			p["grow"] = 0.0
	flare_today = false
	_clear_day()
	_morning = _now()

func _clear_day() -> void:
	effects.clear()
	_crash_pending = false
	overclock_left = 0.0
	magnet_id = ""

# ================================================================ genes
func _rand_gene() -> String:
	var r := randf()
	if r < 0.08:
		return "VOLATILE"
	if r < 0.3:
		return BAD[randi() % BAD.size()]
	return GOOD[randi() % GOOD.size()]

func _rand_seed() -> Array:
	var out: Array = []
	var n := 3 if randf() < 0.25 else 2
	while out.size() < n:
		var g := _rand_gene()
		if not out.has(g):
			out.append(g)
	return out

func plant_name(genes: Array) -> String:
	if genes.is_empty():
		return "?"
	var n: String = PRE.get(genes[0], "?") + " " + SUF.get(genes[1] if genes.size() > 1 else genes[0], "")
	return n + (" +" if genes.size() > 2 else "")

func _mutate(genes: Array) -> Array:
	var out := genes.duplicate()
	var g := _rand_gene()
	for i in 6:
		if not out.has(g):
			break
		g = _rand_gene()
	if not out.has(g):
		out[randi() % out.size()] = g
	return out

func _cross(a: Array, b: Array) -> Array:
	var out: Array = [a[randi() % a.size()]]
	var gb: String = b[randi() % b.size()]
	if not out.has(gb):
		out.append(gb)
	if randf() < 0.35:
		var pool := a + b
		var ex: String = pool[randi() % pool.size()]
		if not out.has(ex):
			out.append(ex)
	while out.size() < 2:
		var g := _rand_gene()
		if not out.has(g):
			out.append(g)
	return out.slice(0, 3)

func mutation_chance() -> float:
	return minf(0.9, 0.08 * (3.0 if GameManager.has_cond("SOLAR MAX") else 1.0) + (0.3 if flare_today else 0.0))

# ================================================================ effects
func apply(g: String, k: float, dur_mul := 1.0) -> void:
	if k <= 0.0 or not DUR.has(g):
		return
	var e: Dictionary = effects.get(g, {"t": 0.0, "k": 0.0})
	e["t"] = maxf(float(e["t"]), DUR[g] * dur_mul)
	e["k"] = maxf(float(e["k"]), k)
	effects[g] = e

func k_of(g: String) -> float:
	return float(effects[g]["k"]) if effects.has(g) else 0.0

func speed_mult() -> float:
	return clampf(1.0 + 0.2 * k_of("SWIFT") - 0.3 * k_of("DROWSY"), 0.45, 1.9)

func damage_mult() -> float:
	return 1.0 - 0.4 * minf(k_of("STEADY"), 1.5)

## genes -> strength. raw = eaten straight off the plant.
func consume(strengths: Dictionary, raw: bool) -> void:
	var mult := 1.0
	if strengths.has("VOLATILE"):
		mult = 2.0
		Hazards.ignite("A VOLATILE BREW")
	for g in strengths:
		if g == "VOLATILE":
			continue
		var k: float = float(strengths[g]) * mult * (0.5 if raw and GOOD.has(g) else 1.0)
		apply(g, k)
		if g == "SPARK":
			BaseManager.calculate_power()

## Two pods -> one brew. Opposites cancel, duplicates concentrate (x1.5).
func brew_of(a: Array, b: Array) -> Dictionary:
	var c := {}
	for g in a + b:
		c[g] = int(c.get(g, 0)) + 1
	for pair in CANCEL:
		var m := mini(int(c.get(pair[0], 0)), int(c.get(pair[1], 0)))
		for g in pair:
			if c.has(g):
				c[g] = int(c[g]) - m
	var out := {}
	for g in c:
		if int(c[g]) > 0:
			out[g] = 1.5 if int(c[g]) >= 2 else 1.0
	return out

func _process(delta: float) -> void:
	var ph := GameManager.current_phase
	var live := ph == GameManager.Phase.SURVIVE or ph == GameManager.Phase.ROVER
	_layer.visible = live and get_tree().get_first_node_in_group("player") != null and get_tree().current_scene != null and get_tree().current_scene.has_method("checkpoint_phase")
	if _layer.visible:
		_hud.queue_redraw()
	if ph != GameManager.Phase.SURVIVE:
		if not live and not effects.is_empty():
			effects.clear()
		return
	for p in plots:
		if not p["genes"].is_empty() and int(p["stage"]) < 3:
			p["grow"] = float(p["grow"]) + delta
			if p["grow"] >= GROW_SECONDS:
				p["grow"] = 0.0
				p["stage"] = int(p["stage"]) + 1
	_tick_effects(delta)
	if overclock_left > 0.0:
		overclock_left -= delta
		if overclock_left <= 0.0:
			BaseManager.reactor_energy = maxf(0.0, BaseManager.reactor_energy - 30.0)
			BaseManager.calculate_power()
			Notify.push("OVERCLOCK BURNED OUT", "The reactor lost 30% charge.", "warn")
	if magnet_id != "" and Engine.get_process_frames() % 30 == 0:
		_reapply_magnet()

func _tick_effects(delta: float) -> void:
	for g in effects.keys():
		var k := k_of(g)
		match g:
			"WARM":
				BaseManager.temp_level = minf(100.0, BaseManager.temp_level + 1.5 * k * delta)
			"BREATH":
				BaseManager.oxygen_level = minf(100.0, BaseManager.oxygen_level + 1.5 * k * delta)
			"MEND":
				BaseManager.health = minf(100.0, BaseManager.health + 1.5 * k * delta)
			"SPARK":
				BaseManager.reactor_energy = minf(100.0, BaseManager.reactor_energy + 1.0 * k * delta)
			"BITTER":
				Hazards._hurt(1.2 * k * delta, "POISONED BY A BITTER CROP", false)
			"CHILL":
				BaseManager.temp_level = maxf(0.0, BaseManager.temp_level - 1.5 * k * delta)
			"AIRBURN":
				BaseManager.oxygen_level = maxf(0.0, BaseManager.oxygen_level - 0.6 * k * delta)
		effects[g]["t"] = float(effects[g]["t"]) - delta
		if float(effects[g]["t"]) <= 0.0:
			effects.erase(g)
			if g == "SWIFT" and _crash_pending:
				_crash_pending = false
				apply("DROWSY", 1.0, 0.5)
				Notify.push("SPEED CRASH", "Two potions was one too many. Your legs are lead.", "warn")

# ================================================================ hotbar
func entries() -> Array:
	var out: Array = []
	for it in ShopCatalog.items():
		if it.effect_type == "carry" and GameManager.get_item_count(it.id) > 0:
			out.append({"kind": "item", "id": it.id, "name": it.name, "count": GameManager.get_item_count(it.id), "tag": it.category})
	for kind in ["seeds", "pods", "brews"]:
		var groups := {}
		var order: Array = []
		for x in store[kind]:
			var key := JSON.stringify(x)
			if not groups.has(key):
				groups[key] = 0
				order.append(x)
			groups[key] += 1
		for x in order:
			var genes: Array = x.keys() if x is Dictionary else x
			var nm := ("BREW " if kind == "brews" else "") + plant_name(genes)
			out.append({"kind": kind, "data": x, "genes": genes, "name": nm, "count": groups[JSON.stringify(x)],
				"tag": {"seeds": "SEED", "pods": "POD", "brews": "BREW"}[kind]})
	return out

func _player() -> Node2D:
	return get_tree().get_first_node_in_group("player") as Node2D

func _unhandled_input(event: InputEvent) -> void:
	if GameManager.current_phase != GameManager.Phase.SURVIVE and GameManager.current_phase != GameManager.Phase.ROVER:
		return
	var p := _player()
	if p == null or ("input_locked" in p and p.input_locked) or get_tree().paused:
		return
	var list := entries()
	if event.is_action_pressed("field_next") and not event.is_echo():
		if not list.is_empty():
			sel = posmod(sel + 1, list.size())
			GameAudio.sfx("ui_move", -12.0, 0.05, 0.1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("field_use") and not event.is_echo():
		if not list.is_empty():
			_use(list[clampi(sel, 0, list.size() - 1)], p)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("field_brew") and not event.is_echo():
		_brew(list, p)
		get_viewport().set_input_as_handled()

func _spend(id: String) -> void:
	GameManager.remove_from_inventory(id)
	if int(GameManager.equipped_loadout.get(id, 0)) > GameManager.get_item_count(id):
		GameManager.equipped_loadout[id] = GameManager.get_item_count(id)
	SaveManager.request_checkpoint("field")

func _say(t: String, b: String, kind := "info") -> void:
	Notify.push(t, b, kind)

func _use(e: Dictionary, p: Node2D) -> void:
	var surviving := GameManager.current_phase == GameManager.Phase.SURVIVE
	match e["kind"]:
		"seeds":
			var i := nearest_plot(p, true)
			if i < 0:
				_say("NO EMPTY PLOT NEARBY", "Plant seeds in the soil plots outside the airlock.", "warn")
				return
			plant(i, e["data"])
		"pods":
			if not surviving:
				return
			store["pods"].erase(e["data"])
			var s := {}
			for g in e["data"]:
				s[g] = 1.0
			consume(s, true)
			_say("ATE " + e["name"].to_upper(), "Raw: good genes at half strength.", "good")
		"brews":
			if not surviving:
				return
			store["brews"].erase(e["data"])
			consume(e["data"], false)
			_say("DRANK " + e["name"].to_upper(), "", "good")
		"item":
			if surviving or e["id"] == "Seed Pack":
				_use_item(e["id"], p)

func _use_item(id: String, p: Node2D) -> void:
	match id:
		"Speed Potion":
			if effects.has("SWIFT"):
				_crash_pending = true
				apply("SWIFT", 2.0, 3.0 / DUR["SWIFT"])
				effects["SWIFT"]["t"] = 3.0
				_say("DOUBLE DOSE", "+40% speed... and a crash coming.", "warn")
			else:
				apply("SWIFT", 1.0, 3.0 / DUR["SWIFT"])
				effects["SWIFT"]["t"] = 3.0
				_say("SPEED POTION", "+20% speed for 3 seconds. Go!", "good")
		"Heat Pack":
			apply("WARM", 1.3)
			apply("AIRBURN", 1.0)
			_say("HEAT PACK", "Warm for 20s. It burns air while it glows.", "good")
		"O2 Canister":
			var over := maxf(0.0, BaseManager.oxygen_level + 40.0 - 100.0)
			BaseManager.oxygen_level = minf(100.0, BaseManager.oxygen_level + 40.0)
			if over > 0.0:
				apply("CHILL", over / 20.0)
				_say("O2 CANISTER", "Vented the excess. Decompression chill.", "warn")
			else:
				_say("O2 CANISTER", "+40 oxygen.", "good")
		"Hazard Scanner":
			apply("SIGHT", 1.0, 1.5)
			_say("HAZARD SCANNER", "Next hazard countdown for 90s.", "good")
		"Overclock Chip":
			if not BaseManager.has_module("Reactor") or BaseManager.total_power <= 0.0:
				_say("NOTHING TO OVERCLOCK", "The reactor needs to be running.", "warn")
				return
			overclock_left = 30.0
			BaseManager.calculate_power()
			_say("OVERCLOCKED", "+50% reactor output for 30s, then it burns 30% charge.", "warn")
		"Seed Pack":
			store["seeds"].append(_rand_seed())
			store["seeds"].append(_rand_seed())
			_say("SEED PACK", "Two unknown seeds. Read their leaves once they sprout.", "good")
		"Fertilizer":
			var i := nearest_plot(p, false)
			if i < 0:
				_say("NO CROP NEARBY", "Use it next to a planted plot.", "warn")
				return
			var pl: Dictionary = plots[i]
			if int(pl["stage"]) < 3:
				pl["stage"] = int(pl["stage"]) + 1
				_say("FERTILIZED", plant_name(pl["genes"]) + " grew a stage.", "good")
			else:
				pl["genes"] = _mutate(pl["genes"])
				_say("FORCED MUTATION", "It became " + plant_name(pl["genes"]) + ".", "warn")
		"Spare Parts":
			var m := _nearest_module(p, func(x: BaseModule) -> bool: return x.is_broken and not x.requires_external_reset())
			if m == null:
				_say("NOTHING BROKEN NEARBY", "Stand next to a broken machine.", "warn")
				return
			m.repair_module()
			m.set_meta("fragile", true)
			_say("PATCHED " + m.module_name.to_upper(), "Fixed, but fragile: it fails twice as easily now.", "warn")
		"Magnetic Cables":
			var m := _nearest_module(p, func(x: BaseModule) -> bool:
				return x.can_accept_wires and not x.is_constructing and x.module_name != "Reactor" and x.module_name != "Solar Splitter")
			if m == null:
				_say("NO MACHINE NEARBY", "Stand next to the machine you want to lock.", "warn")
				return
			_magnetize(m)
			magnet_id = m.get_save_id(get_tree().current_scene)
			_say("MAGNETIC LOCK: " + m.module_name.to_upper(), "Its cables survive every hazard. It draws 1.5x power.", "good")
		_:
			return
	_spend(id)

func _magnetize(m: BaseModule) -> void:
	if m.has_meta("magnetic"):
		return
	m.set_meta("magnetic", true)
	m.power_draw *= 1.5
	BaseManager.calculate_power()

func _reapply_magnet() -> void:
	var world := get_tree().current_scene
	for m in BaseManager.active_modules:
		if is_instance_valid(m) and m.get_save_id(world) == magnet_id:
			_magnetize(m)
			return

func _nearest_module(p: Node2D, ok: Callable) -> BaseModule:
	var best: BaseModule = null
	var bd := INF
	for m in BaseManager.active_modules:
		if is_instance_valid(m) and ok.call(m):
			var d: float = m.get_center().distance_to(p.global_position)
			if d <= m.interact_radius() + 60.0 and d < bd:
				bd = d
				best = m
	return best

func _brew(list: Array, p: Node2D) -> void:
	if "is_outside" in p and p.is_outside:
		_say("BREW INSIDE", "You need the base's still to brew.", "warn")
		return
	var cur: Dictionary = list[clampi(sel, 0, list.size() - 1)] if not list.is_empty() else {}
	var pods: Array = store["pods"]
	if pods.size() < 2:
		_say("NEED TWO PODS", "Harvest ripe crops outside, then brew two together.", "warn")
		return
	var a: Array = cur["data"] if cur.get("kind", "") == "pods" else pods[0]
	pods.erase(a)
	var b: Array = pods[0]
	pods.erase(b)
	var res := brew_of(a, b)
	if res.is_empty():
		_say("IT FIZZLED", "The genes cancelled each other out. Wasted.", "warn")
		return
	store["brews"].append(res)
	GameAudio.sfx("repair_done", -8.0)
	_say("BREWED " + plant_name(res.keys()).to_upper(), ", ".join(res.keys()), "good")
	SaveManager.request_checkpoint("brew")

# ================================================================ garden
func nearest_plot(p: Node2D, want_empty: bool) -> int:
	if p == null or not ("is_outside" in p and p.is_outside):
		return -1
	for g in get_tree().get_nodes_in_group("garden_plot"):
		var i: int = g.index
		if g.center().distance_to(p.global_position) <= REACH and (plots[i]["genes"].is_empty() == want_empty):
			return i
	return -1

func plant(i: int, genes: Array) -> void:
	store["seeds"].erase(genes)
	plots[i] = {"genes": genes.duplicate(), "stage": 0, "grow": 0.0}
	GameAudio.sfx("ui_move", -6.0, 0.05, 0.1)
	_say("PLANTED " + plant_name(genes).to_upper(), "Ripe in 3 stages: one per night or %ds of daylight." % int(GROW_SECONDS), "good")
	SaveManager.request_checkpoint("plant")

func harvest(i: int) -> void:
	var pl: Dictionary = plots[i]
	var genes: Array = pl["genes"]
	store["pods"].append(genes.duplicate())
	store["pods"].append(genes.duplicate())
	var seed := genes.duplicate()
	var mate := -1
	for j in [i - 1, i + 1, i - COLS, i + COLS]:
		if j >= 0 and j < PLOTS and (j / COLS == i / COLS or absi(j - i) == COLS) and not plots[j]["genes"].is_empty() and int(plots[j]["stage"]) >= 2:
			mate = j
			break
	var note := "2 pods + 1 seed."
	if mate >= 0:
		seed = _cross(genes, plots[mate]["genes"])
		note = "Cross-pollinated with %s!" % plant_name(plots[mate]["genes"])
	if randf() < mutation_chance():
		seed = _mutate(seed)
		note += " The seed MUTATED."
	store["seeds"].append(seed)
	plots[i] = {"genes": [], "stage": 0, "grow": 0.0}
	GameAudio.sfx("repair_done", -6.0)
	_say("HARVESTED " + plant_name(genes).to_upper(), note, "good")
	SaveManager.request_checkpoint("harvest")

func plot_interact(i: int, p: Node2D) -> bool:
	var pl: Dictionary = plots[i]
	if pl["genes"].is_empty():
		if store["seeds"].is_empty():
			return false
		var list := entries()
		var cur: Dictionary = list[clampi(sel, 0, list.size() - 1)] if not list.is_empty() else {}
		plant(i, cur["data"] if cur.get("kind", "") == "seeds" else store["seeds"][0])
		return true
	if int(pl["stage"]) >= 3:
		harvest(i)
		return true
	return false

func _on_hazard(hname: String) -> void:
	if hname == "Dust Storm":
		var hit := 0
		for p in plots:
			if not p["genes"].is_empty() and not p["genes"].has("STEADY") and int(p["stage"]) > 0 and randf() < 0.5:
				p["stage"] = int(p["stage"]) - 1
				hit += 1
		if hit > 0:
			_say("STORM DAMAGED THE GARDEN", "%d crop(s) set back a stage. STEADY strains hold firm." % hit, "warn")
	elif hname == "Solar Flare":
		flare_today = true
		var mut := 0
		for p in plots:
			if not p["genes"].is_empty() and randf() < 0.35:
				p["genes"] = _mutate(p["genes"])
				mut += 1
		if mut > 0:
			_say("THE FLARE MUTATED %d CROP(S)" % mut, "Seeds harvested today mutate far more often.", "info")

func spawn_garden(world: Node, origin: Vector2) -> void:
	for i in PLOTS:
		var g := GardenPlot.new()
		g.index = i
		world.add_child(g)
		g.global_position = origin + Vector2(-560.0 + (i % COLS) * 124.0, 40.0 + (i / COLS) * 108.0)

# ================================================================ HUD
func _draw_hud() -> void:
	var c := _hud
	var font := GameFont.get_font()
	var vs := c.size
	var list := entries()
	var w := 380.0
	var x := vs.x * 0.5 - w * 0.5
	var y := vs.y - 92.0
	# active effects
	var ex := vs.x * 0.5
	var chips: Array = []
	for g in effects:
		chips.append("%s %d" % [g, ceili(float(effects[g]["t"]))])
	if overclock_left > 0.0:
		chips.append("OVERCLOCK %d" % ceili(overclock_left))
	if effects.has("SIGHT") and Hazards._state == 0 and Hazards._next_at >= 0.0:
		chips.append("NEXT HAZARD %ds" % maxi(0, ceili(Hazards._next_at - Hazards._timer)))
	var cw := 0.0
	for t in chips:
		cw += font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 22.0
	ex -= cw * 0.5
	for t in chips:
		var tw := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var gk: String = t.split(" ")[0]
		var col: Color = COL.get(gk, Color(1.0, 0.82, 0.35))
		c.draw_rect(Rect2(ex, y - 30.0, tw + 14.0, 20.0), Color(0.047, 0.055, 0.094, 0.92))
		c.draw_rect(Rect2(ex, y - 30.0, 4.0, 20.0), col)
		c.draw_string(font, Vector2(ex + 9.0, y - 15.0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)
		ex += tw + 22.0
	if list.is_empty():
		return
	sel = clampi(sel, 0, list.size() - 1)
	var e: Dictionary = list[sel]
	c.draw_rect(Rect2(x + 4, y + 4, w, 56), Color(0, 0, 0, 0.45))
	c.draw_rect(Rect2(x, y, w, 56), Color(0.047, 0.055, 0.094))
	c.draw_rect(Rect2(x + 4, y + 4, w - 8, 48), Color(0.106, 0.114, 0.169, 0.96))
	var genes: Array = e.get("genes", [])
	var acc: Color = COL.get(genes[0], Color(1.0, 0.82, 0.35)) if not genes.is_empty() else Color(1.0, 0.82, 0.35)
	c.draw_rect(Rect2(x + 4, y + 4, 4, 48), acc)
	var title := "%s  x%d" % [str(e["name"]).to_upper(), int(e["count"])]
	c.draw_string(font, Vector2(x + 16, y + 24), title, HORIZONTAL_ALIGNMENT_LEFT, w - 120.0, 15, Color(1.0, 0.95, 0.84))
	c.draw_string(font, Vector2(x + w - 14 - font.get_string_size(str(e["tag"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x, y + 22), str(e["tag"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, acc)
	var gx := x + 16.0
	for g in genes:
		var col: Color = COL.get(g, Color.WHITE)
		c.draw_rect(Rect2(gx, y + 33, 8, 8), col)
		var label: String = g
		if e.get("data") is Dictionary:
			label = "%s x%.1f" % [g, float(e["data"][g])]
		c.draw_string(font, Vector2(gx + 11, y + 42), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(col, 0.9))
		gx += font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 22.0
	var hint := "%s NEXT (%d/%d)   %s USE   %s BREW" % [InputSupport.label("field_next"), sel + 1, list.size(), InputSupport.label("field_use"), InputSupport.label("field_brew")]
	c.draw_string(font, Vector2(x, y + 74), hint, HORIZONTAL_ALIGNMENT_CENTER, w, 11, Color(0.65, 0.72, 0.82, 0.9))

# ================================================================ plot node
## One soil plot outside. Pure view of Field.plots[index]; the plant is drawn from its genes.
class GardenPlot extends Node2D:
	const SIZE := Vector2(96, 72)
	var index := 0
	var _t := 0.0
	var _near := false

	func _ready() -> void:
		add_to_group("garden_plot")
		z_index = 0
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	func center() -> Vector2:
		return global_position + SIZE * 0.5

	func _process(d: float) -> void:
		_t += d
		var p := get_tree().get_first_node_in_group("player") as Node2D
		_near = p != null and "is_outside" in p and p.is_outside and center().distance_to(p.global_position) <= Field.REACH
		queue_redraw()

	func _unhandled_input(event: InputEvent) -> void:
		if not _near or not event.is_action_pressed("interact") or event.is_echo():
			return
		var p := get_tree().get_first_node_in_group("player") as Node2D
		if p == null or ("current_wire" in p and p.current_wire != null) or ("is_build_mode" in p and p.is_build_mode):
			return
		if Field.plot_interact(index, p):
			get_viewport().set_input_as_handled()

	func _px(x: float, y: float, w: float, h: float, c: Color) -> void:
		draw_rect(Rect2(x * 4.0, y * 4.0, w * 4.0, h * 4.0), c)

	func _draw() -> void:
		var out := Color(0.047, 0.055, 0.094)
		_px(-1, -1, 26, 20, out)
		_px(0, 0, 24, 18, Color(0.36, 0.17, 0.11))
		for r in 3:
			_px(1, 3 + r * 5, 22, 1, Color(0.26, 0.11, 0.08))
		_px(0, 0, 24, 1, Color(0.5, 0.26, 0.17))
		var pl: Dictionary = Field.plots[index]
		var genes: Array = pl["genes"]
		if not genes.is_empty():
			var st := int(pl["stage"])
			var c0: Color = Field.COL.get(genes[0], Color.GREEN)
			var c1: Color = Field.COL.get(genes[1] if genes.size() > 1 else genes[0], c0)
			var stem := Color(0.3, 0.55, 0.25).lerp(c0, 0.25)
			var sway := roundf(sin(_t * 1.6 + index) * 0.6)
			var bx := 11.0
			if st == 0:
				_px(bx, 12, 2, 2, c0.darkened(0.3))
			else:
				var h := 3.0 + st * 3.0
				_px(bx, 14 - h, 2, h, stem)
				_px(bx - 3 + sway, 14 - h + 2, 3, 2, c0)
				_px(bx + 2 + sway, 14 - h + 3, 3, 2, c1)
				if st >= 2:
					_px(bx - 4 + sway, 14 - h + 5, 4, 2, c1.darkened(0.15))
					_px(bx + 2 + sway, 14 - h + 6, 4, 2, c0.darkened(0.15))
				if st >= 3:
					var bob := roundf(sin(_t * 3.0 + index) * 0.5)
					var tip := 14 - h - 2 + bob
					_px(bx - 1 + sway, tip, 4, 3, c0)
					if genes.size() > 2:
						_px(bx + 3 + sway, tip + 1, 2, 2, Field.COL.get(genes[2], c1))
					_px(bx + sway, tip + 1, 2, 1, Color(1, 1, 1, 0.7))
					if genes.has("VOLATILE") and fmod(_t, 0.6) < 0.3:
						_px(bx - 2 + sway, tip - 1, 6, 1, Color(1.0, 0.4, 0.2, 0.8))
			# growth pips
			for s in 3:
				_px(18 + s * 2, 15, 1, 1, c0 if s < st else Color(0.2, 0.1, 0.08))
		if _near:
			var txt := "EMPTY PLOT"
			if genes.is_empty():
				txt = "%s  PLANT SEED" % InputSupport.label("interact") if not Field.store["seeds"].is_empty() else "EMPTY - NO SEEDS"
			elif int(pl["stage"]) >= 3:
				txt = "%s RIPE  %s HARVEST" % [Field.plant_name(genes).to_upper(), InputSupport.label("interact")]
			else:
				txt = "%s  %d/3  %s" % [Field.plant_name(genes).to_upper(), int(pl["stage"]), " ".join(genes)]
			PixelKit.plate(self, Vector2(SIZE.x * 0.5, -26.0), txt, Color(0.55, 1.0, 0.7), 12)
