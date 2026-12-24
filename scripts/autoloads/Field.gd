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
	"CHILL": Color(0.82, 0.95, 1.0), "VOLATILE": Color(1.0, 0.28, 0.18), "AIRBURN": Color(0.9, 0.6, 0.5),
	"ANCHOR": Color(0.75, 0.7, 0.6), "FILTER": Color(0.6, 0.95, 0.85), "SLOW": Color(0.55, 0.5, 0.6)}
const PRE := {"SWIFT": "Dash", "WARM": "Ember", "BREATH": "Lung", "MEND": "Balm", "STEADY": "Iron",
	"SPARK": "Volt", "SIGHT": "Seer", "BITTER": "Gall", "DROWSY": "Dusk", "CHILL": "Frost", "VOLATILE": "Flare"}
const SUF := {"SWIFT": "Sprint", "WARM": "Glow", "BREATH": "Leaf", "MEND": "Bloom", "STEADY": "Root",
	"SPARK": "Coil", "SIGHT": "Bud", "BITTER": "Thorn", "DROWSY": "Moss", "CHILL": "Rime", "VOLATILE": "Burst"}
## What each gene does (seconds at strength 1). Shown in the journal-style HUD tooltip.
const INFO := {"SWIFT": "+20% speed", "WARM": "+warmth", "BREATH": "+oxygen", "MEND": "+health",
	"STEADY": "-40% hazard damage", "SPARK": "+reactor charge", "SIGHT": "see next hazard",
	"BITTER": "-health", "DROWSY": "-30% speed", "CHILL": "-warmth", "VOLATILE": "x2 all, ignites you",
	"ANCHOR": "devil can't pull you", "FILTER": "toxic air blocked", "SLOW": "-15% speed", "AIRBURN": "-oxygen"}
const DUR := {"SWIFT": 8.0, "WARM": 20.0, "BREATH": 20.0, "MEND": 15.0, "STEADY": 30.0, "SPARK": 20.0,
	"SIGHT": 60.0, "BITTER": 10.0, "DROWSY": 10.0, "CHILL": 15.0, "AIRBURN": 20.0,
	"ANCHOR": 60.0, "FILTER": 90.0, "SLOW": 60.0}
const CANCEL := [["WARM", "CHILL"], ["SWIFT", "DROWSY"], ["MEND", "BITTER"]]
const KIT_SLOTS := 6            ## hotbar slots (Baldi-style: few, so every slot matters)
const MAX_PLOTS := 3            ## dirt piles you can have at once
const GROW_SECONDS := 60.0      ## fallback only; real timing comes from _need() (scales with day length)
const REACH := 110.0

var plots: Array = []           ## [{genes: [], stage: 0..3, grow: float}]
var store := {"seeds": [], "pods": [], "brews": []}
var flare_today := false
var owed := 0.0                 ## kg owed to TOMORROW's rover (crafting). Negative = bonus (Signal Flare).
var owed_today := 0.0           ## what was owed into today's rover (applied in GameManager.budget_for_day)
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
var drip_today := false         ## Drip Line: every plot counts as watered
var soil_loose := 0.0           ## seconds the ground stays loose enough to till by hand (storm/quake/meteors)
var sel := 0
var _hud: Control
var _layer: CanvasLayer

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	for a in [["field_next", KEY_Q, JOY_BUTTON_RIGHT_STICK], ["field_use", KEY_F, JOY_BUTTON_LEFT_STICK], ["field_brew", KEY_B, JOY_BUTTON_BACK], ["field_drop", KEY_G, JOY_BUTTON_DPAD_DOWN]]:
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
	pack = []
	store = {"seeds": [], "pods": [], "brews": []}   # no seeds: they have to be found out on the plain
	flare_today = false
	owed = 0.0
	owed_today = 0.0
	kit = {}
	gathered = {}
	_clear_day()
	_morning = _now()

func _now() -> Dictionary:
	return {"plots": plots.duplicate(true), "store": store.duplicate(true), "flare": flare_today,
		"owed": owed, "owed_today": owed_today, "kit": kit.duplicate(), "lit": flare_lit, "gathered": gathered.keys(), "pack": pack.duplicate(true)}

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
			plots.append({"genes": gs, "stage": clampi(int(p.get("stage", 0)), 0, 3), "grow": float(p.get("grow", 0.0)), "mut": bool(p.get("mut", false)),
				"soil": 1, "wet": bool(p.get("wet", false)), "cover": clampi(int(p.get("cover", 0)), 0, 2),
				"pos": [float(pos[0]), float(pos[1])] if has_pos else null})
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
	owed = float(d.get("owed", 0.0))
	owed_today = float(d.get("owed_today", 0.0))
	flare_lit = bool(d.get("lit", false))
	pack = []
	for q in (d.get("pack", []) if d.get("pack") is Array else []):
		if q is Dictionary and q.has("kind") and int(q.get("n", 0)) > 0:
			pack.append(q)
	gathered = {}
	for g in (d.get("gathered", []) if d.get("gathered") is Array else []):
		gathered[str(g)] = true
	kit = {}
	var k: Variant = d.get("kit", {})
	if k is Dictionary:
		for id in k:
			if ShopCatalog.by_id(str(id)) != null:
				kit[str(id)] = maxi(0, int(k[id]))

## Gathered/crafted/leftover gear goes back in your pockets at dawn (never into the crate, never refunded).
func restore_kit() -> void:
	for id in kit:
		var n: int = int(kit[id])
		if n <= 0 or not GameManager.inventory.has(id):
			continue
		if GameManager.get_item_count(id) == 0 and not has_free_slot():
			continue   # never start a day over the belt limit
		GameManager.inventory[id] = maxi(int(GameManager.inventory[id]), n)
		GameManager.equipped_loadout[id] = maxi(int(GameManager.equipped_loadout.get(id, 0)), n)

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
	var surge := 2.0 if GameManager.has_cond("GROWTH SURGE") else 1.0
	for p in plots:
		if not p["genes"].is_empty() and int(p["stage"]) < 3:
			# the night counts as 0.7 of a day of growth (watered or not: dew)
			var g := float(p["grow"]) + 0.7 * GameManager.day_length * surge
			var need := _need(p)
			while g >= need and int(p["stage"]) < 3:
				g -= need
				p["stage"] = int(p["stage"]) + 1
			p["grow"] = g if int(p["stage"]) < 3 else 0.0
		p["wet"] = false
	flare_today = false
	kit = {}
	for it in ShopCatalog.items():
		if it.effect_type == "carry" and GameManager.get_item_count(it.id) > 0:
			kit[it.id] = GameManager.get_item_count(it.id)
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
	Journal.trigger("event:effect")
	var e: Dictionary = effects.get(g, {"t": 0.0, "k": 0.0})
	e["t"] = maxf(float(e["t"]), DUR[g] * dur_mul)
	e["k"] = maxf(float(e["k"]), k)
	effects[g] = e

func k_of(g: String) -> float:
	return float(effects[g]["k"]) if effects.has(g) else 0.0

func speed_mult() -> float:
	return clampf(1.0 + 0.2 * k_of("SWIFT") - 0.3 * k_of("DROWSY") - 0.15 * k_of("SLOW") - (0.1 if effects.has("ANCHOR") else 0.0), 0.45, 1.9) * TestMode.walk_speed

func damage_mult() -> float:
	return 1.0 - 0.4 * minf(k_of("STEADY"), 1.5)

## genes -> strength. raw = eaten straight off the plant.
func consume(strengths: Dictionary, raw: bool) -> void:
	var mult := 1.0
	var dmul := float(strengths.get("_d", 1.0))
	if strengths.has("VOLATILE"):
		mult = 2.0
		Hazards.ignite("A VOLATILE BREW")
	for g in strengths:
		if g == "VOLATILE" or str(g).begins_with("_"):
			continue
		var k: float = float(strengths[g]) * mult * (0.5 if raw and GOOD.has(g) else 1.0)
		apply(g, k, dmul)
		if g == "SPARK":
			BaseManager.calculate_power()

func _process(delta: float) -> void:
	var ph := GameManager.current_phase
	var live := ph == GameManager.Phase.SURVIVE or ph == GameManager.Phase.ROVER
	var want := ph == GameManager.Phase.SURVIVE and get_tree().get_first_node_in_group("player") != null and get_tree().current_scene != null and get_tree().current_scene.has_method("checkpoint_phase") and not Transition.transitioning
	_hud_a = move_toward(_hud_a, 1.0 if want else 0.0, delta * (2.0 if want else 6.0))   # fades in after the rover, never pops
	if _garden_world != null and is_instance_valid(_garden_world) and _garden_nodes.size() != plots.size():
		_sync_garden()
	_layer.visible = _hud_a > 0.01
	_hud.modulate.a = _hud_a
	_hud.position.y = (1.0 - _hud_a) * 40.0
	if _layer.visible:
		_hud.queue_redraw()
	if ph != GameManager.Phase.SURVIVE:
		if not live and not effects.is_empty():
			effects.clear()
		return
	for p in plots:
		if drip_today and int(p.get("soil", 0)) >= 1:
			p["wet"] = true
		if not p["genes"].is_empty() and int(p["stage"]) < 3:
			p["grow"] = float(p["grow"]) + delta * (1.0 if bool(p.get("wet", false)) else 0.4)
			if p["grow"] >= _need(p):
				p["grow"] = 0.0
				p["stage"] = int(p["stage"]) + 1
	_tick_effects(delta)
	soil_loose = maxf(0.0, soil_loose - delta)
	if overclock_left > 0.0:
		overclock_left -= delta
		if overclock_left <= 0.0:
			BaseManager.reactor_energy = maxf(0.0, BaseManager.reactor_energy - 30.0)
			BaseManager.calculate_power()
			Notify.push("OVERCLOCK BURNED OUT", "The reactor lost 30% charge.", "warn")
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

# ================================================================ hotbar (6 slots, Minecraft/Baldi style)
## Workbench recipes: two items in, one stack out. Cost = kg taken off TOMORROW's rover.
const RECIPES := {
	"Scrap Metal+Scrap Metal": ["Patch Kit", 1, 60.0],
	"Scrap Metal+Spare Parts": ["Patch Kit", 2, 40.0],
	"Ice Shard+Ice Shard": ["Water Flask", 2, 30.0],
	"Heat Pack+Ice Shard": ["Water Flask", 2, 20.0],
	"Meteor Shard+Scrap Metal": ["Meteor Battery", 1, 80.0],
	"Meteor Shard+Meteor Shard": ["Signal Flare", 1, 100.0],
	"Regolith+Regolith": ["Fertilizer", 1, 40.0],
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
## Cauldron additives (besides pods and brews).
const BREW_ADD := {"Water Flask": "+50% duration", "Meteor Shard": "+0.5 strength, may turn VOLATILE",
	"Ice Shard": "stabilises: removes VOLATILE", "Regolith": "filters out bad genes, -25% strength",
	"Brine": "+50% duration, cures CHILL", "Sulfur Crust": "+1 strength, adds BITTER (filter it)",
	"Perchlorate Salt": "x2 duration, 35% VOLATILE (Ice stops it)", "Glow Lichen": "+0.5 strength, adds MEND + SIGHT"}
const SOURCES := {
	"Scrap Metal": "Salvage after dust storms, quakes and dust devils.", "Ice Shard": "Left behind by frost fronts, sometimes storms.",
	"Meteor Shard": "Glowing rocks left in meteor craters.", "Regolith": "Rattled loose by dust storms and quakes.",
	"Patch Kit": "Workbench: Scrap + Scrap. Sometimes on the rover.", "Water Flask": "Workbench: Ice + Ice. On the rover.",
	"Meteor Battery": "Workbench: Meteor Shard + Scrap.", "Rich Compost": "Workbench: Fertilizer + Regolith.",
	"Signal Flare": "Workbench: Meteor Shard + Meteor Shard.", "Storm Shroud": "Workbench: Regolith + Scrap.",
	"Fertilizer": "Rover, or Workbench: Regolith + Regolith.", "Seed Pack": "Rover. Loose seeds also turn up in storm salvage.",
	"Heat Pack": "Rover, or a WARM brew.", "O2 Canister": "Rover, Water Flask, or a BREATH brew.",
	"Speed Potion": "Rover, or a SWIFT brew.", "Hazard Scanner": "Rover, or a SIGHT brew.",
	"Spare Parts": "Rover, or the better Patch Kit.", "Overclock Chip": "Rover. A Meteor Battery is the cheap cousin.",
	"Med Kit": "Rover, or a MEND brew.",
	"Iron Nodule": "Rock outcrops out on the plain (hold E).", "Brine": "Puddles out on the plain.",
	"Sulfur Crust": "Steaming vents. Mind the fumes.", "Perchlorate Salt": "White salt flats.",
	"Glow Lichen": "Rare, glowing, only far from the base.", "Thermite Charge": "Workshop: Iron + Meteor Shard.",
	"Repair Drone": "Workshop: Iron + Meteor Battery.", "Reinforced Plate": "Rover, or Workshop: Iron + Scrap.",
	"Cable Clamps": "Rover, or Workshop: Iron + Iron.", "Surge Arrestor": "Rover, or Workshop: Meteor Battery + Scrap.",
	"Oxy Candle": "Rover, or Workshop: Perchlorate + Scrap.", "Crop Cover": "Rover, or Workshop: Ice + Scrap.",
	"Drip Line": "Rover, or Workshop: Brine + Regolith.", "Hoe": "Workshop: Sticks + Iron.", "Sticks": "Rover (from day 2)."}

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

func entries() -> Array:
	var out: Array = []
	for it in ShopCatalog.items():
		if it.effect_type == "carry" and GameManager.get_item_count(it.id) > 0:
			out.append({"kind": "item", "id": it.id, "name": it.name, "count": GameManager.get_item_count(it.id), "tag": it.category, "genes": []})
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
			var genes: Array = brew_genes(x) if x is Dictionary else x
			var nm: String = plant_name(genes) + {"seeds": " Seed", "pods": " Pod", "brews": " Brew"}[kind]
			out.append({"kind": kind, "data": x, "genes": genes, "name": nm, "count": groups[JSON.stringify(x)],
				"tag": {"seeds": "SEED", "pods": "POD", "brews": "BREW"}[kind]})
	return out

func has_free_slot() -> bool:
	return TestMode.infinite_on() or entries().size() < KIT_SLOTS

func _take(e: Dictionary) -> void:
	if e["kind"] == "item":
		_spend(e["id"])
	else:
		_unstock(e["kind"], e["data"])

func _unstock(kind: String, data: Variant) -> void:
	if not TestMode.infinite_on():
		store[kind].erase(data)

## First belt entry of the row being shown. Normal play never has more than one row; test runs do.
func belt_start() -> int:
	return (sel / KIT_SLOTS) * KIT_SLOTS

func belt_rows() -> int:
	return maxi(1, ceili(float(entries().size()) / KIT_SLOTS))

func turn_belt(dir: int) -> void:
	if belt_rows() > 1:
		_select(posmod(sel / KIT_SLOTS + dir, belt_rows()) * KIT_SLOTS)

func _put(e: Dictionary) -> void:
	if e["kind"] == "item":
		GameManager.add_to_inventory(e["id"])
		GameManager.equipped_loadout[e["id"]] = int(GameManager.equipped_loadout.get(e["id"], 0)) + 1
	else:
		store[e["kind"]].append(e["data"])

## Atomic kit change: takes, then adds; if the kit overflows, everything is undone.
func _commit(takes: Array, adds: Array) -> bool:
	for e in takes:
		_take(e)
	for e in adds:
		_put(e)
	if entries().size() > KIT_SLOTS and not TestMode.infinite_on():
		for e in adds:
			_take(e)
		if pack.size() + adds.size() <= PACK_SLOTS:
			for e in adds:
				_pack_add(e, 1)
			_say("BELT FULL", "", "info")
			SaveManager.request_checkpoint("kit")
			return true
		for e in takes:
			_put(e)
		_say("KIT FULL", "Only %d slots. Use, combine or drop something (G)." % KIT_SLOTS, "warn")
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

func _unhandled_input(event: InputEvent) -> void:
	var ph := GameManager.current_phase
	if ph != GameManager.Phase.SURVIVE and ph != GameManager.Phase.ROVER:
		return
	var p := _player()
	if p == null or ("input_locked" in p and p.input_locked) or get_tree().paused:
		return
	var list := entries()
	if event is InputEventKey and event.pressed and not event.echo and (event.physical_keycode == KEY_I or event.physical_keycode == KEY_TAB):
		open_inventory()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode >= KEY_1 and event.physical_keycode <= KEY_6:
		_select(belt_start() + int(event.physical_keycode - KEY_1))
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.pressed and not ("is_build_mode" in p and p.is_build_mode):
		if event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			var dir := 1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1
			if event.shift_pressed and belt_rows() > 1:
				turn_belt(dir)
			else:
				_select(posmod(sel + dir, belt_rows() * KIT_SLOTS))
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("field_next") and not event.is_echo():
		_select(posmod(sel + 1, belt_rows() * KIT_SLOTS))
	elif event.is_action_pressed("field_use") and not event.is_echo():
		if sel < list.size():
			_use(list[sel], p)
	elif event.is_action_pressed("field_brew") and not event.is_echo():
		var st := _station_near(p)
		_say("NOTHING TO USE HERE", "", "info")
	elif event.is_action_pressed("field_drop") and not event.is_echo():
		if sel < list.size():
			if _drop_armed > 0.0:
				_drop_armed = 0.0
				_take(list[sel])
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
	var f := Engine.get_process_frames()
	if f != _cl_frame:
		_cl_owner = _cl_best
		_cl_best = null
		_cl_d = INF
		_cl_frame = f
	if d < _cl_d:
		_cl_d = d
		_cl_best = n
	return _cl_owner == n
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
			_unstock("pods", e["data"])
			var s := {}
			for g in e["data"]:
				s[g] = 1.0
			consume(s, true)
			_say("ATE A " + str(e["name"]).to_upper(), "Raw: good genes at half strength, bad ones full. Brewing is better.", "good")
		"brews":
			if not surviving:
				return
			_unstock("brews", e["data"])
			consume(e["data"], false)
			GameAudio.sfx("repair_done", -10.0)
			_say("DRANK " + str(e["name"]).to_upper(), ", ".join(e["genes"]), "good")
		"item":
			if surviving or e["id"] == "Seed Pack":
				_use_item(e["id"], p)

func _use_item(id: String, p: Node2D) -> void:
	match id:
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
			_say("OVERCLOCKED", "+50% reactor output for 30s, then it burns 30% charge.", "warn")
		"Seed Pack":
			if not _commit(_item("Seed Pack"), [{"kind": "seeds", "data": _rand_seed()}, {"kind": "seeds", "data": _rand_seed()}]):
				return
			_say("SEED PACK", "Two unknown seeds. Read their leaves once they sprout.", "good")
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
				if randf() < 0.2:
					pl["genes"] = _mutate(pl["genes"])
					pl["mut"] = true
				_say("RICH COMPOST", plant_name(pl["genes"]) + " shot up to ripe.", "good")
			elif int(pl["stage"]) < 3:
				pl["stage"] = int(pl["stage"]) + 1
				_say("FERTILIZED", plant_name(pl["genes"]) + " grew a stage.", "good")
			else:
				pl["genes"] = _mutate(pl["genes"])
				pl["mut"] = true
				_say("FORCED MUTATION", "It became " + plant_name(pl["genes"]) + ".", "warn")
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
			apply("BREATH", 1.0, 1.5)
			effects.erase("CHILL")
			_say("WATER FLASK", "Split for oxygen. Warms the chill away.", "good")
		"Ice Shard":
			BaseManager.oxygen_level = minf(100.0, BaseManager.oxygen_level + 10.0)
			apply("CHILL", 0.6)
			_say("CRUNCHED ICE", "+10 oxygen. Brr.", "info")
		"Meteor Battery":
			BaseManager.reactor_energy = minf(100.0, BaseManager.reactor_energy + 40.0)
			BaseManager.calculate_power()
			Hazards._hurt(6.0, "SHOCKED BY A METEOR BATTERY", true)
			_say("METEOR BATTERY", "+40% reactor charge. It bit back.", "warn")
		"Storm Shroud":
			apply("STEADY", 1.5, 2.0)
			_say("STORM SHROUD", "Hazard damage cut hard for a minute.", "good")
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
			for pl in plots:
				if int(pl.get("soil", 0)) >= 1:
					pl["wet"] = true
			_say("DRIP LINE LAID", "Every plot stays watered for the rest of the day.", "good")
		"Hoe":
			hoe_till(p)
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
			BaseManager.reactor_energy = maxf(0.0, BaseManager.reactor_energy - 10.0)
			BaseManager.calculate_power()
			_say("SURGE ARRESTOR", "The next power surge goes into the ground. -10% charge to install.", "good")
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
			BaseManager.oxygen_level = minf(100.0, BaseManager.oxygen_level + 30.0)
			Hazards._hurt(5.0, "SCALDED BY AN OXY CANDLE", true)
			_say("OXY CANDLE", "+30 oxygen. Hot hands.", "good")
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
			BaseManager.reactor_energy = maxf(0.0, BaseManager.reactor_energy - 15.0)
			BaseManager.calculate_power()
			_say("REPAIR DRONE", "Fixed %d machine(s). Drank 15%% of the reactor." % fixed, "good")
		"Brine":
			if plot_water(p):
				return
			_say("BRINE", "Water a tilled plot with it, or take it to the lab.", "info")
			return
		"Scrap Metal", "Meteor Shard", "Iron Nodule", "Sulfur Crust", "Perchlorate Salt", "Glow Lichen":
			_say("MATERIAL", "Use it at the workshop or the chemistry lab at the back of the base.", "info")
			return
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

# ================================================================ stations (back wall of the base)
func _station_near(p: Node2D) -> Station:
	for st in get_tree().get_nodes_in_group("field_station"):
		if st._near:
			return st
	return null

func _same(a: Dictionary, b: Dictionary) -> bool:
	return a["kind"] == b["kind"] and str(a.get("id", "")) == str(b.get("id", "")) and JSON.stringify(a.get("data")) == JSON.stringify(b.get("data"))

## Put one of a belt entry on a bench (StationMenu).
func station_put(st, e: Dictionary) -> void:
	if st.slots.size() >= st.cap():
		_say("TABLE FULL", "Take something back or work the bench.", "warn")
		return
	var used := 0
	for s in st.slots:
		if _same(s, e):
			used += 1
	if used >= int(e["count"]):
		_say("NONE LEFT", "All your %s are already on it." % str(e["name"]), "warn")
		return
	if st.kind == "lab" and not (e["kind"] == "pods" or e["kind"] == "brews" or (e["kind"] == "item" and BREW_ADD.has(e["id"]))):
		_say("WON'T DISSOLVE", "The lab takes pods, brews and additives (see the lab notes).", "warn")
		return
	st.slots.append(e.duplicate(true))
	st.bump = 1.0
	GameAudio.sfx("ui_move", -6.0, 0.05, 0.1)

func _available(slots: Array) -> bool:
	var list := entries()
	for s in slots:
		var need := 0
		for o in slots:
			if _same(o, s):
				need += 1
		var have := 0
		for e in list:
			if _same(e, s):
				have = int(e["count"])
		if have < need:
			return false
	return true

## What the workbench would make: [adds, cost, label] or [] when there is no recipe.
func craft_preview(slots: Array) -> Array:
	if slots.size() != 2:
		return []
	var a: Dictionary = slots[0]
	var b: Dictionary = slots[1]
	if a["kind"] == "item" and b["kind"] == "item":
		var ids := [str(a["id"]), str(b["id"])]
		ids.sort()
		var key := "+".join(ids)
		if RECIPES.has(key):
			var r: Array = RECIPES[key]
			return [_item(r[0], r[1]), float(r[2]), "%s x%d" % [r[0], r[1]], key]
	elif a["kind"] == "seeds" and b["kind"] == "seeds":
		var child := _cross(a["data"], b["data"])
		return [[{"kind": "seeds", "data": child}], 50.0, "SPLICED SEED", "Seed+Seed"]
	for pair in [[a, b], [b, a]]:
		if pair[0]["kind"] == "pods" and pair[1]["kind"] == "item" and pair[1]["id"] == "Regolith":
			return [[{"kind": "seeds", "data": pair[0]["data"].duplicate()}], 20.0, "SEED OF " + plant_name(pair[0]["data"]).to_upper(), "Pod+Regolith"]
	return []

func station_work(st) -> void:
	if st.slots.is_empty():
		_say("IT'S EMPTY", "Select a slot and press %s to put it on." % InputSupport.label("interact"), "warn")
		return
	if not _available(st.slots):
		st.slots.clear()
		_say("SOMETHING'S MISSING", "You used an item that was on the station.", "warn")
		return
	if st.kind == "workshop":
		var pv := craft_preview(st.slots)
		if pv.is_empty():
			_say("NO RECIPE", "Those two don't go together. Check the Crafting Manual.", "warn")
			return
		if _commit(st.slots, pv[0]):
			if not TestMode.infinite_on():
				owed += float(pv[1])
			learn("recipe", str(pv[3]))
			GameAudio.sfx("repair_done", -6.0)
			_say("CRAFTED " + str(pv[2]).to_upper(), "Tomorrow's rover carries %d KG less." % int(pv[1]), "good")
			st.slots.clear()
			st.bump = 1.0
		return
	var has_base := false
	for s in st.slots:
		has_base = has_base or s["kind"] == "pods" or s["kind"] == "brews"
	if not has_base or st.slots.size() < 2:
		_say("NEEDS MORE", "Two or more ingredients, at least one pod or brew.", "warn")
		return
	var res := brew_mix(st.slots)
	if res.is_empty():
		for s in st.slots:
			_take(s)
		st.slots.clear()
		_say("IT FIZZLED", "The genes cancelled out. Wasted.", "warn")
		return
	if _commit(st.slots, [{"kind": "brews", "data": res}]):
		learn("brew", plant_name(brew_genes(res)))
		GameAudio.sfx("repair_done", -6.0)
		_say("BREWED " + plant_name(brew_genes(res)).to_upper(), ", ".join(brew_genes(res)), "good")
		st.slots.clear()
		st.bump = 1.0

## The cauldron. Gene counts across all ingredients: 1 = x1, 2 = x1.5, 3 = x2, 4+ = x2.5.
## Opposites cancel. Additives: Water +50% duration, Meteor +0.5 (30% VOLATILE), Ice removes VOLATILE, Regolith filters bad genes.
func brew_mix(parts: Array, preview := false) -> Dictionary:
	var count := {}
	var dur := 1.0
	var salt := false
	var cure := false
	var amp := 0.0
	var filt := false
	var stab := false
	var spark := false
	for e in parts:
		match e["kind"]:
			"pods":
				for g in e["data"]:
					count[g] = int(count.get(g, 0)) + 1
			"brews":
				for g in brew_genes(e["data"]):
					count[g] = int(count.get(g, 0)) + (2 if float(e["data"][g]) >= 1.5 else 1)
			"item":
				match e["id"]:
					"Water Flask":
						dur += 0.5
					"Meteor Shard":
						amp += 0.5
						spark = true
					"Ice Shard":
						stab = true
					"Regolith":
						filt = true
					"Brine":
						dur += 0.5
						cure = true
					"Sulfur Crust":
						amp += 1.0
						count["BITTER"] = int(count.get("BITTER", 0)) + 1
					"Perchlorate Salt":
						dur *= 2.0
						salt = true
					"Glow Lichen":
						amp += 0.5
						count["MEND"] = int(count.get("MEND", 0)) + 1
						count["SIGHT"] = int(count.get("SIGHT", 0)) + 1
	if cure:
		count.erase("CHILL")
	for pair in CANCEL:
		var m := mini(int(count.get(pair[0], 0)), int(count.get(pair[1], 0)))
		for g in pair:
			if count.has(g):
				count[g] = int(count[g]) - m
	if stab:
		count.erase("VOLATILE")
	elif not preview and ((spark and randf() < 0.3) or (salt and randf() < 0.35)):
		count["VOLATILE"] = 1
	if filt:
		for g in BAD:
			count.erase(g)
	var out := {}
	for g in count:
		if int(count[g]) > 0:
			var s: float = [0.0, 1.0, 1.5, 2.0, 2.5][mini(int(count[g]), 4)]
			if g != "VOLATILE":
				s = (s + amp) * (0.75 if filt else 1.0)
			out[g] = snappedf(s, 0.25)
	if not out.is_empty() and dur > 1.0:
		out["_d"] = dur
	return out

## Old two-pod brew (kept for saves / tests).
func brew_of(a: Array, b: Array) -> Dictionary:
	return brew_mix([{"kind": "pods", "data": a}, {"kind": "pods", "data": b}])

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
func nearest_plot(p: Node2D, want_empty: bool) -> int:
	if p == null or not ("is_outside" in p and p.is_outside):
		return -1
	for g in get_tree().get_nodes_in_group("garden_plot"):
		var i: int = g.index
		if g.center().distance_to(p.global_position) <= REACH and (plots[i]["genes"].is_empty() == want_empty):
			return i
	return -1

func plant(i: int, genes: Array) -> void:
	_unstock("seeds", genes)
	if int(plots[i].get("soil", 0)) < 1:
		_say("THE GROUND IS TOO HARD", "Till it first.", "warn")
		return
	var keep: Dictionary = plots[i]
	plots[i] = {"genes": genes.duplicate(), "stage": 0, "grow": 0.0, "mut": false, "soil": 1, "wet": bool(keep.get("wet", false)), "cover": int(keep.get("cover", 0)), "pos": keep.get("pos")}
	GameAudio.sfx("ui_move", -6.0, 0.05, 0.1)
	var when := "ripe by tomorrow" if is_strong(genes) else "ripe before sunset if I keep it watered"
	_say("PLANTED " + plant_name(genes).to_upper(), "Water it! " + when.capitalize() + ".", "good")
	SaveManager.request_checkpoint("plant")

func harvest(i: int) -> void:
	var pl: Dictionary = plots[i]
	var genes: Array = pl["genes"]
	var seed := genes.duplicate()
	var mate := -1
	for j in plots.size():
		if j != i and not plots[j]["genes"].is_empty() and int(plots[j]["stage"]) >= 2 and plot_pos(j).distance_to(plot_pos(i)) < 160.0:
			mate = j
			break
	var strong := is_strong(genes)
	var note := ("3 pods + 1 seed." if strong else "2 pods + 1 seed.")
	if mate >= 0:
		seed = _cross(genes, plots[mate]["genes"])
		note = "Cross-pollinated with %s!" % plant_name(plots[mate]["genes"])
	if randf() < mutation_chance():
		seed = _mutate(seed)
		note += " The seed MUTATED."
	var adds: Array = [{"kind": "pods", "data": genes.duplicate()}, {"kind": "pods", "data": genes.duplicate()}, {"kind": "seeds", "data": seed}]
	if strong:
		adds.append({"kind": "pods", "data": genes.duplicate()})
	if not _commit([], adds):
		return
	var sorted_g := genes.duplicate()
	sorted_g.sort()
	learn("strain", plant_name(sorted_g) + " (" + ", ".join(sorted_g) + ")")
	plots[i] = {"genes": [], "stage": 0, "grow": 0.0, "soil": 1, "wet": false, "cover": int(pl.get("cover", 0)), "pos": pl.get("pos")}
	GameAudio.sfx("repair_done", -6.0)
	_say("HARVESTED " + plant_name(genes).to_upper(), note, "good")
	SaveManager.request_checkpoint("harvest")

## OP plants (3+ genes, or mutated) take until the next day, and give an extra pod.
func is_strong(genes: Array) -> bool:
	return genes.size() >= 3

## Daylight seconds (watered) per growth stage. Normal crops ripen ~1 minute before sunset if planted at dawn;
## strong ones need about 1.6 days.
func _need(pl: Dictionary) -> float:
	var day := maxf(GameManager.day_length, 90.0)
	if is_strong(pl["genes"]) or bool(pl.get("mut", false)):
		return day * 1.6 / 3.0
	return (day - 60.0) / 3.0

func can_till() -> bool:
	return GameManager.get_item_count("Hoe") > 0

const WATER_ITEMS := ["Brine", "Water Flask", "Ice Shard"]

## Water the nearest dry, tilled plot with the selected water item (or any Brine / flask / ice on the belt).
func plot_water(p: Node2D, only := -1) -> bool:
	var idx := only
	if idx < 0:
		for g in get_tree().get_nodes_in_group("garden_plot"):
			var pl: Dictionary = plots[g.index]
			if g.center().distance_to(p.global_position) <= REACH and int(pl.get("soil", 0)) >= 1 and not bool(pl.get("wet", false)):
				idx = g.index
				break
	if idx < 0:
		return false
	var list := entries()
	var cur: Dictionary = list[clampi(sel, 0, list.size() - 1)] if not list.is_empty() else {}
	var use := ""
	if cur.get("kind", "") == "item" and WATER_ITEMS.has(str(cur.get("id", ""))):
		use = str(cur["id"])
	else:
		for w in WATER_ITEMS:
			if GameManager.get_item_count(w) > 0:
				use = w
				break
	if use == "":
		return false
	_spend(use)
	plots[idx]["wet"] = true
	GameAudio.sfx("ui_select", -8.0, 0.1, 0.0)
	_say("WATERED", "Used %s. It grows full speed today." % use, "good")
	return true

func plot_interact(i: int, p: Node2D) -> bool:
	var pl: Dictionary = plots[i]
	pl["soil"] = 1
	if pl["genes"].is_empty():
		if store["seeds"].is_empty():
			if not bool(pl.get("wet", false)) and plot_water(p, i):
				return true
			return false
		var list := entries()
		var cur: Dictionary = list[clampi(sel, 0, list.size() - 1)] if not list.is_empty() else {}
		if cur.get("kind", "") == "item" and WATER_ITEMS.has(str(cur.get("id", ""))) and not bool(pl.get("wet", false)):
			return plot_water(p, i)
		plant(i, cur["data"] if cur.get("kind", "") == "seeds" else store["seeds"][0])
		return true
	if int(pl["stage"]) >= 3:
		harvest(i)
		return true
	if not bool(pl.get("wet", false)):
		if plot_water(p, i):
			return true
		_say("IT'S THIRSTY", "Water it with Brine, a Water Flask or Ice. Dry crops grow at 40%.", "warn")
		return true
	return false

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
			_say("STORM DAMAGED THE GARDEN", "%d crop(s) set back a stage. STEADY strains hold firm." % hit, "warn")
	elif hname == "Solar Flare":
		flare_today = true
		var mut := 0
		for p in plots:
			if not p["genes"].is_empty() and randf() < 0.35:
				p["genes"] = _mutate(p["genes"])
				p["mut"] = true
				mut += 1
		if mut > 0:
			_say("THE FLARE MUTATED %d CROP(S)" % mut, "Seeds harvested today mutate far more often.", "info")

## A meteor landed: crops nearby get set back (unless under a Crop Cover), and the crater may leave a shard.
func on_meteor_impact(pos: Vector2) -> void:
	var p := _player()
	var outside: bool = p != null and "is_outside" in p and p.is_outside
	for g in get_tree().get_nodes_in_group("garden_plot"):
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
	var pool: Array = []
	for e in entries():
		if e["kind"] == "item":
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
func hoe_till(p: Node2D) -> void:
	if not ("is_outside" in p and p.is_outside):
		_say("NOT ON METAL", "Till the ground outside.", "warn")
		return
	var fv: Vector2 = p.facing_vec if "facing_vec" in p else Vector2.DOWN
	var at := (p.global_position + fv * 70.0).snapped(Vector2(16, 16))
	if at.distance_to(garden_origin) < 110.0:
		_say("NOT IN THE DOORWAY", "Dig a bit further out.", "warn")
		return
	for i in plots.size():
		if plot_pos(i).distance_to(at) < 84.0:
			return   # there's a pile right there already
	if plots.size() >= MAX_PLOTS:
		_say("ONLY 3 DIRT PILES", "Harvest one first.", "warn")
		return
	plots.append({"genes": [], "stage": 0, "grow": 0.0, "mut": false, "soil": 1, "wet": false, "cover": 0, "pos": [at.x, at.y]})
	_sync_garden()
	GameAudio.sfx("ui_move", -4.0, 0.2, 0.0)
	Hazards.shake(2.0)
	Journal.trigger("event:garden")
	SaveManager.request_checkpoint("till")

# ================================================================ pixel icons (8x8, shared by hotbar, pickups, books)
## Palette keys: o outline, w white, g grey, d dark, r red, y yellow, b blue, c cyan, n green, p pink, m mauve, k brown, s sand, a amber.
const PAL := {"o": Color(0.047, 0.055, 0.094), "w": Color(0.92, 0.94, 1.0), "g": Color(0.45, 0.48, 0.6), "d": Color(0.22, 0.23, 0.31),
	"r": Color(1.0, 0.35, 0.3), "y": Color(1.0, 0.86, 0.3), "b": Color(0.3, 0.5, 1.0), "c": Color(0.45, 0.9, 1.0), "n": Color(0.45, 1.0, 0.55),
	"p": Color(1.0, 0.5, 0.62), "m": Color(0.7, 0.5, 1.0), "k": Color(0.5, 0.3, 0.18), "s": Color(0.78, 0.45, 0.28), "a": Color(1.0, 0.6, 0.25)}
const ICONS := {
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
	"Hoe":          [".oooo...", ".oggo...", "..ogko..", "....oko.", ".....oko", "......ok", ".......o", "........"],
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

## Draws an 8x8 icon into r. c1/c2 recolour the "1"/"2" pixels (gene colours for seeds/pods/brews).
static func draw_icon(ci: CanvasItem, key: String, r: Rect2, c1 := Color.WHITE, c2 := Color.WHITE, glow := 0.0, mono := Color(0, 0, 0, 0)) -> void:
	var rows: Array = ICONS.get(key, ICONS["Scrap Metal"])
	var px := floorf(minf(r.size.x, r.size.y) / 8.0)
	var o := r.position + (r.size - Vector2(px, px) * 8.0) * 0.5
	if glow > 0.0:
		var gc := c1 if c1 != Color.WHITE else Color(1.0, 0.86, 0.3)
		for i in 3:
			ci.draw_circle(o + Vector2(px, px) * 4.0, px * (3.0 + i * 1.6), Color(gc.r, gc.g, gc.b, 0.12 * glow / (i + 1)))
	for y in 8:
		var row: String = rows[y]
		for x in 8:
			var ch := row[x]
			if ch == ".":
				continue
			var col: Color = c1 if ch == "1" else (c2 if ch == "2" else PAL.get(ch, Color.MAGENTA))
			if mono.a > 0.0:   # paper/ink look: outline in ink, fills as a light wash
				col = mono if ch in ["o", "d", "k"] else (Color(mono, mono.a * 0.12) if ch == "w" else Color(mono, mono.a * 0.45))
			if glow > 0.0 and ch in ["1", "2", "w", "y", "c"]:
				col = Color(col.r * (1.0 + 0.6 * glow), col.g * (1.0 + 0.6 * glow), col.b * (1.0 + 0.6 * glow), col.a)
			ci.draw_rect(Rect2(o + Vector2(x, y) * px, Vector2(px, px)), col)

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
	c.draw_string(font, Vector2(x0 + w + 12.0, y0 + slot * 0.62), "I  BAG %d" % pack.size(), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.75, 0.78, 0.9, 0.75))
	var first := belt_start()
	if belt_rows() > 1:
		c.draw_string(font, Vector2(x0 + w + 12.0, y0 + slot * 0.62 + 18.0), "ROW %d/%d  SHIFT+SCROLL" % [sel / KIT_SLOTS + 1, belt_rows()], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.45, 1.0, 0.55, 0.9))
	var out := Color(0.047, 0.055, 0.094)
	# effect chips above the bar
	var chips: Array = []
	for g in effects:
		chips.append([g, ceili(float(effects[g]["t"]))])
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
		var col: Color = COL.get(chips[i][0], Color(1.0, 0.82, 0.35))
		var rr := Rect2(cx, y0 - 46.0, widths[i], 20.0)
		c.draw_rect(rr.grow(2.0), out)
		c.draw_rect(rr, Color(0.106, 0.114, 0.169))
		c.draw_rect(Rect2(rr.position, Vector2(4, 20)), col)
		c.draw_string(font, rr.position + Vector2(9, 15), "%s %d" % chips[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, col)
		cx += widths[i] + 6.0
	# the bar
	c.draw_rect(Rect2(x0 - 8, y0 - 8, w + 16, slot + 16).grow(0), out)
	c.draw_rect(Rect2(x0 - 4, y0 - 4, w + 8, slot + 8), Color(0.106, 0.114, 0.169, 0.96))
	for i in KIT_SLOTS:
		var r := Rect2(x0 + i * (slot + gap), y0, slot, slot)
		var on := first + i == sel
		if on:
			r = r.grow(2.0 + _pop * 3.0)
		c.draw_rect(r, out)
		c.draw_rect(r.grow(-3.0), Color(0.16, 0.17, 0.24) if not on else Color(0.27, 0.29, 0.38))
		c.draw_rect(Rect2(r.position + Vector2(3, 3), Vector2(r.size.x - 6, 3)), Color(0.45, 0.48, 0.6, 0.6 if on else 0.25))
		if on:
			var a := Color(1.0, 0.82, 0.35)
			for k in [[0, 0], [1, 0], [0, 1], [1, 1]]:
				var p := r.position + Vector2(k[0] * (r.size.x - 8), k[1] * (r.size.y - 8))
				c.draw_rect(Rect2(p, Vector2(8, 8)), a)
			c.draw_rect(r.grow(-3.0), Color(1, 1, 1, 0.04))
		c.draw_string(font, r.position + Vector2(5, 14), str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.65, 0.72, 0.82, 0.6))
		if first + i >= list.size():
			continue
		var e: Dictionary = list[first + i]
		var genes: Array = e.get("genes", [])
		var c1: Color = COL.get(genes[0], Color.WHITE) if genes.size() > 0 else Color.WHITE
		var c2: Color = COL.get(genes[1], c1) if genes.size() > 1 else c1
		var glow := 1.0 if e["kind"] == "brews" else (0.6 if (e["kind"] == "item" and str(e["id"]) in ["Meteor Shard", "Meteor Battery", "Speed Potion", "Signal Flare"]) else 0.0)
		draw_icon(c, icon_key(e), r.grow(-10.0), c1, c2, glow * (0.75 + 0.25 * sin(Time.get_ticks_msec() * 0.005)))
		if int(e["count"]) > 1:
			var n := str(e["count"])
			var nw := font.get_string_size(n, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			c.draw_string(font, r.end - Vector2(nw + 5, 6) + Vector2(1, 1), n, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, out)
			c.draw_string(font, r.end - Vector2(nw + 5, 6), n, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.95, 0.84))
	# selected item label + keys
	var label := "EMPTY SLOT"
	var sub := ""
	if sel < list.size():
		var e: Dictionary = list[sel]
		label = str(e["name"]).to_upper()
		var genes: Array = e.get("genes", [])
		if e["kind"] == "brews":
			var parts: Array = []
			for g in genes:
				parts.append("%s x%s" % [g, str(e["data"][g])])
			sub = "  ".join(parts)
		elif not genes.is_empty():
			sub = "  ".join(genes)
		else:
			sub = str(e["tag"])
	var lw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	c.draw_string(font, Vector2(vs.x * 0.5 - lw * 0.5 + 2, y0 - 14), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, out)
	c.draw_string(font, Vector2(vs.x * 0.5 - lw * 0.5, y0 - 16), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1.0, 0.95, 0.84))
	if sub != "":
		c.draw_string(font, Vector2(x0, y0 + slot + 20), sub, HORIZONTAL_ALIGNMENT_CENTER, w, 11, Color(0.65, 0.72, 0.82, 0.85))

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
	if m.is_constructing or not m.is_powered:
		return
	var id := m.get_instance_id()
	if not _benches.has(id):
		var b := Bench.new()
		b.kind = "workshop" if m.module_name == "Workshop" else "lab"
		_benches[id] = b
	open_menu(_benches[id])

# ================================================================ backpack (kept overnight)
const PACK_SLOTS := 12
var pack: Array = []   ## [{kind, id, data, genes, name, n}]

func _pack_add(e: Dictionary, n: int) -> void:
	for q in pack:
		if _same(q, e):
			q["n"] = int(q["n"]) + n
			return
	var data: Variant = e.get("data")
	var genes: Array = brew_genes(data) if data is Dictionary else (data if data is Array else [])
	var nm := str(e.get("name", ""))
	if nm == "":
		var it := ShopCatalog.by_id(str(e.get("id", "")))
		nm = it.name if it != null else plant_name(genes)
	pack.append({"kind": e["kind"], "id": str(e.get("id", "")), "data": data, "genes": genes, "name": nm, "n": n})

func stow(i: int) -> void:
	var list := entries()
	if i < 0 or i >= list.size():
		return
	var e: Dictionary = list[i]
	var room := pack.size() < PACK_SLOTS or pack.any(func(q): return _same(q, e))
	if not room:
		_say("BACKPACK FULL", "", "warn")
		return
	var n := int(e["count"])
	for k in n:
		_take(e)
	_pack_add(e, n)
	SaveManager.request_checkpoint("kit")

func unstow(j: int) -> void:
	if j < 0 or j >= pack.size():
		return
	var q: Dictionary = pack[j]
	var on_belt := entries().any(func(e): return _same(e, q))
	if not on_belt and not has_free_slot():
		_say("BELT FULL", "", "warn")
		return
	for k in int(q["n"]):
		_put(q)
	pack.remove_at(j)
	SaveManager.request_checkpoint("kit")

var _inv: Control = null

func open_inventory() -> void:
	if is_instance_valid(_inv) or is_instance_valid(_menu):
		return
	var layer := CanvasLayer.new()
	layer.layer = 150
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().current_scene.add_child(layer)
	var m := InventoryMenu.new()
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
	book.custom_title = ["WORKSHOP MANUAL", "GARDEN LOG", "ITEM CATALOGUE", "LAB MANUAL"][which]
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
		0:
			out.append(_page("The Workbench", "Two things on the bench, {field_brew} to craft. Every craft frees a slot in the kit.\n\nNothing is free out here. Whatever I make comes out of TOMORROW's rover allowance, a few dozen kilos at a time.\n\nI only write a recipe down once I've actually made it. Unknown ones show as ???."))
			var known_r := known("recipe")
			var t := ""
			var keys: Array = RECIPES.keys()
			keys.sort()
			for k in keys:
				var r: Array = RECIPES[k]
				if known_r.has(k):
					t += "%s\n  = %s x%d   (-%d KG)\n" % [k.replace("+", " + "), r[0], r[1], int(r[2])]
				else:
					t += "%s + ???\n  = ???\n" % k.split("+")[0]
			out.append(_page("Recipes", t))
			out.append(_page("Seeds On The Bench", "SEED + SEED = a spliced seed: one gene from each parent, sometimes a third. 50 KG.\n\nPOD + REGOLITH = a seed of that exact plant, so a strain I love never has to die out. 20 KG."))
			out.append(_page("The Cauldron", "Two to four ingredients, at least one pod or brew. {field_brew} to boil.\n\nEach gene's count decides its strength: once x1, twice x1.5, three times x2, four times x2.5.\nWARM eats CHILL, SWIFT eats DROWSY, MEND eats BITTER.\n\nADDITIVES\nWater Flask: lasts 50% longer.\nMeteor Shard: +0.5 to everything. Sometimes it goes VOLATILE.\nIce Shard: calms a VOLATILE mix.\nRegolith: filters out the bad genes, but weakens the rest.\n\nPutting a brew back in the pot counts double for its strong genes. Brews in brews."))
		1:
			out.append(_page("The Plots", "With the HOE selected (Sticks + Iron at the workshop), {interact} digs a dirt pile wherever I'm facing outside. Plant a seed in it, water it, and it's ripe by sunset.\n\nSeeds sometimes turn up in salvage after storms and quakes. The rover sells packs."))
			var g := ""
			for k in GOOD + BAD + ["VOLATILE"]:
				g += "%s: %s\n" % [k, INFO[k]]
			out.append(_page("Genes", g + "\nThe leaf colour shows the first two genes. Raw pods give good genes at half strength and bad genes at full. Brew them instead."))
			var s := known("strain")
			out.append(_page("Strains Grown", ("\n".join(s) if not s.is_empty() else "Nothing harvested yet.") + "\n\n%d strains so far." % s.size()))
		3:
			var t := "Two to four ingredients, at least one pod or brew.\n\nEach gene's count decides its strength: once x1, twice x1.5, three times x2, four times x2.5. WARM eats CHILL, SWIFT eats DROWSY, MEND eats BITTER.\n\nPutting a brew back in counts double for its strong genes."
			out.append(_page("The Chemistry Lab", t))
			var a := ""
			for k in BREW_ADD:
				a += "%s: %s\n" % [k, BREW_ADD[k]]
			out.append(_page("Additives", a + "\nBrine, Sulfur, Salt and Lichen come from the plain outside. The farther out, the richer."))
			var b := known("brew")
			out.append(_page("Brews Made", ("\n".join(b) if not b.is_empty() else "Nothing brewed yet.")))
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
			GameAudio.sfx("ui_select", -8.0)
			Field._say("PICKED UP " + (("SEED: " + Field.plant_name(genes)) if not genes.is_empty() else id).to_upper(), "", "good")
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
		var dd: float = center().distance_to(p.global_position) if p != null and "is_outside" in p and p.is_outside else INF
		_near = dd <= Field.REACH and Field.claim(self, dd)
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

	## Ant-hill dirt pile. Hard ground = a low, pale, cracked hump. Tilled = a tall crumbly cone with a hole on
	## top. Wet = darker with a damp sheen. Lit from the top-left like the rest of the art.
	func _crumb(x: int, y: int) -> float:
		return fposmod(sin(float(x * 31 + y * 17 + index * 7)) * 43758.5453, 1.0)

	func _mound(pl: Dictionary) -> void:
		var out := Color(0.047, 0.055, 0.094)
		var soft := int(pl.get("soil", 0)) >= 1
		var wet := bool(pl.get("wet", false))
		var cx := 12.0
		var top_y := 13 if not soft else 8
		var base_y := 16
		var lit := Color(0.72, 0.43, 0.27)
		var mid := Color(0.56, 0.31, 0.19)
		var dk := Color(0.4, 0.2, 0.12)
		if soft:
			lit = Color(0.55, 0.3, 0.19) if not wet else Color(0.4, 0.23, 0.16)
			mid = Color(0.42, 0.22, 0.13) if not wet else Color(0.29, 0.15, 0.1)
			dk = Color(0.3, 0.15, 0.09) if not wet else Color(0.2, 0.1, 0.07)
		_px(cx - 11, base_y + 1, 22, 1, Color(0, 0, 0, 0.25))   # ground shadow
		var rows := base_y - top_y + 1
		for r in rows:
			var y := top_y + r
			var half := roundf(1.5 + float(r) * (9.5 / maxf(1.0, float(rows - 1))))
			_px(cx - half - 1, y, half * 2 + 2, 1, out)   # outline
			for x in range(int(cx - half), int(cx + half)):
				var u := (float(x) - (cx - half)) / maxf(1.0, half * 2.0)
				var c := lit if u < 0.35 else (mid if u < 0.75 else dk)
				var n := _crumb(x, y)
				if n > 0.86:
					c = c.lightened(0.12)
				elif n < 0.12:
					c = c.darkened(0.18)
				_px(x, y, 1, 1, c)
		_px(cx - 2, top_y - 1, 4, 1, out)   # rounded cap
		if soft:
			_px(cx - 1, top_y, 2, 1, Color(0.12, 0.06, 0.04))   # the hole on top
			for g in [[cx - 7, base_y - 1], [cx + 6, base_y], [cx - 4, base_y + 1], [cx + 9, base_y - 1]]:
				_px(g[0], g[1], 1, 1, lit)   # loose crumbs at the foot
		else:
			_px(cx - 4, top_y + 1, 2, 1, dk)   # cracks in the crust
			_px(cx - 3, top_y + 2, 1, 1, dk)
			_px(cx + 3, top_y + 2, 2, 1, dk)
		if wet:
			var gl := 0.3 + 0.2 * sin(_t * 2.0 + index)
			_px(cx - 4, top_y + 3, 2, 1, Color(0.6, 0.8, 1.0, gl))
			_px(cx + 2, top_y + 5, 2, 1, Color(0.6, 0.8, 1.0, gl * 0.8))

	func _leaf(x: float, y: float, dir: int, c: Color) -> void:
		var o := Color(0.047, 0.055, 0.094)
		_px(x + (0 if dir > 0 else -3), y, 3, 2, o)
		_px(x + (0 if dir > 0 else -2), y, 2, 1, c)
		_px(x + (1 if dir > 0 else -3), y + 1, 2, 1, c.darkened(0.25))

	func _draw() -> void:
		var pl: Dictionary = Field.plots[index]
		_mound(pl)
		var genes: Array = pl["genes"]
		var out := Color(0.047, 0.055, 0.094)
		if not genes.is_empty():
			var st := int(pl["stage"])
			var c0: Color = Field.COL.get(genes[0], Color.GREEN)
			var c1: Color = Field.COL.get(genes[1] if genes.size() > 1 else genes[0], c0)
			var leaf := Color(0.32, 0.62, 0.3).lerp(c0, 0.2)
			var stem := Color(0.25, 0.5, 0.22)
			if not bool(pl.get("wet", false)) and st < 3:
				leaf = leaf.lerp(Color(0.55, 0.5, 0.3), 0.45)   # thirsty: yellowed
			if bool(pl.get("mut", false)):
				var gk := 0.6 + 0.4 * sin(_t * 3.0 + index)
				for gi in 3:
					draw_circle(Vector2(48, 24), 18.0 + gi * 10.0, Color(c0.r, c0.g, c0.b, 0.09 * gk / (gi + 1)))
				c0 = c0.lightened(0.3 * gk)
				c1 = c1.lightened(0.3 * gk)
			var sway := roundf(sin(_t * 1.6 + index) * 0.6)
			var bx := 11.5
			var base := 8.0
			if st == 0:
				_px(bx - 1, base - 1, 4, 2, out)
				_px(bx, base - 1, 2, 1, Color(0.75, 0.6, 0.4))   # seed in the dirt
				_px(bx + 1, base - 2, 1, 1, leaf)                # tiny sprout
			else:
				var h := 2.0 + st * 3.0
				_px(bx - 0.5, base - h, 2, h, out)
				_px(bx, base - h, 1, h, stem)
				_leaf(bx + 1 + sway, base - 2, 1, leaf)
				_leaf(bx + sway, base - 3, -1, leaf)
				if st >= 2:
					_leaf(bx + 1 + sway, base - h + 2, 1, leaf.lightened(0.1))
					_leaf(bx + sway, base - h + 3, -1, leaf.lightened(0.1))
					_px(bx + 2 + sway, base - h + 4, 1, 1, c1)   # bud
				if st >= 3:
					var bob := roundf(sin(_t * 3.0 + index) * 0.5)
					var tip := base - h - 3 + bob
					# fruit pod: outlined, two-tone, with a highlight
					_px(bx - 2 + sway, tip - 1, 5, 5, out)
					_px(bx - 1 + sway, tip, 3, 3, c0)
					_px(bx + sway, tip + 2, 2, 1, c1)
					_px(bx - 1 + sway, tip, 1, 1, Color(1, 1, 1, 0.75))
					if genes.size() > 2:
						_px(bx + 3 + sway, tip + 2, 3, 3, out)
						_px(bx + 3.5 + sway, tip + 2.5, 2, 2, Field.COL.get(genes[2], c1))
					if genes.has("VOLATILE") and fmod(_t, 0.6) < 0.3:
						_px(bx - 2 + sway, tip - 2, 6, 1, Color(1.0, 0.4, 0.2, 0.8))
			# growth pips + progress
			var need := Field._need(pl)
			for sI in 3:
				_px(18 + sI * 2, 17, 1, 1, c0 if sI < st else Color(0.2, 0.1, 0.08))
			if st < 3 and need > 0.0:
				_px(1, 17, 6.0 * clampf(float(pl["grow"]) / need, 0.0, 1.0), 0.5, Color(0.55, 1.0, 0.6, 0.7))
		if int(pl.get("cover", 0)) > 0:   # glass cloche
			var gc := Color(0.75, 0.9, 1.0, 0.22)
			_px(4, -4, 16, 14, gc)
			_px(6, -6, 12, 2, gc)
			_px(4, -4, 1, 14, Color(0.85, 0.95, 1.0, 0.6))
			_px(19, -4, 1, 14, Color(0.85, 0.95, 1.0, 0.6))
			_px(6, -6, 12, 1, Color(0.85, 0.95, 1.0, 0.6))
			_px(7, -3, 1, 4, Color(1, 1, 1, 0.7))
			if int(pl["cover"]) < 2:
				_px(15, -2, 2, 1, Color(0.2, 0.25, 0.3, 0.8))   # dent
		if _near:
			var txt := ""
			var key := InputSupport.label("interact")
			if int(pl.get("soil", 0)) < 1:
				txt = ("%s  TILL" % key) if Field.can_till() else "HARD GROUND - NEEDS A HOE"
			elif genes.is_empty():
				txt = ("%s  PLANT SEED" % key) if not Field.store["seeds"].is_empty() else "NO SEEDS - FIND SOME OUTSIDE"
				if not bool(pl.get("wet", false)):
					txt += "  (DRY)"
			elif int(pl["stage"]) >= 3:
				txt = "%s RIPE  %s HARVEST" % [Field.plant_name(genes).to_upper(), key]
			elif not bool(pl.get("wet", false)):
				txt = "%s  THIRSTY  %s WATER" % [Field.plant_name(genes).to_upper(), key]
			else:
				txt = "%s  %d/3  %s" % [Field.plant_name(genes).to_upper(), int(pl["stage"]), " ".join(genes)]
			PixelKit.plate(self, Vector2(SIZE.x * 0.5, -40.0), txt, Color(0.55, 1.0, 0.7), 12)
