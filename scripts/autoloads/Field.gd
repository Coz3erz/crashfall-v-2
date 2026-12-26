extends Node
## AUTOLOAD "Field". The Field Kit: carried items, timed status effects, and the Martian Garden.
##
## Carried items (ShopItem effect_type "carry") arrive in the rover crate like everything else and are
## used from a small hotbar: [Q] next, [F] use, [B] brew (inside the base).
## The garden is up to three patches of dirt dug outside with the Hoe. Every plant is one kind (NAMES) with
## one effect (DOES). Picking it gives 2 plants + its seed. Eat them raw or brew them in the lab.
## Garden + seeds + pods + brews are the ONLY things that survive the night (saved in extensions.field).

const GOOD := ["SWIFT", "WARM", "BREATH", "MEND", "STEADY", "SPARK", "SIGHT"]
const COL := {
	"SWIFT": Color(0.4, 0.9, 1.0), "WARM": Color(1.0, 0.55, 0.25), "BREATH": Color(0.55, 1.0, 0.6),
	"MEND": Color(1.0, 0.5, 0.62), "STEADY": Color(0.62, 0.68, 0.85), "SPARK": Color(1.0, 0.9, 0.3),
	"SIGHT": Color(0.78, 0.56, 1.0), "BITTER": Color(0.6, 0.62, 0.2), "DROWSY": Color(0.45, 0.32, 0.6),
	"CHILL": Color(0.82, 0.95, 1.0), "AIRBURN": Color(0.9, 0.6, 0.5),
	"ANCHOR": Color(0.75, 0.7, 0.6), "FILTER": Color(0.6, 0.95, 0.85), "SLOW": Color(0.55, 0.5, 0.6)}
## Every plant is one kind with one name. The kind is also its row in sprites/garden/crops.png.
const NAMES := {"SWIFT": "Dashberry", "WARM": "Ember Pepper", "BREATH": "Puffleaf", "MEND": "Balm Flower",
	"STEADY": "Iron Cap", "SPARK": "Volt Corn", "SIGHT": "Seer Bulb"}
const DOES := {"SWIFT": "Run faster", "WARM": "Warms you up", "BREATH": "Gives you air", "MEND": "Heals you",
	"STEADY": "Take less damage", "SPARK": "More reactor power", "SIGHT": "See the next hazard coming"}
## Tags above the hotbar while something is active.
const TAGS := {"SWIFT": "FASTER", "WARM": "WARMING UP", "BREATH": "EXTRA AIR", "MEND": "HEALING", "STEADY": "TOUGH",
	"SPARK": "MORE POWER", "SIGHT": "FORESIGHT", "BITTER": "SICK", "DROWSY": "TIRED", "CHILL": "COLD", "AIRBURN": "LOSING AIR",
	"ANCHOR": "ANCHORED", "FILTER": "CLEAN AIR", "SLOW": "SLOWED"}
const DUR := {"SWIFT": 8.0, "WARM": 20.0, "BREATH": 20.0, "MEND": 15.0, "STEADY": 30.0, "SPARK": 20.0,
	"SIGHT": 60.0, "BITTER": 10.0, "DROWSY": 10.0, "CHILL": 15.0, "AIRBURN": 20.0,
	"ANCHOR": 60.0, "FILTER": 90.0, "SLOW": 60.0}
const KIT_SLOTS := 6            ## hotbar slots (Baldi-style: few, so every slot matters)
const MAX_PLOTS := 3            ## dirt piles you can have at once
const GROW_SECONDS := 60.0      ## fallback only; real timing comes from _need() (scales with day length)
const REACH := 110.0

var plots: Array = []           ## [{genes: [], stage: 0..3, grow: float}]
var store := {"seeds": [], "pods": [], "brews": []}
var owed := 0.0                 ## kg owed to TOMORROW's rover (crafting). Negative = bonus (Signal Flare).
var owed_today := 0.0           ## what was owed into today's rover (applied in GameManager.budget_for_day)
var chest: Array = []           ## what's in the storage chest (same stacks as the bag), kept overnight
var tutorial := false           ## the briefing shows the hotbar too, although no day is running
var kit := {}                   ## carry item id -> count, kept overnight (your pockets)
var flare_lit := false
var _morning: Dictionary = {}
var effects: Dictionary = {}    ## name -> {t, k}
var _crash_pending := false     ## stacked Speed Potion -> DROWSY when it wears off
var overclock_left := 0.0
var magnet_id := ""
var arrestor_charges := 0       ## Surge Arrestor: eats the next power surge
var gathered := {}               ## outside resource node ids already picked this run
var outside: Node = null        ## OutsideWorld (set by game.gd)
var drip_today := false         ## Drip Line: everything grows twice as fast
var soil_loose := 0.0           ## seconds the ground stays loose enough to till by hand (storm/quake/meteors)
var sel := 0
var test_belt: Array = []       ## the 6 hotbar picks of a test run (everything is endless there)
var inv_rect := Rect2()         ## the INV tab, in HUD space
var _hud: Control
var _layer: CanvasLayer

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	for a in [["field_next", KEY_Q, JOY_BUTTON_LEFT_SHOULDER], ["field_use", KEY_F, JOY_BUTTON_Y], ["field_brew", KEY_B, JOY_BUTTON_BACK], ["field_drop", KEY_G, JOY_BUTTON_DPAD_DOWN]]:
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
	plots.clear()   # no plots at all: the Hoe makes them, anywhere outside
	_sync_garden()
	test_belt = []
	_benches.clear()
	pack = []
	chest = []
	store = {"seeds": [], "pods": [], "brews": []}   # no seeds: they have to be found out on the plain
	owed = 0.0
	owed_today = 0.0
	kit = {}
	gathered = {}
	_clear_day()
	_morning = _now()

func _now() -> Dictionary:
	return {"plots": plots.duplicate(true), "store": store.duplicate(true), "owed": owed, "owed_today": owed_today, "kit": kit.duplicate(), "lit": flare_lit, "gathered": gathered.keys(), "pack": pack.duplicate(true), "chest": chest.duplicate(true)}

func _apply(d: Variant) -> void:
	if not (d is Dictionary) or not (d.get("plots") is Array):
		return
	plots.clear()
	for p in d["plots"]:
		if p is Dictionary:
			var gs := _genes(p.get("genes"))
			var pos: Variant = p.get("pos")
			var has_pos: bool = pos is Array and (pos as Array).size() >= 2
			if not has_pos and gs.is_empty():
				continue   # old fixed plots that were never used: gone
			plots.append({"genes": gs, "stage": clampi(int(p.get("stage", 0)), 0, 3), "grow": float(p.get("grow", 0.0)), "soil": 1, "cover": clampi(int(p.get("cover", 0)), 0, 2),
				"pos": [float(pos[0]), float(pos[1])] if has_pos else null})
	var s: Variant = d.get("store", {})
	store = {"seeds": [], "pods": [], "brews": []}
	if s is Dictionary:
		for k in ["seeds", "pods"]:
			for g in (s.get(k, []) if s.get(k) is Array else []):
				if not _genes(g).is_empty():
					store[k].append(_genes(g))
		for b in (s.get("brews", []) if s.get("brews") is Array else []):
			if b is Dictionary and not _clean_brew(b).is_empty():
				store["brews"].append(_clean_brew(b))
	owed = float(d.get("owed", 0.0))
	owed_today = float(d.get("owed_today", 0.0))
	flare_lit = bool(d.get("lit", false))
	pack = _clean_stacks(d.get("pack"))
	chest = _clean_stacks(d.get("chest"))
	gathered = {}
	for g in (d.get("gathered", []) if d.get("gathered") is Array else []):
		gathered[str(g)] = true
	kit = {}
	var k: Variant = d.get("kit", {})
	if k is Dictionary:
		for id in k:
			if ShopCatalog.by_id(str(id)) != null:
				kit[str(id)] = maxi(0, int(k[id]))

func _clean_stacks(v: Variant) -> Array:
	var out: Array = []
	for q in (v if v is Array else []):
		if not (q is Dictionary and q.has("kind") and int(q.get("n", 0)) > 0):
			continue
		if q["kind"] == "item":
			if ShopCatalog.by_id(str(q.get("id", ""))) != null:
				_stack_add(out, q, int(q["n"]))
			continue
		var data: Variant = _clean_brew(q["data"]) if q.get("data") is Dictionary else _genes(q.get("data"))
		if not data.is_empty():
			_stack_add(out, {"kind": q["kind"], "data": data}, int(q["n"]))
	return out

## Gathered/crafted/leftover gear goes back in your pockets at dawn (never into the crate, never refunded).
func restore_kit() -> void:
	for id in kit:
		var n: int = int(kit[id])
		if n <= 0 or not GameManager.inventory.has(id):
			continue
		if GameManager.get_item_count(id) == 0 and not has_free_slot():
			_pack_add({"kind": "item", "id": id}, n)   # the hotbar is full: it waits in the bag
			continue
		GameManager.inventory[id] = maxi(int(GameManager.inventory[id]), n)
		GameManager.equipped_loadout[id] = maxi(int(GameManager.equipped_loadout.get(id, 0)), n)

## Saves from before plants were simplified can hold several genes: the first good one decides the kind.
func _genes(v: Variant) -> Array:
	if v is Array:
		for g in v:
			if GOOD.has(str(g)):
				return [str(g)]
		if not v.is_empty():
			return [GOOD[absi(hash(str(v))) % GOOD.size()]]
	return []

func _clean_brew(b: Dictionary) -> Dictionary:
	var out := {}
	for g in b:
		if GOOD.has(str(g)) or str(g) == "_d":
			out[str(g)] = float(b[g])
	return out if not brew_genes(out).is_empty() else {}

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
	var surge := 2.0 if GameManager.has_cond("GROWTH SURGE") else 1.0
	for p in plots:
		if not p["genes"].is_empty() and int(p["stage"]) < 3:
			# the night counts as 0.7 of a day of growth 
			var g := float(p["grow"]) + 0.7 * GameManager.day_length * surge
			var need := _need(p)
			while g >= need and int(p["stage"]) < 3:
				g -= need
				p["stage"] = int(p["stage"]) + 1
			p["grow"] = g if int(p["stage"]) < 3 else 0.0
	kit = {}
	for it in ShopCatalog.items():
		if it.effect_type == "carry" and int(GameManager.inventory.get(it.id, 0)) > 0:
			kit[it.id] = int(GameManager.inventory[it.id])
	owed_today = owed
	owed = 0.0
	flare_lit = false
	_clear_day()
	_morning = _now()

func _clear_day() -> void:
	effects.clear()
	_crash_pending = false
	overclock_left = 0.0
	magnet_id = ""
	soil_loose = 0.0
	arrestor_charges = 0
	drip_today = false

# ================================================================ genes
func _rand_seed() -> Array:
	return [GOOD.pick_random()]

func plant_name(genes: Array) -> String:
	if genes.is_empty():
		return "?"
	return str(NAMES.get(genes[0], "Plant")) + (" Mix" if genes.size() > 1 else "")

# ================================================================ effects
func apply(g: String, k: float, dur_mul := 1.0) -> void:
	if k <= 0.0 or not DUR.has(g):
		return
	Journal.trigger("event:effect")
	var e: Dictionary = effects.get(g, {"t": 0.0, "k": 0.0})
	e["t"] = maxf(float(e["t"]), DUR[g] * dur_mul)
	e["k"] = maxf(float(e["k"]), k)
	effects[g] = e
	if g == "SPARK":
		BaseManager.calculate_power()

func k_of(g: String) -> float:
	return float(effects[g]["k"]) if effects.has(g) else 0.0

func speed_mult() -> float:
	return clampf(1.0 + 0.2 * k_of("SWIFT") - 0.3 * k_of("DROWSY") - 0.15 * k_of("SLOW") - (0.1 if effects.has("ANCHOR") else 0.0), 0.45, 1.9) * TestMode.walk_speed

func damage_mult() -> float:
	return 1.0 - 0.4 * minf(k_of("STEADY"), 1.5)

## genes -> strength. raw = eaten straight off the plant.
func consume(strengths: Dictionary) -> void:
	for g in strengths:
		if str(g).begins_with("_"):
			continue
		apply(g, float(strengths[g]), float(strengths.get("_d", 1.0)))

func _process(delta: float) -> void:
	var ph := GameManager.current_phase
	var live := ph == GameManager.Phase.SURVIVE or ph == GameManager.Phase.ROVER
	var want := tutorial or ph == GameManager.Phase.SURVIVE and get_tree().get_first_node_in_group("player") != null and get_tree().current_scene != null and get_tree().current_scene.has_method("checkpoint_phase") and not Transition.transitioning
	_hud_a = move_toward(_hud_a, 1.0 if want else 0.0, delta * (2.0 if want else 6.0))   # fades in after the rover, never pops
	if _garden_world != null and is_instance_valid(_garden_world) and _garden_nodes.size() != plots.size():
		_sync_garden()
	_layer.visible = _hud_a > 0.01
	_hud.modulate.a = _hud_a
	_hud.position.y = (1.0 - _hud_a) * 40.0
	if _layer.visible:
		_hud.queue_redraw()
	if live and Engine.get_process_frames() % 20 == 0:
		spill()
	if ph != GameManager.Phase.SURVIVE:
		if not live and not effects.is_empty():
			effects.clear()
		return
	for p in plots:
		if not p["genes"].is_empty() and int(p["stage"]) < 3:
			p["grow"] = float(p["grow"]) + delta * (2.0 if drip_today else 1.0)
			if p["grow"] >= _need(p):
				p["grow"] = 0.0
				p["stage"] = int(p["stage"]) + 1
	_tick_effects(delta)
	soil_loose = maxf(0.0, soil_loose - delta)
	if overclock_left > 0.0:
		overclock_left -= delta
		if overclock_left <= 0.0:
			BaseManager.calculate_power()
			var hot := BaseManager.active_modules.filter(func(m: Variant) -> bool: return is_instance_valid(m) and m.is_powered and not m.is_broken and not m.module_name in ["Reactor", "Solar Panel"] and not m.module_name in BaseManager.FURNITURE)
			if not hot.is_empty():
				BaseManager.break_module_with_fx(hot.pick_random(), true)
			Notify.push("OVERCLOCK BURNED OUT", "It took a machine with it." if not hot.is_empty() else "", "warn")
	_pop = move_toward(_pop, 0.0, delta * 5.0)
	_drop_armed = maxf(0.0, _drop_armed - delta)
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
			"BITTER":
				Hazards._hurt(1.2 * k * delta, "POISONED BY A BITTER CROP", false)
			"CHILL":
				BaseManager.temp_level = maxf(0.0, BaseManager.temp_level - 1.5 * k * delta)
			"AIRBURN":
				BaseManager.oxygen_level = maxf(0.0, BaseManager.oxygen_level - 0.6 * k * delta)
		effects[g]["t"] = float(effects[g]["t"]) - delta
		if float(effects[g]["t"]) <= 0.0:
			effects.erase(g)
			if g == "SPARK":
				BaseManager.calculate_power()
			if g == "SWIFT" and _crash_pending:
				_crash_pending = false
				apply("DROWSY", 1.0, 0.5)
				Notify.push("SPEED CRASH", "Two potions was one too many. Your legs are lead.", "warn")

# ================================================================ hotbar (6 slots, Minecraft/Baldi style)
## Workbench recipes: two items in, one stack out. Cost = kg taken off TOMORROW's rover.
const RECIPES := {
	"Scrap Metal+Scrap Metal": ["Patch Kit", 2, 60.0],
	"Scrap Metal+Spare Parts": ["Patch Kit", 2, 40.0],
	"Ice Shard+Ice Shard": ["Water Flask", 2, 30.0],
	"Heat Pack+Ice Shard": ["Water Flask", 2, 20.0],
	"Meteor Shard+Scrap Metal": ["Meteor Battery", 1, 80.0],
	"Meteor Shard+Meteor Shard": ["Signal Flare", 1, 100.0],
	"Regolith+Regolith": ["Fertilizer", 2, 40.0],
	"Fertilizer+Regolith": ["Rich Compost", 1, 50.0],
	"Regolith+Scrap Metal": ["Storm Shroud", 1, 70.0],
	"O2 Canister+Water Flask": ["O2 Canister", 2, 30.0],
	"Heat Pack+Meteor Shard": ["Heat Pack", 3, 40.0],
	"Meteor Battery+Overclock Chip": ["Overclock Chip", 2, 120.0],
	"Hazard Scanner+Meteor Shard": ["Hazard Scanner", 2, 60.0],
	"Speed Potion+Water Flask": ["Speed Potion", 2, 30.0],
	"Iron Nodule+Scrap Metal": ["Reinforced Plate", 1, 80.0],
	"Iron Nodule+Iron Nodule": ["Cable Clamps", 1, 60.0],
	"Iron Nodule+Meteor Shard": ["Thermite Charge", 1, 70.0],
	"Iron Nodule+Meteor Battery": ["Repair Drone", 1, 120.0],
	"Iron Nodule+Sticks": ["Hoe", 1, 20.0],
	"Meteor Battery+Scrap Metal": ["Surge Arrestor", 1, 100.0],
	"Perchlorate Salt+Scrap Metal": ["Oxy Candle", 2, 40.0],
	"Brine+Brine": ["Water Flask", 1, 20.0],
	"Brine+Regolith": ["Drip Line", 1, 50.0],
	"Ice Shard+Scrap Metal": ["Crop Cover", 1, 40.0],
}
## What the lab takes besides pods and brews: [extra strength, extra duration, what it does].
const BREW_ADD := {"Water Flask": [0.0, 0.5, "lasts longer"], "Ice Shard": [0.0, 0.5, "lasts longer"],
	"Brine": [0.0, 0.5, "lasts longer"], "Perchlorate Salt": [0.0, 1.0, "lasts twice as long"],
	"Meteor Shard": [0.75, 0.0, "stronger"], "Sulfur Crust": [1.0, 0.0, "much stronger"],
	"Glow Lichen": [0.5, 0.0, "stronger, and it heals"]}
const SOURCES := {
	"Scrap Metal": "Salvage after dust storms, quakes and dust devils.", "Ice Shard": "Left behind by frost fronts, sometimes storms.",
	"Meteor Shard": "Glowing rocks left in meteor craters.", "Regolith": "Rattled loose by dust storms and quakes.",
	"Patch Kit": "Workbench: Scrap + Scrap. Sometimes on the rover.", "Water Flask": "Workbench: Ice + Ice. On the rover.",
	"Meteor Battery": "Workbench: Meteor Shard + Scrap.", "Rich Compost": "Workbench: Fertilizer + Regolith.",
	"Signal Flare": "Workbench: Meteor Shard + Meteor Shard.", "Storm Shroud": "Workbench: Regolith + Scrap.",
	"Fertilizer": "Rover, or Workbench: Regolith + Regolith.", "Seed Pack": "Rover. Loose seeds also turn up in storm salvage.",
	"Heat Pack": "Rover, or an Ember Pepper brew.", "O2 Canister": "Rover, Water Flask, or a Puffleaf brew.",
	"Speed Potion": "Rover, or a Dashberry brew.", "Hazard Scanner": "Rover, or a Seer Bulb brew.",
	"Spare Parts": "Rover, or the better Patch Kit.", "Overclock Chip": "Rover. One chip + a Meteor Battery at the workshop makes two.",
	"Med Kit": "Rover, or a Balm Flower brew.",
	"Iron Nodule": "Rock outcrops out on the plain (hold E).", "Brine": "Puddles out on the plain.",
	"Sulfur Crust": "Steaming vents. Mind the fumes.", "Perchlorate Salt": "White salt flats.",
	"Glow Lichen": "Rare, glowing, only far from the base.", "Thermite Charge": "Workshop: Iron + Meteor Shard.",
	"Repair Drone": "Workshop: Iron + Meteor Battery.", "Reinforced Plate": "Rover, or Workshop: Iron + Scrap.",
	"Cable Clamps": "Rover, or Workshop: Iron + Iron.", "Surge Arrestor": "Rover, or Workshop: Meteor Battery + Scrap.",
	"Oxy Candle": "Rover, or Workshop: Perchlorate + Scrap.", "Crop Cover": "Rover, or Workshop: Ice + Scrap.",
	"Drip Line": "Rover, or Workshop: Brine + Regolith.", "Hoe": "Workshop: Sticks + Iron.", "Hammer": "Always on you.", "Chest": "Rover (from day 2).", "Sticks": "Rover (from day 2)."}

var _pop := 0.0
var _hud_a := 0.0
var _drop_armed := 0.0

func brew_genes(b: Dictionary) -> Array:
	var out: Array = []
	for g in b:
		if not str(g).begins_with("_"):
			out.append(g)
	out.sort_custom(func(a, c) -> bool: return float(b[a]) > float(b[c]))
	return out

## One stack, ready for a slot. `what` is an item id, a plant kind list (seeds / pods) or a brew.
func make_entry(kind: String, what: Variant, n := 1) -> Dictionary:
	if kind == "item":
		var it := ShopCatalog.by_id(str(what))
		return {"kind": "item", "id": str(what), "name": it.name if it != null else str(what), "count": n, "tag": it.category if it != null else "", "genes": []}
	var genes: Array = brew_genes(what) if what is Dictionary else what
	return {"kind": kind, "data": what, "genes": genes, "count": n, "tag": "",
		"name": plant_name(genes) + {"seeds": " Seed", "pods": "", "brews": " Brew"}[kind]}

## What is on the hotbar. Never more than KIT_SLOTS: whatever doesn't fit lives in the bag (spill()).
func entries() -> Array:
	return test_belt.duplicate() if TestMode.infinite_on() else _held()

func _held() -> Array:
	var out: Array = []
	for it in ShopCatalog.items():
		if it.effect_type == "carry" and int(GameManager.inventory.get(it.id, 0)) > 0:
			out.append(make_entry("item", it.id, int(GameManager.inventory[it.id])))
	for kind in ["seeds", "pods", "brews"]:
		var at := {}
		for x in store[kind]:
			var key := JSON.stringify(x)
			if at.has(key):
				at[key]["count"] += 1
			else:
				at[key] = make_entry(kind, x)
				out.append(at[key])
	return out

## Test runs: everything there is.
func all_entries() -> Array:
	var out: Array = []
	for it in ShopCatalog.items():
		if it.effect_type == "carry":
			out.append(make_entry("item", it.id, TestMode.PLENTY))
	for kind in ["seeds", "pods"]:
		for k in GOOD:
			out.append(make_entry(kind, [k], TestMode.PLENTY))
	for k in GOOD:
		out.append(make_entry("brews", {k: 2.0}, TestMode.PLENTY))
	for b in store["brews"]:
		var e := make_entry("brews", b, TestMode.PLENTY)
		if not out.any(func(o): return _same(o, e)):
			out.append(e)
	return out

## Hotbar and bag together: what the benches and the garden can use.
func bench_items() -> Array:
	if TestMode.infinite_on():
		return all_entries()
	var out := _held()
	for q in pack:
		var hit := out.filter(func(o): return _same(o, q))
		if not hit.is_empty():
			hit[0]["count"] += int(q["n"])
		else:
			out.append(make_entry(q["kind"], q["id"] if q["kind"] == "item" else q["data"], int(q["n"])))
	return out

## What's in the selected hotbar slot.
func holding(id: String) -> bool:
	var list := entries()
	return sel < list.size() and str(list[sel].get("id", "")) == id

## The hammer never leaves the hotbar.
func _pinned(e: Dictionary) -> bool:
	if str(e.get("id", "")) != "Hammer":
		return false
	_say("THE HAMMER STAYS WITH YOU", "", "warn")
	return true

func on_belt(e: Dictionary) -> bool:
	return entries().any(func(o): return _same(o, e))

func has_free_slot() -> bool:
	return entries().size() < KIT_SLOTS

## Anything past the sixth slot moves to the bag.
func spill() -> void:
	if TestMode.infinite_on():
		return
	var list := _held()
	while list.size() > KIT_SLOTS:
		_to_bag(list.pop_back())

func _to_bag(e: Dictionary) -> void:
	for i in int(e["count"]):
		_take(e)
	_pack_add(e, int(e["count"]))

## Test runs: put something on the hotbar. force = swap out the selected slot when it's full.
func pick(e: Dictionary, force := false) -> void:
	for i in test_belt.size():
		if _same(test_belt[i], e):
			_select(i)
			return
	if test_belt.size() < KIT_SLOTS:
		test_belt.append(e)
		_select(test_belt.size() - 1)
	elif force:
		test_belt[clampi(sel, 1, KIT_SLOTS - 1)] = e   # slot 1 is the hammer
	else:
		_say("HOTBAR FULL", "", "warn")

## Uses one up, from the hotbar first and then from the bag.
func _take(e: Dictionary) -> void:
	if TestMode.infinite_on():
		return
	if e["kind"] == "item" and int(GameManager.inventory.get(e["id"], 0)) > 0:
		_spend(e["id"])
	elif e["kind"] != "item" and store[e["kind"]].has(e["data"]):
		store[e["kind"]].erase(e["data"])
	else:
		for q in pack:
			if _same(q, e):
				q["n"] = int(q["n"]) - 1
				if int(q["n"]) <= 0:
					pack.erase(q)
				return

func _put(e: Dictionary) -> void:
	if e["kind"] == "item":
		GameManager.add_to_inventory(e["id"])
		GameManager.equipped_loadout[e["id"]] = int(GameManager.equipped_loadout.get(e["id"], 0)) + 1
	else:
		store[e["kind"]].append(e["data"])

## Rover cargo: hotbar while there is room, the bag after that. Never refused.
func receive(id: String, n: int) -> void:
	var it := ShopCatalog.by_id(id)
	var e := {"kind": "item", "id": id}
	if n > 0 and it != null and it.effect_type == "carry" and int(GameManager.inventory.get(id, 0)) <= 0 and _held().size() >= KIT_SLOTS:
		_pack_add(e, n)
	else:
		GameManager.inventory[id] = int(GameManager.inventory.get(id, 0)) + n

## Takes some things and gives others. If the new things fit nowhere, nothing changes at all.
func _commit(takes: Array, adds: Array) -> bool:
	if TestMode.infinite_on():
		for e in adds:
			if e["kind"] == "brews" and not store["brews"].has(e["data"]):
				store["brews"].append(e["data"])
		return true
	var was := [GameManager.inventory.duplicate(), GameManager.equipped_loadout.duplicate(), store.duplicate(true), pack.duplicate(true)]
	for e in takes:
		_take(e)
	for e in adds:
		if on_belt(e) or has_free_slot():
			_put(e)
		elif pack.size() < PACK_SLOTS or pack.any(func(q): return _same(q, e)):
			_pack_add(e, 1)
		else:
			GameManager.inventory = was[0]
			GameManager.equipped_loadout = was[1]
			store = was[2]
			pack = was[3]
			_say("NO ROOM LEFT", "The hotbar and the bag are both full.", "warn")
			return false
	SaveManager.request_checkpoint("kit")
	return true

func _item(id: String, n := 1) -> Array:
	var out: Array = []
	for i in n:
		out.append({"kind": "item", "id": id})
	return out

func _player() -> Node2D:
	return get_tree().get_first_node_in_group("player") as Node2D

## Clicking the INV tab beside the hotbar.
func _input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) or _hud_a < 0.9 or get_tree().paused:
		return
	var p := _player()
	if inv_rect.has_point(event.position) and p != null and not ("input_locked" in p and p.input_locked):
		open_inventory()
		get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	var ph := GameManager.current_phase
	if ph != GameManager.Phase.SURVIVE and ph != GameManager.Phase.ROVER and not tutorial:
		return
	var p := _player()
	if p == null or ("input_locked" in p and p.input_locked) or get_tree().paused:
		return
	var list := entries()
	if event is InputEventKey and event.pressed and not event.echo and (event.physical_keycode == KEY_I or event.physical_keycode == KEY_TAB) and not p.get("is_build_mode"):
		open_inventory()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode >= KEY_1 and event.physical_keycode <= KEY_6:
		_select(int(event.physical_keycode - KEY_1))
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.pressed and not ("is_build_mode" in p and p.is_build_mode):   # with the hoe out, scrolling switches slot and puts it away
		if event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			var dir := 1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1
			_select(posmod(sel + dir, KIT_SLOTS))
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("field_next") and not event.is_echo():
		_select(posmod(sel + 1, KIT_SLOTS))
	elif event.is_action_pressed("field_use") and not event.is_echo():
		if sel < list.size():
			_use(list[sel], p)
	elif event.is_action_pressed("field_brew") and not event.is_echo():
		_say("NOTHING TO USE HERE", "", "info")
	elif event.is_action_pressed("field_drop") and not event.is_echo():
		if sel < list.size() and not _pinned(list[sel]):
			if _drop_armed > 0.0:
				_drop_armed = 0.0
				if TestMode.infinite_on():
					test_belt.remove_at(sel)
				else:
					_take(list[sel])
				GameAudio.sfx("drop", -5.0, 0.08)
				_say("DROPPED " + str(list[sel]["name"]).to_upper(), "Gone. Mars keeps it.", "info")
			else:
				_drop_armed = 1.2
				_say("DROP " + str(list[sel]["name"]).to_upper() + "?", "Press %s again to throw one away." % InputSupport.label("field_drop"), "warn")
	else:
		return
	get_viewport().set_input_as_handled()

## E with nothing else in reach: use the selected belt slot.
func use_selected(p: Node2D) -> void:
	var list := entries()
	if sel < list.size():
		_use(list[sel], p)

func _select(i: int) -> void:
	sel = i
	_pop = 1.0
	GameAudio.sfx("ui_move", -12.0, 0.05, 0.1)

func _spend(id: String) -> void:
	GameManager.remove_from_inventory(id)
	if int(GameManager.equipped_loadout.get(id, 0)) > GameManager.get_item_count(id):
		GameManager.equipped_loadout[id] = GameManager.get_item_count(id)
	SaveManager.request_checkpoint("field")

var _said := {}
## Only ONE world prompt ("E READ JOURNAL", "E PLANT"...) at a time: the closest thing wins.
var _cl_frame := -1
var _cl_best: Object = null
var _cl_d := INF
var _cl_owner: Object = null

func claim(n: Object, d: float) -> bool:
	var who := _player()
	if who != null and who.get("hoe_mode") == true:
		return false   # E is digging
	var f := Engine.get_process_frames()
	if f != _cl_frame:
		_cl_owner = _cl_best
		_cl_best = null
		_cl_d = INF
		_cl_frame = f
	if n == _cl_owner:
		d -= 10.0   # sticky, so two things at the same distance don't flicker
	if d < _cl_d:
		_cl_d = d
		_cl_best = n
	return _cl_owner == n

## True while something in the world would answer E (so E won't use the hotbar item).
func claimed() -> bool:
	return _cl_best != null and Engine.get_process_frames() - _cl_frame <= 1

var last_msg := ""   ## last thing said (the bench menu shows it inline)

func _say(t: String, b: String, kind := "info") -> void:
	last_msg = t if b == "" else "%s - %s" % [t, b]
	if is_instance_valid(_menu):
		return   # the bench menu shows it itself: no popup spam
	if kind == "info" or kind == "good":
		return   # confirmations are obvious from the belt/world; only problems get a popup
	var now := Time.get_ticks_msec()
	if now - int(_said.get(t, -100000)) < 8000:
		return
	_said[t] = now
	Notify.push(t, b, kind)

func _use(e: Dictionary, p: Node2D) -> void:
	var surviving := GameManager.current_phase == GameManager.Phase.SURVIVE or tutorial
	match e["kind"]:
		"seeds":
			var i := nearest_plot(p, true)
			if i < 0:
				_say("NO EMPTY PLOT NEARBY", "Plant seeds in the soil plots outside the airlock.", "warn")
				return
			plant(i, e)
		"pods":
			if not surviving:
				return
			_take(e)
			consume({e["genes"][0]: 1.0})
			GameAudio.sfx("eat", -4.0, 0.08)
			_say("ATE A " + str(e["name"]).to_upper(), "", "good")
		"brews":
			if not surviving:
				return
			_take(e)
			consume(e["data"])
			GameAudio.sfx("drink", -5.0, 0.06)
			_say("DRANK " + str(e["name"]).to_upper(), "", "good")
		"item":
			if surviving or e["id"] == "Seed Pack":
				_use_item(e["id"], p)

## What each item sounds like when it's used up. Anything not listed gets the plain "use_item".
const USE_SFX := {"Med Kit": "heal", "Speed Potion": "drink", "Water Flask": "drink", "Ice Shard": "eat", "Stim Gum": "eat", "Ration Pack": "eat",
	"O2 Canister": "use_air", "Filter Mask": "use_air", "Oxy Candle": "use_air", "Adrenaline Shot": "use_inject", "Heat Pack": "use_wrap",
	"Thermal Blanket": "use_wrap", "Storm Shroud": "use_wrap", "Hazard Scanner": "use_scan", "Repair Drone": "use_scan", "Fertilizer": "use_soil",
	"Rich Compost": "use_soil", "Regolith": "use_soil", "Drip Line": "use_fit", "Crop Cover": "use_fit", "Spare Parts": "use_fit", "Patch Kit": "use_fit",
	"Magnetic Cables": "use_fit", "Cable Clamps": "use_fit", "Reinforced Plate": "use_fit", "Surge Arrestor": "use_fit", "Grapple Line": "use_fit",
	"Thermite Charge": "burn", "Overclock Chip": "power_on", "Signal Flare": "use_flare", "Seed Pack": "use_soil"}

func _use_item(id: String, p: Node2D) -> void:
	match id:
		"Hammer":
			p.use_hammer()
			return
		"Med Kit":
			if BaseManager.health >= 99.0:
				p._flash_hint("You're not hurt", Color(1.0, 0.85, 0.3))
				return
			var heal := ShopCatalog.by_id(id).effect_value + (15.0 if Journal.lesson("medic") else 0.0)
			BaseManager.health = minf(100.0, BaseManager.health + heal)
			p._flash_hint("+%d HEALTH" % int(heal), Color(1.0, 0.5, 0.55))
		"Speed Potion":
			if effects.has("SWIFT"):
				_crash_pending = true
				apply("SWIFT", 2.0)
				effects["SWIFT"]["t"] = 3.0
				_say("DOUBLE DOSE", "+40% speed... and a crash coming.", "warn")
			else:
				apply("SWIFT", 1.0)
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
			_say("OVERCLOCKED", "+50% reactor output for 30s, then something breaks.", "warn")
		"Seed Pack":
			if not _commit(_item("Seed Pack"), [{"kind": "seeds", "data": _rand_seed()}, {"kind": "seeds", "data": _rand_seed()}]):
				return
			GameAudio.sfx(USE_SFX[id], -5.0, 0.06)
			_say("SEED PACK", "Two seeds.", "good")
			return
		"Fertilizer", "Rich Compost", "Regolith":
			var i := nearest_plot(p, false)
			if i < 0:
				_say("NO CROP NEARBY", "Use it next to a planted plot outside." if id != "Regolith" else "Regolith feeds crops a little, or take it to the workbench.", "warn")
				return
			var pl: Dictionary = plots[i]
			if id == "Regolith":
				pl["grow"] = float(pl["grow"]) + _need(pl) * 0.5
				_say("MULCHED", "Half a stage of growth.", "good")
			elif id == "Rich Compost":
				pl["stage"] = 3
				_say("RICH COMPOST", plant_name(pl["genes"]) + " shot up to ripe.", "good")
			elif int(pl["stage"]) < 3:
				pl["stage"] = int(pl["stage"]) + 1
				_say("FERTILIZED", plant_name(pl["genes"]) + " grew a stage.", "good")
			else:
				_say("ALREADY RIPE", "Pick it first.", "warn")
				return
		"Spare Parts", "Patch Kit":
			var m := _nearest_module(p, func(x: BaseModule) -> bool: return x.is_broken and not x.requires_external_reset())
			if m == null:
				_say("NOTHING BROKEN NEARBY", "Stand next to a broken machine.", "warn")
				return
			m.repair_module()
			if id == "Spare Parts":
				m.set_meta("fragile", true)
				_say("PATCHED " + m.module_name.to_upper(), "Fixed, but fragile: it fails twice as easily now.", "warn")
			else:
				_say("REPAIRED " + m.module_name.to_upper(), "A proper patch. Good as new.", "good")
		"Magnetic Cables":
			var m := _nearest_module(p, func(x: BaseModule) -> bool:
				return x.can_accept_wires and not x.is_constructing and x.module_name != "Reactor" and x.module_name != "Solar Splitter")
			if m == null:
				_say("NO MACHINE NEARBY", "Stand next to the machine you want to lock.", "warn")
				return
			_magnetize(m)
			magnet_id = m.get_save_id(get_tree().current_scene)
			_say("MAGNETIC LOCK: " + m.module_name.to_upper(), "Its cables survive every hazard. It draws 1.5x power.", "good")
		"Water Flask":
			apply("BREATH", 2.0, 1.5)
			effects.erase("CHILL")
			_say("WATER FLASK", "Split for oxygen. Warms the chill away.", "good")
		"Ice Shard":
			BaseManager.oxygen_level = minf(100.0, BaseManager.oxygen_level + 10.0)
			apply("CHILL", 0.6)
			_say("CRUNCHED ICE", "+10 oxygen. Brr.", "info")
		"Storm Shroud":
			apply("STEADY", 2.0, 4.0)
			_say("STORM SHROUD", "Hazard damage cut hard for two minutes.", "good")
		"Signal Flare":
			if not ("is_outside" in p and p.is_outside):
				_say("FIRE IT OUTSIDE", "The rover crew can't see it through the roof.", "warn")
				return
			if flare_lit:
				_say("ALREADY SIGNALLED", "One flare a day is all they'll answer.", "warn")
				return
			flare_lit = true
			owed -= 400.0
			_say("FLARE SPOTTED", "Tomorrow's rover carries +400 KG.", "good")
		"Crop Cover":
			var i := nearest_plot(p, false)
			if i < 0:
				_say("NO CROP NEARBY", "Stand next to a planted plot outside.", "warn")
				return
			if int(plots[i].get("cover", 0)) > 0:
				_say("ALREADY COVERED", "That one is safe already.", "warn")
				return
			plots[i]["cover"] = 2
			_say("COVERED " + plant_name(plots[i]["genes"]).to_upper(), "The cloche takes the next 2 hits for it.", "good")
		"Drip Line":
			if drip_today:
				_say("ALREADY DRIPPING", "The garden is on the line for today.", "warn")
				return
			drip_today = true
			_say("DRIP LINE LAID", "Everything grows twice as fast today.", "good")
		"Hoe":
			p.use_hoe()
			return
		"Sticks":
			_say("MATERIAL", "Sticks + Iron at the workshop = a Hoe.", "info")
			return
		"Grapple Line":
			apply("ANCHOR", 1.0)
			_say("GRAPPLE LINE", "Anchored for 60s. The devil can't drag me or rob me.", "good")
		"Filter Mask":
			apply("FILTER", 1.0)
			_say("FILTER MASK", "90s of clean air. Haze and fumes can't touch my oxygen.", "good")
		"Cable Clamps", "Reinforced Plate":
			var m := _nearest_module(p, func(x: BaseModule) -> bool:
				return not x.is_constructing and x.module_name != "Solar Panel" and not x.has_meta("clamped" if id == "Cable Clamps" else "shielded"))
			if m == null:
				_say("NO MACHINE NEARBY", "Stand next to the machine you want to protect.", "warn")
				return
			if id == "Cable Clamps":
				m.set_meta("clamped", true)
				_say("CLAMPED " + m.module_name.to_upper(), "Its cables stay put through quakes, static and storms today.", "good")
			else:
				m.set_meta("shielded", true)
				m.power_draw *= 1.25
				BaseManager.calculate_power()
				_say("PLATED " + m.module_name.to_upper(), "Surges and quakes can't break it today. It draws 25% more.", "good")
		"Surge Arrestor":
			if not BaseManager.has_module("Reactor"):
				_say("NO REACTOR", "Nothing to protect yet.", "warn")
				return
			arrestor_charges += 1
			_say("SURGE ARRESTOR", "The next power surge goes into the ground.", "good")
		"Adrenaline Shot":
			apply("SWIFT", 1.5)
			effects["SWIFT"]["t"] = 8.0
			apply("MEND", 2.0, 8.0 / DUR["MEND"])
			_say("ADRENALINE", "Heart's pounding. 8 seconds, then the crash.", "warn")
			get_tree().create_timer(8.0, false).timeout.connect(func() -> void:
				if GameManager.current_phase == GameManager.Phase.SURVIVE:
					apply("DROWSY", 1.0, 0.8)
					apply("AIRBURN", 1.5, 0.5)
					Notify.push("ADRENALINE CRASH", "Legs like lead, lungs on fire.", "warn"))
		"Thermal Blanket":
			apply("WARM", 1.0, 3.0)
			apply("SLOW", 1.0)
			_say("THERMAL BLANKET", "Toasty for a minute. Hard to hurry in it.", "good")
		"Oxy Candle":
			BaseManager.oxygen_level = minf(100.0, BaseManager.oxygen_level + 50.0)
			Hazards._hurt(5.0, "SCALDED BY AN OXY CANDLE", true)
			_say("OXY CANDLE", "+50 oxygen. Hot hands.", "good")
		"Stim Gum":
			apply("SWIFT", 0.5, 20.0 / DUR["SWIFT"])
			BaseManager.oxygen_level = maxf(0.0, BaseManager.oxygen_level - 4.0)
			_say("STIM GUM", "A little faster for 20s. Breathing harder.", "good")
		"Ration Pack":
			apply("MEND", 0.8, 20.0 / DUR["MEND"])
			apply("WARM", 0.4)
			_say("RATION PACK", "Real food. That's better.", "good")
		"Thermite Charge":
			var m := _nearest_module(p, func(x: BaseModule) -> bool: return x.is_broken and not x.requires_external_reset())
			if m == null:
				_say("NOTHING BROKEN NEARBY", "Stand next to a broken machine.", "warn")
				return
			m.repair_module()
			if not m.has_meta("shielded"):
				m.set_meta("shielded", true)
			Hazards.ignite("A THERMITE CHARGE")
			_say("THERMITE WELD: " + m.module_name.to_upper(), "Fixed and fused solid for today. Ow. Ow. Fire.", "warn")
		"Repair Drone":
			var fixed := 0
			for m in BaseManager.active_modules:
				if is_instance_valid(m) and m.is_broken and not m.requires_external_reset() and m.get_center().distance_to(p.global_position) < 420.0:
					m.repair_module()
					fixed += 1
			if fixed == 0:
				_say("NOTHING FOR IT TO FIX", "The drone needs broken machines nearby.", "warn")
				return
			_say("REPAIR DRONE", "Fixed %d machine(s)." % fixed, "good")
		"Scrap Metal", "Meteor Shard", "Iron Nodule", "Sulfur Crust", "Perchlorate Salt", "Glow Lichen", "Brine", "Meteor Battery":
			_say("MATERIAL", "Use it at the workshop or the chemistry lab at the back of the base.", "info")
			return
		_:
			return
	GameAudio.sfx(USE_SFX.get(id, "use_item"), -4.0, 0.05)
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

# ================================================================ stations (back wall of the base)
func _same(a: Dictionary, b: Dictionary) -> bool:
	return a["kind"] == b["kind"] and str(a.get("id", "")) == str(b.get("id", "")) and JSON.stringify(a.get("data")) == JSON.stringify(b.get("data"))

func bench_takes(kind: String, e: Dictionary) -> bool:
	if kind == "workshop":
		return e["kind"] == "item" or e["kind"] == "pods"
	return e["kind"] == "pods" or e["kind"] == "brews" or (e["kind"] == "item" and BREW_ADD.has(e["id"]))

## Put one of something on a bench (StationMenu).
func station_put(st, e: Dictionary) -> void:
	if st.slots.size() >= st.cap():
		_say("THE TABLE IS FULL", "", "warn")
	elif not bench_takes(st.kind, e):
		_say("THAT DOESN'T GO IN HERE", "", "warn")
	elif st.slots.filter(func(s): return _same(s, e)).size() >= int(e["count"]):
		_say("NONE LEFT", "", "warn")
	else:
		st.slots.append(e.duplicate(true))
		st.bump = 1.0
		GameAudio.sfx("table_put", -4.0, 0.08)

## Every recipe of a bench, for the picture list: [ingredients, result, how many, short note].
func bench_recipes(kind: String) -> Array:
	var out: Array = []
	if kind == "workshop":
		for k in RECIPES:
			var ids: PackedStringArray = k.split("+")
			out.append([[make_entry("item", ids[0]), make_entry("item", ids[1])], make_entry("item", RECIPES[k][0]), int(RECIPES[k][1]), ""])
		for k in GOOD:
			out.append([[make_entry("pods", [k]), make_entry("item", "Regolith")], make_entry("seeds", [k]), 1, ""])
		return out
	var base: Array = []
	for k in GOOD:
		var p := make_entry("pods", [k])
		base.append(p)
		out.append([[p, p], make_entry("brews", brew_mix([p, p])), 1, DOES[k]])
	var show: Dictionary = base[3]
	for e in bench_items():   # the extras are shown with a plant you actually have
		if e["kind"] == "pods":
			show = e
			break
	for id in BREW_ADD:
		var parts := [show, make_entry("item", id)]
		out.append([parts, make_entry("brews", brew_mix(parts)), 1, BREW_ADD[id][2]])
	return out

## What the table would make right now: {entry, n, label, sub, cost}, or {} for nothing.
func bench_preview(st) -> Dictionary:
	if st.slots.size() < 2:
		return {}
	if st.kind == "lab":
		var mix := brew_mix(st.slots)
		if mix.is_empty():
			return {}
		var e := make_entry("brews", mix)
		return {"entry": e, "n": 1, "label": e["name"], "cost": 0.0, "sub": ". ".join(e["genes"].map(func(g): return DOES[g])) + "."}
	var a: Dictionary = st.slots[0]
	var b: Dictionary = st.slots[1]
	if a["kind"] == "item" and b["kind"] == "item":
		var ids := [str(a["id"]), str(b["id"])]
		ids.sort()
		if not RECIPES.has("+".join(ids)):
			return {}
		var rc: Array = RECIPES["+".join(ids)]
		var e := make_entry("item", rc[0])
		return {"entry": e, "n": int(rc[1]), "label": e["name"], "cost": float(rc[2]), "sub": "Tomorrow's rover carries %d kg less." % int(rc[2])}
	for pair in [[a, b], [b, a]]:
		if pair[0]["kind"] == "pods" and pair[1].get("id", "") == "Regolith":
			var e := make_entry("seeds", pair[0]["data"])
			return {"entry": e, "n": 1, "label": e["name"], "cost": 20.0, "sub": "Tomorrow's rover carries 20 kg less."}
	return {}

func station_work(st) -> void:
	var pv := bench_preview(st)
	if pv.is_empty():
		_say("NOTHING TO MAKE", "", "warn")
		return
	var have := bench_items()
	for s in st.slots:
		var need: int = st.slots.filter(func(o): return _same(o, s)).size()
		if not have.any(func(o): return _same(o, s) and int(o["count"]) >= need):
			st.slots.clear()
			_say("SOMETHING'S MISSING", "", "warn")
			return
	var adds: Array = []
	for i in int(pv["n"]):
		adds.append(pv["entry"])
	if not _commit(st.slots, adds):
		return
	if not TestMode.infinite_on():
		owed += float(pv["cost"])
	GameAudio.sfx("brew" if st.kind == "lab" else "craft", -3.0, 0.03)
	st.slots.clear()
	st.bump = 1.0
	_say("MADE %s" % str(pv["label"]).to_upper(), "", "good")

## Same plant twice is stronger, three times stronger still. Additives make it last longer or hit harder.
func brew_mix(parts: Array) -> Dictionary:
	var count := {}
	var dur := 1.0
	var amp := 0.0
	for e in parts:
		if e["kind"] == "pods":
			count[e["data"][0]] = int(count.get(e["data"][0], 0)) + 1
		elif e["kind"] == "brews":
			for g in brew_genes(e["data"]):
				count[g] = int(count.get(g, 0)) + (2 if float(e["data"][g]) >= 2.0 else 1)
			dur = maxf(dur, float(e["data"].get("_d", 1.0)))
	if count.is_empty():
		return {}
	for e in parts:
		if e["kind"] == "item":
			amp += float(BREW_ADD[e["id"]][0])
			dur = minf(4.0, dur + float(BREW_ADD[e["id"]][1]))
			if e["id"] == "Glow Lichen":
				count["MEND"] = int(count.get("MEND", 0)) + 1
	var out := {}
	for g in count:
		out[g] = float([0.0, 1.5, 2.25, 3.0, 4.0][mini(int(count[g]), 4)]) + amp
	if dur > 1.0:
		out["_d"] = dur
	return out

# ================================================================ codex (persists across runs)
const CODEX := "user://codex.cfg"
var _codex := {}

func learn(kind: String, what: String) -> void:
	if _codex.is_empty():
		_load_codex()
	var arr: Array = _codex.get(kind, [])
	if arr.has(what):
		return
	arr.append(what)
	_codex[kind] = arr
	if TestMode.active:
		return
	var cf := ConfigFile.new()
	for k in _codex:
		cf.set_value("codex", k, _codex[k])
	cf.save(CODEX)

func known(kind: String) -> Array:
	if _codex.is_empty():
		_load_codex()
	if TestMode.active and kind == "recipe":
		return RECIPES.keys()
	return _codex.get(kind, [])

func forget_codex() -> void:
	_codex = {}

func _load_codex() -> void:
	_codex = {"_": []}
	var cf := ConfigFile.new()
	if cf.load(CODEX) == OK:
		for k in cf.get_section_keys("codex"):
			_codex[k] = cf.get_value("codex", k, [])

# ================================================================ garden
func _plot_nodes() -> Array:
	return get_tree().get_nodes_in_group("garden_plot").filter(func(n): return n.index < plots.size() and not n.is_queued_for_deletion())

func nearest_plot(p: Node2D, want_empty: bool) -> int:
	if p == null or not ("is_outside" in p and p.is_outside):
		return -1
	for g in _plot_nodes():
		if g.center().distance_to(p.global_position) <= REACH and plots[g.index]["genes"].is_empty() == want_empty:
			return g.index
	return -1

func plant(i: int, seed_e: Dictionary) -> void:
	_take(seed_e)
	var keep: Dictionary = plots[i]
	plots[i] = {"genes": seed_e["data"].duplicate(), "stage": 0, "grow": 0.0, "soil": 1, "cover": int(keep.get("cover", 0)), "pos": keep.get("pos")}
	GameAudio.sfx("plant", -4.0, 0.08)
	SaveManager.request_checkpoint("plant")

## The seed you're holding, or the first one you own.
func seed_to_plant() -> Dictionary:
	var list := entries()
	if sel < list.size() and list[sel]["kind"] == "seeds":
		return list[sel]
	for e in (list if TestMode.infinite_on() else bench_items()):
		if e["kind"] == "seeds":
			return e
	return {}

## Two of the plant and its seed back.
func harvest(i: int) -> void:
	var pl: Dictionary = plots[i]
	var genes: Array = pl["genes"]
	if not _commit([], [{"kind": "pods", "data": genes.duplicate()}, {"kind": "pods", "data": genes.duplicate()}, {"kind": "seeds", "data": genes.duplicate()}]):
		return
	learn("strain", plant_name(genes))
	plots[i] = {"genes": [], "stage": 0, "grow": 0.0, "soil": 1, "cover": int(pl.get("cover", 0)), "pos": pl.get("pos")}
	GameAudio.sfx("harvest", -4.0, 0.06)
	SaveManager.request_checkpoint("harvest")

## Daylight seconds per growth stage. Normal crops ripen ~1 minute before sunset if planted at dawn.
func _need(_pl: Dictionary) -> float:
	var day := maxf(GameManager.day_length, 90.0)
	return (day - 60.0) / 3.0

func can_till() -> bool:
	return GameManager.get_item_count("Hoe") > 0

func plot_interact(i: int) -> bool:
	if i >= plots.size():
		return false
	var pl: Dictionary = plots[i]
	if pl["genes"].is_empty():
		var s := seed_to_plant()
		if s.is_empty():
			return false
		plant(i, s)
		return true
	if int(pl["stage"]) >= 3:
		harvest(i)
		return true
	return false   # still growing: E falls through to whatever you're holding (Fertilizer, Crop Cover)

## Weather damage to one plot. Returns true if it actually got hurt (covers absorb hits).
func weather_hit(pl: Dictionary) -> bool:
	if int(pl.get("cover", 0)) > 0:
		pl["cover"] = int(pl["cover"]) - 1
		return false
	return true

func _on_hazard(hname: String) -> void:
	if hname == "Dust Storm" or hname == "Meteorites":
		loosen(120.0)
	if hname == "Dust Storm":
		var hit := 0
		for p in plots:
			if not p["genes"].is_empty() and not p["genes"].has("STEADY") and int(p["stage"]) > 0 and randf() < 0.5 and weather_hit(p):
				p["stage"] = int(p["stage"]) - 1
				hit += 1
		get_tree().create_timer(Hazards.STORM_SECONDS + 3.0, false).timeout.connect(func() -> void:
			if GameManager.current_phase == GameManager.Phase.SURVIVE:
				scatter(["Scrap Metal", "Regolith", "Regolith", "Scrap Metal", "Ice Shard"], randi_range(3, 5), 0.4))
		if hit > 0:
			_say("STORM DAMAGED THE GARDEN", "%d plant(s) got knocked back." % hit, "warn")

## A meteor landed: crops nearby get set back (unless under a Crop Cover), and the crater may leave a shard.
func on_meteor_impact(pos: Vector2) -> void:
	var p := _player()
	var outside: bool = p != null and "is_outside" in p and p.is_outside
	for g in _plot_nodes():
		if g.center().distance_to(pos) > 90.0:
			continue
		var pl: Dictionary = plots[g.index]
		if pl["genes"].is_empty():
			continue
		if int(pl.get("cover", 0)) > 0:
			pl["cover"] = int(pl["cover"]) - 1
			_say("THE COVER TOOK THE HIT", "%s is safe. The cover is dented." % plant_name(pl["genes"]), "info")
			continue
		pl["stage"] = maxi(0, int(pl["stage"]) - 1)
		pl["grow"] = 0.0
		_say("A METEOR HIT THE GARDEN", "%s got knocked back a stage." % plant_name(pl["genes"]), "warn")
	if outside and randf() < 0.45:
		var world := get_tree().current_scene
		if world != null:
			var pk := Pickup.new()
			pk.id = "Meteor Shard"
			world.add_child(pk)
			pk.global_position = pos + Vector2(randf_range(-24, 24), randf_range(-10, 10))

## The dust devil rips one random item off the belt. Returns its id ("" if there was nothing to take).
func steal() -> String:
	if TestMode.infinite_on():
		return ""
	var pool: Array = []
	for e in entries():
		if e["kind"] == "item" and e["id"] != "Hammer":
			pool.append(str(e["id"]))
	if pool.is_empty():
		return ""
	var id: String = pool.pick_random()
	_spend(id)
	return id

## Extra velocity from the dust devil while the player is outside.
func outside_pull(pos: Vector2) -> Vector2:
	if outside == null or not is_instance_valid(outside) or GameManager.current_phase != GameManager.Phase.SURVIVE:
		return Vector2.ZERO
	return outside.call("pull_at", pos)

func spawn_pickup(id: String, pos: Vector2, parent: Node = null) -> void:
	var world := parent if parent != null else get_tree().current_scene
	if world == null:
		return
	var pk := Pickup.new()
	pk.id = id
	world.add_child(pk)
	pk.global_position = pos

## Disasters churn up the ground: for a while plots can be tilled by hand.
func loosen(sec: float) -> void:
	var was := soil_loose > 0.0
	soil_loose = maxf(soil_loose, sec)
	if was:
		pass

var _garden_world: Node = null
var _garden_nodes: Array = []
var garden_origin := Vector2.ZERO

func spawn_garden(world: Node, origin: Vector2) -> void:
	_garden_world = world
	garden_origin = origin
	_garden_nodes.clear()
	_sync_garden()

func plot_pos(i: int) -> Vector2:
	var pos: Variant = plots[i].get("pos")
	if pos is Array and (pos as Array).size() >= 2:
		return Vector2(float(pos[0]), float(pos[1]))
	return garden_origin + Vector2(478.0 + (i % 3) * 124.0, -4.0 + (i / 3) * 108.0)   # old saves

## One GardenPlot node per dirt pile, created/removed to match `plots`.
func _sync_garden() -> void:
	if _garden_world == null or not is_instance_valid(_garden_world):
		return
	while _garden_nodes.size() > plots.size():
		var n: Variant = _garden_nodes.pop_back()
		if is_instance_valid(n):
			n.queue_free()
	for i in plots.size():
		if i >= _garden_nodes.size() or not is_instance_valid(_garden_nodes[i]):
			var g := GardenPlot.new()
			g.index = i
			_garden_world.add_child(g)
			if i >= _garden_nodes.size():
				_garden_nodes.append(g)
			else:
				_garden_nodes[i] = g
		(_garden_nodes[i] as Node2D).global_position = plot_pos(i) - GardenPlot.SIZE * 0.5

## Minecraft-style: the Hoe digs a dirt pile on the spot you're facing, anywhere outside.
## Everything the hoe asks before it digs. "" = fine, otherwise the short reason shown over the spot.
func till_block(at: Vector2, bed: int, p: Node2D) -> String:
	if bed >= 0:
		return "" if plots[bed]["genes"].is_empty() else "SOMETHING GROWS HERE"
	if plots.size() >= MAX_PLOTS:
		return "%d BEDS IS THE LIMIT" % MAX_PLOTS
	if at.distance_to(garden_origin) < 120.0:
		return "TOO CLOSE TO THE DOOR"
	for i in plots.size():
		var d := (plot_pos(i) - at).abs()
		if d.x < 148.0 and d.y < 96.0:
			return "TOO CLOSE TO THE OTHER BED"
	for h in get_tree().get_nodes_in_group("ground_hazard"):
		if h.global_position.distance_to(at) < 170.0:
			return "THE GROUND IS BAD HERE"
	var q := PhysicsShapeQueryParameters2D.new()
	var box := RectangleShape2D.new()
	box.size = Vector2(128, 64)
	q.shape = box
	q.transform = Transform2D(0.0, at + Vector2(0, 12))
	q.exclude = [p.get_rid()]
	if not p.get_world_2d().direct_space_state.intersect_shape(q, 1).is_empty():
		return "SOMETHING IS IN THE WAY"
	return ""

## The bed under this point, or -1.
func bed_at(at: Vector2) -> int:
	for i in plots.size():
		var d := (plot_pos(i) + Vector2(0, 12) - at).abs()
		if d.x < 68.0 and d.y < 40.0:
			return i
	return -1

func add_plot(at: Vector2) -> void:
	plots.append({"genes": [], "stage": 0, "grow": 0.0, "soil": 1, "cover": 0, "pos": [at.x, at.y]})
	_sync_garden()
	Journal.trigger("event:garden")
	SaveManager.request_checkpoint("till")

func remove_plot(i: int) -> void:
	for n in plots.size():   # old saves have beds without a position: pin them before the numbering shifts
		var at := plot_pos(n)
		plots[n]["pos"] = [at.x, at.y]
	plots.remove_at(i)
	_sync_garden()
	for g in _garden_nodes:
		if is_instance_valid(g):
			g.gone = 0
	SaveManager.request_checkpoint("till")

## A bed being filled in again: `n` of its nine pieces are gone.
func fill_step(i: int, n: int) -> void:
	for g in _garden_nodes:
		if is_instance_valid(g):
			g.gone = n if g.index == i else 0

# ================================================================ pixel icons (8x8, tools 12x12, shared by hotbar, pickups, books)
## Palette keys: o outline, w white, g grey, d dark, r red, y yellow, b blue, c cyan, n green, p pink, m mauve, k brown, s sand, a amber.
const PAL := {"o": Color(0.047, 0.055, 0.094), "w": Color(0.92, 0.94, 1.0), "g": Color(0.45, 0.48, 0.6), "d": Color(0.22, 0.23, 0.31),
	"r": Color(1.0, 0.35, 0.3), "y": Color(1.0, 0.86, 0.3), "b": Color(0.3, 0.5, 1.0), "c": Color(0.45, 0.9, 1.0), "n": Color(0.45, 1.0, 0.55),
	"p": Color(1.0, 0.5, 0.62), "m": Color(0.7, 0.5, 1.0), "k": Color(0.5, 0.3, 0.18), "s": Color(0.78, 0.45, 0.28), "a": Color(1.0, 0.6, 0.25), "l": Color(0.65, 0.69, 0.76)}
const ICONS := {
	"Hammer": ["....owo.....", "...owlgo....", "..owlggdo...", ".owlggdo....", "owlggdo.....", "wlggdso.....", "oggdokso....", ".odo.okso...", "..o...okso..", ".......okso.", "........okso", ".........oks"],
	"Hoe": ["....oooooo..", "...owwwllgo.", "....ooosggdo", "......oksogo", "......okoogo", ".....okso.do", "....okso..o.", "...okso.....", "..okso......", ".okso.......", "okso........", "ooo........."],
	"Med Kit": ["....oooo....", "...oo..oo...", ".oooooooooo.", "owwwwwwwwwwo", "owwwwrrwwwlo", "owwwwrrwwwlo", "owwrrrrrrwlo", "owwrrrrrrwlo", "owwwwrrwwwlo", "owwwwrrwwwlo", "oggggggggggo", ".oooooooooo."],
	"Speed Potion": ["...oo...", "...gg...", "..oddo..", ".occcco.", ".occwco.", ".occcco.", "..oooo..", "........"],
	"Heat Pack":    ["........", ".oooooo.", ".oaaaao.", ".oayyao.", ".oayyao.", ".oaaaao.", ".oooooo.", "........"],
	"O2 Canister":  ["...oo...", "..oggo..", ".obbbbo.", ".obwbbo.", ".obbbbo.", ".obbbbo.", ".oddddo.", "..oooo.."],
	"Hazard Scanner": [".oooooo.", "oddddddo", "odnnnndo", "odnwnndo", "odnnnndo", "oddddddo", ".oggggo.", "..oooo.."],
	"Overclock Chip": [".g.g.g..", "oooooooo", "odyyyydo", "odyrrydo", "odyrrydo", "odyyyydo", "oooooooo", ".g.g.g.."],
	"Spare Parts":  ["......oo", ".....ogo", "....ogo.", "...ogo..", "..ogo...", ".ogo....", "ogo.....", "oo......"],
	"Magnetic Cables": ["........", ".oo..oo.", ".or..ro.", ".or..ro.", ".orrrro.", "..orro..", "...oo...", "........"],
	"Seed Pack":    ["........", ".oooooo.", ".osssso.", ".osnnso.", ".osnkso.", ".osssso.", ".oooooo.", "........"],
	"Fertilizer":   ["..oooo..", ".okkkko.", ".onnnno.", ".okkkko.", ".okkkko.", ".okkkko.", ".oooooo.", "........"],
	"Scrap Metal":  ["........", "..ooo...", ".oggdo..", ".ogwgdoo", "..odggdo", "...oddo.", "....oo..", "........"],
	"Ice Shard":    ["...o....", "..owo...", "..oco...", ".occwo..", ".occco..", "..occo..", "...oo...", "........"],
	"Meteor Shard": ["........", "...oo...", "..oyao..", ".oyrrao.", ".oarrao.", "..oaao..", "...oo...", "........"],
	"Regolith":     ["........", "........", "...oo...", "..osso..", ".osskso.", "osskksso", "oooooooo", "........"],
	"Patch Kit":    ["...oo...", ".oooooo.", ".owwwwo.", ".owrrwo.", ".owrrwo.", ".owwwwo.", ".oooooo.", "........"],
	"Water Flask":  ["...oo...", "...gg...", "..obbo..", ".obccbo.", ".obcwbo.", ".obbbbo.", "..oooo..", "........"],
	"Meteor Battery": ["..oooo..", ".oggggo.", ".oyrryo.", ".oryyro.", ".oyrryo.", ".oryyro.", ".oggggo.", "..oooo.."],
	"Rich Compost": ["..oooo..", ".okkkko.", ".oknnko.", ".onyyno.", ".oknnko.", ".okkkko.", ".oooooo.", "........"],
	"Signal Flare": ["...rr...", "...yr...", "..oyyo..", "..orro..", "..orro..", "..orro..", "..oggo..", "...oo..."],
	"Storm Shroud": ["........", ".oooooo.", "osssssso", "osgsgsso", "osssssso", ".osssso.", "..osso..", "...oo..."],
	"Crop Cover":   ["...oo...", "..owwo..", ".owccwo.", ".oc..co.", ".oc.nco.", "oooooooo", "okkkkkko", "........"],
	"Drip Line":    ["oooooooo", "obbbbbbo", "oooooooo", ".b..b..b", "........", "..b..b..", ".nn.nn.n", "kkkkkkkk"],
	"Sticks":       ["......o.", ".....oko", "..o.oko.", ".okooko.", "..okoko.", "..okko..", ".okko...", ".oo....."],
	"Grapple Line": ["..oooo..", ".og..go.", ".og..go.", "..oggo..", "...oo...", "...ok...", "..okko..", "..kkkk.."],
	"Filter Mask":  ["........", ".oooooo.", "oggggggo", "ogcgcggo", "oggggggo", ".odddo..", "..odo...", "........"],
	"Cable Clamps": ["........", "oo....oo", "ogo..ogo", ".oggggo.", ".oyyyyo.", ".oggggo.", "ogo..ogo", "oo....oo"],
	"Reinforced Plate": ["oooooooo", "oggggggo", "ogwggwgo", "oggggggo", "oggggggo", "ogwggwgo", "oggggggo", "oooooooo"],
	"Surge Arrestor": ["...oo...", "..oyyo..", "..oyo...", ".oyyyo..", "...oyo..", "..oyo...", ".oggggo.", "oooooooo"],
	"Adrenaline Shot": ["......oo", ".....ogo", "....oro.", "...orro.", "..orro..", ".ogoo...", "og......", "o......."],
	"Thermal Blanket": ["oooooooo", "oaaraaro", "oraaraao", "oaaraaro", "oraaraao", "oaaraaro", "oooooooo", "........"],
	"Oxy Candle":   ["...a....", "..aya...", "...y....", "..oooo..", ".owwwwo.", ".owbbwo.", ".owwwwo.", ".oooooo."],
	"Stim Gum":     ["........", "........", ".oooooo.", "oppwpppo", "oppppppo", ".oooooo.", "........", "........"],
	"Ration Pack":  ["........", ".oooooo.", ".osssso.", ".oswwso.", ".osrrso.", ".osssso.", ".oooooo.", "........"],
	"Iron Nodule":  ["........", "..ooo...", ".odgdo..", "odgddgo.", "oddgddo.", ".oddgo..", "..ooo...", "........"],
	"Brine":        ["........", "........", "...oo...", "..obbo..", ".obcwbo.", "obbbbbbo", ".oooooo.", "........"],
	"Sulfur Crust": ["........", "...o....", "..oyo...", ".oyayo.o", "oyyayyoy", "oaayyaao", "oooooooo", "........"],
	"Perchlorate Salt": ["........", "....o...", "...owo..", "..owwgo.", ".owwwwgo", "owwgwwwo", "oooooooo", "........"],
	"Glow Lichen":  ["........", "..n..n..", ".nyn.ny.", "..n.nyn.", ".nyn.n..", "..n.nyn.", "kkkkkkkk", "........"],
	"Thermite Charge": ["...r....", "..oyo...", ".oooooo.", ".oaraao.", ".oarrao.", ".oaraao.", ".oooooo.", "........"],
	"Repair Drone": ["oo....oo", ".og..go.", "..oooo..", ".ogccgo.", ".ogwcgo.", "..oooo..", ".o....o.", "........"],
	"_seed":        ["........", "........", "...oo...", "..o11o..", "..o12o..", "...oo...", "........", "........"],
	"_pod":         ["...nn...", "..o11o..", ".o1111o.", ".o1w12o.", ".o1122o.", "..o22o..", "...oo...", "........"],
	"_brew":        ["...oo...", "...gg...", "..o11o..", ".o1111o.", ".o1w22o.", ".o2222o.", "..oooo..", "........"],
}

## Draws an icon into r. c1/c2 recolour the "1"/"2" pixels (gene colours for seeds/pods/brews).
static func draw_icon(ci: CanvasItem, key: String, r: Rect2, c1 := Color.WHITE, c2 := Color.WHITE, glow := 0.0, mono := Color(0, 0, 0, 0), alpha := 1.0) -> void:
	var rows: Array = ICONS.get(key, ICONS["Scrap Metal"])
	var n := rows.size()
	var px := maxf(1.0, floorf(minf(r.size.x, r.size.y) / n))
	var o := r.position + (r.size - Vector2(px, px) * n) * 0.5
	if glow > 0.0:
		var gc := c1 if c1 != Color.WHITE else Color(1.0, 0.86, 0.3)
		for i in 3:
			ci.draw_circle(o + Vector2(px, px) * n * 0.5, px * n * (0.375 + i * 0.2), Color(gc.r, gc.g, gc.b, 0.12 * glow / (i + 1)))
	for y in n:
		var row: String = rows[y]
		for x in n:
			var ch := row[x]
			if ch == ".":
				continue
			var col: Color = c1 if ch == "1" else (c2 if ch == "2" else PAL.get(ch, Color.MAGENTA))
			if mono.a > 0.0:   # paper/ink look: outline in ink, fills as a light wash
				col = mono if ch in ["o", "d", "k"] else (Color(mono, mono.a * 0.12) if ch == "w" else Color(mono, mono.a * 0.45))
			if glow > 0.0 and ch in ["1", "2", "w", "y", "c"]:
				col = Color(col.r * (1.0 + 0.6 * glow), col.g * (1.0 + 0.6 * glow), col.b * (1.0 + 0.6 * glow), col.a)
			col.a *= alpha
			ci.draw_rect(Rect2(o + Vector2(x, y) * px, Vector2(px, px)), col)

const CROPS := preload("res://sprites/garden/crops.png")
const MACHINE_ART := {"Solar Panel": "solar", "Life Support": "life", "Thermal Control": "thermal", "Comms": "comms",
	"Workshop": "workshop", "Lab": "lab", "Solar Splitter": "splitter", "Chest": "chest"}

static var _machine_tex := {}

## Icon for any entry: machines use their own sprite, plants their ripe sprite, the rest the 8x8 icons.
static func draw_entry(ci: CanvasItem, e: Dictionary, r: Rect2, alpha := 1.0) -> void:
	var id := str(e.get("id", ""))
	var tex: Texture2D = null
	var src := Rect2()
	if MACHINE_ART.has(id):
		if not _machine_tex.has(id):   # kept: a texture nobody holds is freed before it reaches the screen
			_machine_tex[id] = load("res://sprites/modules/pixel/%s.png" % MACHINE_ART[id])
		tex = _machine_tex[id]
		src = Rect2(0, 0, tex.get_width() / 8.0, tex.get_height())
	elif e.get("kind", "") == "pods":
		tex = CROPS
		src = Rect2(84, GOOD.find(e["data"][0]) * 36, 28, 36)
	if tex != null:
		var k := minf(r.size.x / src.size.x, r.size.y / src.size.y)
		if k >= 1.0:
			k = floorf(k * 2.0) * 0.5
		ci.draw_texture_rect_region(tex, Rect2((r.get_center() - src.size * k * 0.5).round(), src.size * k), src, Color(1, 1, 1, alpha))
		return
	var gs: Array = e.get("genes", [])
	var c1: Color = COL.get(gs[0], Color.WHITE) if gs.size() > 0 else Color.WHITE
	draw_icon(ci, icon_key(e), r, c1, COL.get(gs[1], c1) if gs.size() > 1 else c1, 0.0, Color(0, 0, 0, 0), alpha)

static func icon_key(e: Dictionary) -> String:
	match str(e.get("kind", "")):
		"seeds": return "_seed"
		"pods": return "_pod"
		"brews": return "_brew"
	return str(e.get("id", ""))

# ================================================================ HUD: 6-slot hotbar
func _draw_hud() -> void:
	var c := _hud
	var font := GameFont.get_font()
	var vs := c.size
	var list := entries()
	var slot := 52.0
	var gap := 6.0
	var w := KIT_SLOTS * slot + (KIT_SLOTS - 1) * gap
	var x0 := floorf(vs.x * 0.5 - w * 0.5)
	var y0 := floorf(vs.y - slot - 30.0)
	var out := Color(0.047, 0.055, 0.094)
	var bar: Variant = _player().get("build_bar") if _player() != null else null
	var up: float = bar.lift() if is_instance_valid(bar) else 0.0   # the build strip sits between the bar and these
	# effect chips above the bar
	var chips: Array = []
	for g in effects:
		chips.append([TAGS.get(g, g), ceili(float(effects[g]["t"]))])
	if overclock_left > 0.0:
		chips.append(["OVERCLOCK", ceili(overclock_left)])
	if effects.has("SIGHT") and Hazards._state == 0 and Hazards._next_at >= 0.0:
		chips.append(["NEXT HAZARD", maxi(0, ceili(Hazards._next_at - Hazards._timer))])
	var cx := vs.x * 0.5
	var widths: Array = []
	var tot := 0.0
	for ch in chips:
		var tw := font.get_string_size("%s %d" % ch, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 18.0
		widths.append(tw)
		tot += tw + 6.0
	cx -= tot * 0.5
	for i in chips.size():
		var col: Color = Color(1.0, 0.82, 0.35)
		var rr := Rect2(cx, y0 - 66.0 - up, widths[i], 20.0)
		c.draw_rect(rr.grow(2.0), out)
		c.draw_rect(rr, Color(0.106, 0.114, 0.169))
		c.draw_rect(Rect2(rr.position, Vector2(4, 20)), col)
		c.draw_string(font, rr.position + Vector2(9, 15), "%s %d" % chips[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)
		cx += widths[i] + 6.0
	c.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	c.draw_style_box(KitMenu.style("panel"), Rect2(x0 - 15, y0 - 15, w + 30, slot + 30))
	for i in KIT_SLOTS:
		var r := Rect2(x0 + i * (slot + gap), y0, slot, slot)
		var on := i == sel
		if on:
			r = r.grow(2.0 + _pop * 3.0)
		c.draw_style_box(KitMenu.style("slot_on" if on else "slot"), r)
		c.draw_string(font, r.position + Vector2(6, 15), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.65, 0.72, 0.82, 0.7))
		if i >= list.size():
			continue
		var e: Dictionary = list[i]
		draw_entry(c, e, r.grow(-8.0 if e["kind"] != "pods" else -6.0))
		if int(e["count"]) > 1 and not TestMode.infinite_on():
			var n := str(e["count"])
			var nw := font.get_string_size(n, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			c.draw_string(font, r.end - Vector2(nw + 6, 7) + Vector2(1, 1), n, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, out)
			c.draw_string(font, r.end - Vector2(nw + 6, 7), n, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.95, 0.84))
	# the INV tab
	var tab := Rect2(x0 + w + 22, y0 - 3, 74, slot + 6)
	inv_rect = Rect2(tab.position + c.position, tab.size)
	c.draw_style_box(KitMenu.style("tab"), tab)
	c.draw_string(font, tab.position + Vector2(0, 30), "INV", HORIZONTAL_ALIGNMENT_CENTER, tab.size.x, 18, Color(1.0, 0.95, 0.84))
	c.draw_string(font, tab.position + Vector2(0, 47), "[ TAB ]", HORIZONTAL_ALIGNMENT_CENTER, tab.size.x, 11, Color(0.75, 0.8, 0.9))
	# selected item label + keys
	if sel >= list.size() or up > 0.0:
		return
	var label := str(list[sel]["name"]).to_upper()
	if holding("Hammer") and _player() != null and not _player().is_outside and not claimed():
		label += "   %s  BUILD" % InputSupport.label("interact").to_upper()
	elif holding("Hoe") and _player() != null and _player().is_outside and not claimed():
		label += "   %s  TILL" % InputSupport.label("interact").to_upper()
	var lw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	c.draw_string(font, Vector2(vs.x * 0.5 - lw * 0.5 + 2, y0 - 22), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, out)
	c.draw_string(font, Vector2(vs.x * 0.5 - lw * 0.5, y0 - 24), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1.0, 0.95, 0.84))

# ================================================================ stations (back of the base)
## Workbench (craft 2 -> 1), Cauldron (brew 2-4), Bookshelf (Crafting Manual / Garden Log / Item Catalogue).
class Station extends Node2D:
	## workshop (woodworking, 2 slots), lab (chemistry, 4 slots), catalogue (lectern: item catalogue).
	var kind := "workshop"
	var slots: Array = []
	var bump := 0.0
	var _t := 0.0
	var _near := false
	var size := Vector2(192, 120)

	func cap() -> int:
		return 2 if kind == "workshop" else 4

	func _ready() -> void:
		add_to_group("field_station")
		z_index = 1
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		if kind == "catalogue":
			size = Vector2(48, 72)
		var body := StaticBody2D.new()
		var sh := CollisionShape2D.new()
		var rs := RectangleShape2D.new()
		rs.size = Vector2(size.x - 8, 40)
		sh.shape = rs
		sh.position = Vector2(size.x * 0.5, size.y - 40)
		body.add_child(sh)
		add_child(body)

	func _process(d: float) -> void:
		_t += d
		bump = move_toward(bump, 0.0, d * 4.0)
		var p := get_tree().get_first_node_in_group("player") as Node2D
		var foot := global_position + Vector2(size.x * 0.5, size.y + 24.0)
		var ok: bool = p != null and not p.is_outside and not p.is_build_mode and absf(p.global_position.x - foot.x) <= size.x * 0.5 + 20.0 and absf(p.global_position.y - foot.y) <= 60.0
		_near = ok and Field.claim(self, p.global_position.distance_to(foot))
		queue_redraw()

	func _unhandled_input(event: InputEvent) -> void:
		if not _near or not event.is_action_pressed("interact") or event.is_echo():
			return
		var p := get_tree().get_first_node_in_group("player") as Node2D
		if p == null or ("current_wire" in p and p.current_wire != null):
			return
		get_viewport().set_input_as_handled()
		if kind == "catalogue":
			Field.open_book(2)
		else:
			Field.open_menu(self)

	func _px(x: float, y: float, w: float, h: float, c: Color) -> void:
		draw_rect(Rect2(x * 4.0, y * 4.0, w * 4.0, h * 4.0), c)

	func _draw() -> void:
		var o := Color(0.047, 0.055, 0.094)
		var W := size.x / 4.0
		draw_rect(Rect2(Vector2(4, size.y - 6), Vector2(size.x, 8)), Color(0, 0, 0, 0.3))   # contact shadow
		var tex := PixelKit.tex(kind) if kind != "catalogue" else null
		if tex != null:   # legacy station (unused): benches are now Workshop/Lab modules drawn by ModuleArt
			draw_texture_rect(tex, Rect2(Vector2.ZERO, size), false)
		match kind:
			"catalogue":
				# lectern with an open catalogue
				_px(4, 6, 4, 12, o)
				_px(5, 6, 2, 12, Color(0.4, 0.24, 0.14))
				_px(1, 16, 10, 2, o)
				_px(0, 3, 12, 4, o)
				_px(1, 3, 10, 3, Color(0.55, 0.34, 0.2))
				var lift := -0.5 if _near else 0.0
				_px(1, 0 + lift, 10, 4, o)
				_px(1.5, 0.5 + lift, 4.25, 3, Color(0.95, 0.92, 0.82))
				_px(6.25, 0.5 + lift, 4.25, 3, Color(0.92, 0.88, 0.76))
				for j in 3:
					_px(2, 1 + j + lift, 3, 0.25, Color(0.4, 0.4, 0.5))
					_px(7, 1 + j + lift, 3, 0.25, Color(0.4, 0.4, 0.5))
		# items sitting on the table
		if kind != "catalogue":
			for i in slots.size():
				var e: Dictionary = slots[i]
				var gs: Array = e.get("genes", [])
				var c1: Color = Field.COL.get(gs[0], Color.WHITE) if gs.size() > 0 else Color.WHITE
				var c2: Color = Field.COL.get(gs[1], c1) if gs.size() > 1 else c1
				Field.draw_icon(self, Field.icon_key(e), Rect2(56.0 + i * 32.0, 26.0 - bump * 6.0, 28, 28), c1, c2, 0.6 if e["kind"] == "brews" else 0.0)
		if _near:
			var txt := ""
			match kind:
				"catalogue": txt = "%s READ ITEM CATALOGUE" % InputSupport.label("interact")
				"workshop": txt = "%s OPEN WORKSHOP" % InputSupport.label("interact")
				"lab": txt = "%s OPEN CHEMISTRY LAB" % InputSupport.label("interact")
			PixelKit.plate(self, Vector2(size.x * 0.5, -30.0), txt, Color(0.55, 1.0, 0.7), 12)

## The two big tables along the back wall of the base (the bookshelf is gone).
func spawn_stations(world: Node, at: Vector2) -> void:
	for s in [["workshop", 0.0], ["lab", 216.0]]:
		var st := Station.new()
		st.kind = s[0]
		world.add_child(st)
		st.global_position = at + Vector2(s[1], 0.0)

## The item catalogue lectern stands next to the journal bench.
func spawn_catalogue(world: Node, at: Vector2) -> void:
	var st := Station.new()
	st.kind = "catalogue"
	world.add_child(st)
	st.global_position = at

var _menu: Control = null

## Workshop / Lab are base machines now. Each built one gets a Bench (its table slots) for the day.
class Bench extends RefCounted:
	var kind := "workshop"
	var slots: Array = []
	var bump := 0.0
	func cap() -> int:
		return 2 if kind == "workshop" else 4

var _benches := {}

func open_bench(m: BaseModule) -> void:
	if m.is_constructing or m.is_broken:
		return
	var id := m.get_instance_id()
	if m.module_name == "Chest":
		open_chest()
		return
	if not _benches.has(id):
		var b := Bench.new()
		b.kind = "workshop" if m.module_name == "Workshop" else "lab"
		_benches[id] = b
	open_menu(_benches[id])

# ================================================================ backpack (kept overnight)
const PACK_SLOTS := 12
var pack: Array = []   ## [{kind, id, data, genes, name, n}]

func _pack_add(e: Dictionary, n: int) -> void:
	_stack_add(pack, e, n)

func _stack_add(list: Array, e: Dictionary, n: int) -> void:
	for q in list:
		if _same(q, e):
			q["n"] = int(q["n"]) + n
			return
	var data: Variant = e.get("data")
	var genes: Array = brew_genes(data) if data is Dictionary else (data if data is Array else [])
	list.append({"kind": e["kind"], "id": str(e.get("id", "")), "data": data, "genes": genes, "n": n,
		"name": make_entry(e["kind"], e["id"] if e["kind"] == "item" else data)["name"]})

# ---------------------------------------------------------------- storage chest
const CHEST_SLOTS := 24

## Moves a whole stack in. from_bag: take it out of the bag even if the hotbar holds some too.
func chest_put(e: Dictionary, from_bag: bool) -> void:
	if _pinned(e):
		return
	if chest.size() >= CHEST_SLOTS and not chest.any(func(q): return _same(q, e)):
		_say("THE CHEST IS FULL", "", "warn")
		return
	var n := int(e.get("n", e.get("count", 1)))
	_stack_add(chest, e, n)
	if from_bag:
		pack.erase(e)
	else:
		for i in (0 if TestMode.infinite_on() else n):
			_take(e)
	SaveManager.request_checkpoint("chest")

func chest_take(j: int) -> void:
	if j < 0 or j >= chest.size():
		return
	var q: Dictionary = chest[j]
	if TestMode.infinite_on():
		pick(make_entry(q["kind"], q["id"] if q["kind"] == "item" else q["data"], TestMode.PLENTY))
		return
	if on_belt(q) or has_free_slot():
		for k in int(q["n"]):
			_put(q)
	elif pack.size() < PACK_SLOTS or pack.any(func(o): return _same(o, q)):
		_pack_add(q, int(q["n"]))
	else:
		_say("NO ROOM LEFT", "", "warn")
		return
	chest.remove_at(j)
	SaveManager.request_checkpoint("chest")

func open_chest() -> void:
	_show_menu(ChestMenu.new())

## Hotbar slot -> bag. In a test run it just leaves the hotbar: the items are endless anyway.
func stow(i: int) -> void:
	var list := entries()
	if i < 0 or i >= list.size():
		return
	if _pinned(list[i]):
		return
	if TestMode.infinite_on():
		test_belt.remove_at(i)
		return
	if pack.size() >= PACK_SLOTS and not pack.any(func(q): return _same(q, list[i])):
		_say("THE BAG IS FULL", "", "warn")
		return
	_to_bag(list[i])
	SaveManager.request_checkpoint("kit")

func unstow(j: int) -> void:
	if j < 0 or j >= pack.size() or TestMode.infinite_on():
		return
	var q: Dictionary = pack[j]
	if not on_belt(q) and not has_free_slot():
		_say("HOTBAR FULL", "", "warn")
		return
	pack.remove_at(j)
	for k in int(q["n"]):
		_put(q)
	SaveManager.request_checkpoint("kit")

var _inv: Control = null

func open_inventory() -> void:
	_show_menu(InventoryMenu.new())

## Puts a full-screen kit menu up and pauses the base behind it.
func _show_menu(m: Control) -> void:
	if is_instance_valid(_inv) or is_instance_valid(_menu):
		m.free()
		return
	var layer := CanvasLayer.new()
	layer.layer = 150
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().current_scene.add_child(layer)
	layer.add_child(m)
	_inv = m
	get_tree().paused = true
	m.closed.connect(func() -> void:
		_inv = null
		if is_instance_valid(layer):
			layer.queue_free()
		if not PauseMenu.opened:
			get_tree().paused = false)

func open_menu(st) -> void:
	if is_instance_valid(_menu):
		return
	var layer := CanvasLayer.new()
	layer.layer = 150
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().current_scene.add_child(layer)
	Journal.trigger("event:lab" if st.kind == "lab" else "event:bench")
	var m := StationMenu.new()
	m.st = st
	layer.add_child(m)
	_menu = m
	get_tree().paused = true
	m.closed.connect(func() -> void:
		_menu = null
		if is_instance_valid(layer):
			layer.queue_free()
		if not PauseMenu.opened:
			get_tree().paused = false)

# ================================================================ books (reuse the journal's page-turning book)
func open_book(which: int, pause := true) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 155
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().current_scene.add_child(layer)
	var book := Encyclopedia.new()
	book.custom_title = {1: "GARDEN NOTES", 2: "ITEM LIST"}[which]
	book.custom_pages = book_pages(which)
	layer.add_child(book)
	GameAudio.sfx("ui_select", -10.0)
	get_tree().paused = true
	book.closed.connect(func() -> void:
		if is_instance_valid(layer):
			layer.queue_free()
		if not PauseMenu.opened and not is_instance_valid(_menu):
			get_tree().paused = false)

func _page(title: String, text: String, diagram: Array = []) -> Dictionary:
	return {"id": "book:" + title, "title": title, "text": text, "diagram": diagram, "sol": GameManager.current_sol,
		"fresh": false, "fresh_from": 0, "lesson": false}

func book_pages(which: int) -> Array:
	var out: Array = []
	match which:
		1:
			out.append(_page("Growing Things", "Use the HOE outside and it digs a patch of dirt in front of me. Stand by it and press {interact} to plant a seed. That is all it needs.\n\nIf I plant in the morning it's ready before dark. Picking it gives me two plants and the seed back."))
			var t := ""
			for k in GOOD:
				t += "%s\n%s.\n\n" % [NAMES[k], DOES[k]]
			out.append(_page("What They Do", t.strip_edges()))
		2:
			out.append(_page("The Kit", "Only %d slots on the belt. Items of the same kind stack. 1-6 or the scroll wheel picks a slot, {field_use} uses it, {field_drop} twice throws one away.\n\nAnything left in the kit at the end of the day stays with me tomorrow. Leftover rover cargo too." % KIT_SLOTS))
			for it in ShopCatalog.items():
				if it.effect_type != "carry":
					continue
				var src: String = SOURCES.get(it.id, "Rover.")
				out.append(_page(it.name, it.describe() + "\n\nWHERE TO GET IT\n" + src + ("" if it.in_shop else "\n(Never on the rover.)"), it.diagram))
			out.append(_page("Salvage", "After a dust storm, a marsquake or a dust devil, Mars coughs things up near the base: scrap, regolith, the odd seed. Frost fronts leave ice. Meteor craters leave glowing shards.\n\nSalvage blows away at dusk. It's worth the walk outside, but only if the machines can spare me."))
	return out

# ================================================================ salvage (gatherable pickups outside)
class Pickup extends Node2D:
	var id := "Scrap Metal"
	var genes: Array = []      ## non-empty = a loose seed
	var _t := 0.0
	var _near := false

	func _ready() -> void:
		add_to_group("salvage")
		z_index = 2
		_t = randf() * 5.0

	func _process(d: float) -> void:
		_t += d
		var p := get_tree().get_first_node_in_group("player") as Node2D
		var dd: float = p.global_position.distance_to(global_position) if p != null and p.is_outside else INF
		_near = dd <= 70.0 and Field.claim(self, dd)
		queue_redraw()

	func _unhandled_input(event: InputEvent) -> void:
		if not _near or not event.is_action_pressed("interact") or event.is_echo():
			return
		var p := get_tree().get_first_node_in_group("player") as Node2D
		if p == null or ("current_wire" in p and p.current_wire != null):
			return
		var e := {"kind": "seeds", "data": genes} if not genes.is_empty() else {"kind": "item", "id": id}
		if Field._commit([], [e]):
			GameAudio.sfx("pickup", -5.0, 0.06)
			Field._say("PICKED UP " + ((Field.plant_name(genes) + " SEED") if not genes.is_empty() else id).to_upper(), "", "good")
			get_viewport().set_input_as_handled()
			queue_free()

	func _draw() -> void:
		var bob := roundf(sin(_t * 2.5) * 2.0)
		draw_rect(Rect2(-14, 12, 28, 6), Color(0, 0, 0, 0.3))
		var glow := 0.9 if id in ["Meteor Shard", "Ice Shard"] or not genes.is_empty() else 0.35
		var c1: Color = Field.COL.get(genes[0], Color.WHITE) if not genes.is_empty() else Color.WHITE
		var c2: Color = Field.COL.get(genes[1], c1) if genes.size() > 1 else c1
		Field.draw_icon(self, "_seed" if not genes.is_empty() else id, Rect2(-16, -20 + bob, 32, 32), c1, c2, glow * (0.7 + 0.3 * sin(_t * 4.0)))
		if _near:
			PixelKit.plate(self, Vector2(0, -36), "%s PICK UP" % InputSupport.label("interact"), Color(0.55, 1.0, 0.7), 12)

## Scatter salvage around the outdoor area near the airlock. Gone at dusk (scene reload).
func scatter(ids: Array, n: int, seed_chance := 0.0) -> void:
	var world := get_tree().current_scene
	if world == null or not world.has_method("crate_drop_pos"):
		return
	var c: Vector2 = world.call("crate_drop_pos")
	var placed := 0
	for i in n:
		var pk := Pickup.new()
		if randf() < seed_chance:
			pk.genes = _rand_seed()
		else:
			pk.id = ids[randi() % ids.size()]
		world.add_child(pk)
		pk.global_position = c + Vector2(randf_range(-700, 700), randf_range(-260, 420))
		placed += 1
	if placed > 0:
		Journal.trigger("event:salvage")
		_say("SALVAGE OUTSIDE", "%d things got shaken loose near the base. They'll blow away at dusk." % placed, "info")

# ================================================================ plot node
## One soil plot outside. Pure view of Field.plots[index]; the plant is drawn from its genes.
class GardenPlot extends Node2D:
	const SIZE := Vector2(96, 72)
	const SOIL := preload("res://sprites/garden/soil.png")
	const COVER := preload("res://sprites/garden/cover.png")
	var index := 0
	var gone := 0       ## pieces already filled in by the hoe (0-9)
	var _near := false

	func _ready() -> void:
		add_to_group("garden_plot")
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	func center() -> Vector2:
		return global_position + SIZE * 0.5

	func _process(_d: float) -> void:
		var p := get_tree().get_first_node_in_group("player") as Node2D
		var dd: float = center().distance_to(p.global_position) if p != null and "is_outside" in p and p.is_outside else INF
		_near = dd <= Field.REACH and Field.claim(self, dd)
		queue_redraw()

	func _unhandled_input(event: InputEvent) -> void:
		if not _near or not event.is_action_pressed("interact") or event.is_echo():
			return
		var p := get_tree().get_first_node_in_group("player") as Node2D
		if p == null or ("current_wire" in p and p.current_wire != null) or ("is_build_mode" in p and p.is_build_mode):
			return
		if Field.plot_interact(index):
			get_viewport().set_input_as_handled()

	func _draw() -> void:
		if index >= Field.plots.size():
			return
		var pl: Dictionary = Field.plots[index]
		var genes: Array = pl["genes"]
		var stage := int(pl["stage"])
		if gone <= 0:
			draw_texture_rect_region(SOIL, Rect2(-20, 8, 136, 80), Rect2(0 if genes.is_empty() else 34, 0, 34, 20))
		elif gone < TillSpot.STEPS:
			draw_texture_rect_region(TillSpot.DIG, Rect2(-20, 8, 136, 80), Rect2((TillSpot.STEPS - gone - 1) * 34, 0, 34, 20))
		if not genes.is_empty():
			draw_texture_rect_region(Field.CROPS, Rect2(-8, -92, 112, 144), Rect2(stage * 28, Field.GOOD.find(genes[0]) * 36, 28, 36))
		if int(pl.get("cover", 0)) > 0:
			draw_texture_rect(COVER, Rect2(-16, -92, 128, 160), false)
		if not _near:
			return
		var key := InputSupport.label("interact")
		var txt := ""
		if genes.is_empty():
			txt = "NO SEEDS" if Field.seed_to_plant().is_empty() else "%s  PLANT" % key
		else:
			txt = Field.plant_name(genes).to_upper()
			if stage >= 3:
				txt += "   %s  PICK" % key
		PixelKit.plate(self, Vector2(SIZE.x * 0.5, -40.0 if genes.is_empty() else -124.0), txt, Color(0.55, 1.0, 0.7), 12)
