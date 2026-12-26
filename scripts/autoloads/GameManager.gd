# CHANGELOG (2026-11-16): 7 days; mass budget stops growing after day 5; per-request item limits (Solar Panel 2, Med Kit 5); Comms warning text now 8s.
extends Node

enum Phase { INTRO, BUILD, ROVER, SURVIVE, DEBRIEF }
var current_phase: Phase = Phase.BUILD
var current_sol: int = 1
var mass_budget: float = 2400.0
var total_days: int = 7
var day_length: float = 240.0

## The mass budget grows by 600 kg per day up to this day, then stays flat.
const RESOURCE_CAP_DAY := 5

signal day_failed(reason: String)

## Keys come from ShopCatalog (data/shop_items/*.tres); see _init.
var inventory: Dictionary = {}
var pending_delivery: Dictionary = {}

## Owned gear carried into a same-day retry (seeded free; cannot be refunded in the shop).
## Cleared on a new day / new run. See SaveManager.
var equipped_loadout: Dictionary = {}

# ---------------------------------------------------------------- endless / rotation
## Endless Mode: a separate run with its own save, no rescue and rising difficulty (see BaseManager.apply_day).
var endless := false
## Per-run seed so a same-day retry sees the same morning offer (no reroll-by-dying).
var run_seed: int = 0
var rerolls: int = 0
## Item ids on today's supply sheet (core items + rotating slots).
var offer: Array[String] = []
## Today's Mars Forecast conditions (endless only). Keys of FORECASTS.
var forecast: Array[String] = []
const REROLL_BASE := 150.0
const REROLL_STEP := 100.0
const FORECASTS := {
	"DUST SEASON": "Storms are far more likely today.",
	"COLD SNAP": "Warmth drains 40% faster.",
	"THIN AIR": "Oxygen drains 30% faster.",
	"SOLAR MAX": "Flares likelier, panels +25%.",
	"SUPPLY SHORTAGE": "The rover carries 20% less today.",
	"CALM DAY": "Hazards come 40% less often.",
	"GROWTH SURGE": "Crops grow two stages tonight.",
}
const BEST_PATH := "user://endless.cfg"

## Days past the campaign (0 on the last campaign day and before).
func depth() -> int:
	return maxi(0, current_sol - total_days) if endless else 0

func has_cond(c: String) -> bool:
	return endless and forecast.has(c)

func forecast_text() -> String:
	if forecast.is_empty():
		return ""
	var parts: Array[String] = []
	for c in forecast:
		parts.append("%s: %s" % [c, FORECASTS.get(c, "")])
	return "  ".join(parts)

func _rng(salt: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash([run_seed, current_sol, salt])
	return r

func _roll_forecast() -> void:
	forecast.clear()
	if not endless:
		return
	var r := _rng(-1)
	var keys: Array = FORECASTS.keys()
	var n := 1 + (1 if depth() >= 8 and r.randf() < 0.6 else 0)
	while forecast.size() < n:
		var k: String = keys[r.randi() % keys.size()]
		if not forecast.has(k):
			forecast.append(k)

## Supply sheet sections: 4 ESSENTIALS (core), 4 ROTATING gear, 2 APOTHECARY (brew/garden), 1 SPECIAL ORDER.
var sec_core: Array[String] = []
var sec_rot: Array[String] = []
var sec_brew: Array[String] = []
var special_id := ""
## What was bought on the last rover order; pre-ticked in the next shop (retry or new day).
var last_order: Dictionary = {}

func _weighted(pool: Array, n: int, r: RandomNumberGenerator) -> Array[String]:
	var out: Array[String] = []
	for i in n:
		var total := 0.0
		var w: Array[float] = []
		for it in pool:
			var wt: float = [6.0, 3.0, maxf(0.4, 2.0 - 0.1 * depth())][clampi(it.rarity, 0, 2)]
			if out.has(it.id):
				wt = 0.0
			w.append(wt)
			total += wt
		if total <= 0.0:
			break
		var x := r.randf() * total
		for j in pool.size():
			x -= w[j]
			if x <= 0.0 and w[j] > 0.0:
				out.append(pool[j].id)
				break
	return out

## Campaign: day 1 is just the 4 base items. Each later day adds a couple more to the SAME list
## (no rotating / brewing / special slots, no reroll). Endless keeps the rotating sheet.
const CAMPAIGN_UNLOCKS := {
	2: ["Workshop", "Chest", "Sticks", "Iron Nodule", "Seed Pack"],
	3: ["Comms", "Water Flask"],
	4: ["Lab", "Heat Pack", "Magnetic Cables"],
	5: ["Patch Kit", "O2 Canister"],
	6: ["Hazard Scanner", "Solar Splitter"],
	7: ["Overclock Chip"],
}

func is_new(id: String) -> bool:
	return not endless and current_sol > 1 and (CAMPAIGN_UNLOCKS.get(current_sol, []) as Array).has(id)

func roll_offer() -> void:
	if not endless:
		sec_core.clear()
		sec_rot.clear()
		sec_brew.clear()
		special_id = ""
		for it in ShopCatalog.items():
			if it.in_shop and it.core:
				sec_core.append(it.id)
		for d in CAMPAIGN_UNLOCKS:
			if int(d) <= current_sol:
				for id in CAMPAIGN_UNLOCKS[d]:
					if ShopCatalog.by_id(id) != null and not sec_core.has(id):
						sec_core.append(id)
		if TestMode.all_shop:
			for it in ShopCatalog.items():
				if it.in_shop and not sec_core.has(it.id):
					sec_core.append(it.id)
		_rebuild_offer()
		return
	var r := _rng(rerolls)
	sec_core.clear()
	var rot_pool: Array = []
	var brew_pool: Array = []
	for it in ShopCatalog.items():
		if not it.in_shop:
			continue
		if it.core:
			sec_core.append(it.id)
		elif it.unlock_day <= current_sol:
			if it.category == "BREW" or it.category == "GARDEN":
				brew_pool.append(it)
			else:
				rot_pool.append(it)
	sec_rot = _weighted(rot_pool, 4 if depth() < 12 else 3, r)
	sec_brew = _weighted(brew_pool, 2, r)
	for k in inventory.keys():   # anything already paid for stays listed so it can be removed
		var ki := ShopCatalog.by_id(k)
		if ki != null and ki.in_shop and refundable(k) > 0 and not natural(k) and k != special_id:
			(sec_brew if (ki.category == "BREW" or ki.category == "GARDEN") else sec_rot).append(k)
	if special_id == "" or natural(special_id):
		special_id = ""
		for it in ShopCatalog.items():
			if it.in_shop and not it.core and not natural(it.id):
				special_id = it.id
				break
	_rebuild_offer()

func _rebuild_offer() -> void:
	offer.clear()
	offer.append_array(sec_core)
	offer.append_array(sec_rot)
	offer.append_array(sec_brew)
	if special_id != "":
		offer.append(special_id)

## Listed in a regular section (not only as the special order).
func natural(id: String) -> bool:
	return sec_core.has(id) or sec_rot.has(id) or sec_brew.has(id)

## SPECIAL ORDER: any rover item, one unit, cycled on the sheet.
func cycle_special(dir: int) -> void:
	if not endless:
		return
	var pool: Array[String] = []
	for it in ShopCatalog.items():
		if it.in_shop and not it.core and not natural(it.id):
			pool.append(it.id)
	if pool.is_empty():
		return
	if special_id != "":
		while try_remove(special_id):
			pass
	special_id = pool[posmod(pool.find(special_id) + dir, pool.size())]
	_rebuild_offer()

## Re-tick the last rover order (same run): after a death, and on a new morning.
func prefill_order() -> void:
	for k in inventory.keys():
		if refundable(k) > 0:
			return   # an order is already on the sheet (resumed save)
	for k in last_order.keys():
		if endless and not offer.has(k):
			var it := ShopCatalog.by_id(k)
			if it != null and it.in_shop and not it.core:
				special_id = k
				_rebuild_offer()
		while offer.has(k) and refundable(k) < int(last_order[k]) and try_add(k):
			pass

func offer_items() -> Array[ShopItem]:
	var out: Array[ShopItem] = []
	for id in offer:
		var it := ShopCatalog.by_id(id)
		if it != null:
			out.append(it)
	return out

func reroll_cost() -> float:
	return REROLL_BASE + REROLL_STEP * rerolls

## Spend rover weight to redraw the rotating slots. Refunds rotating items in the cart first.
func try_reroll() -> bool:
	for it in ShopCatalog.items():
		if not it.core:
			while try_remove(it.id):
				pass
	if mass_budget < reroll_cost():
		return false
	mass_budget -= reroll_cost()
	rerolls += 1
	roll_offer()
	return true

func run_state() -> Dictionary:
	return {"endless": endless, "seed": run_seed, "rerolls": rerolls, "last_order": last_order.duplicate(), "special": special_id}

func apply_run_state(d: Variant) -> void:
	if not (d is Dictionary):
		return
	endless = bool(d.get("endless", false))
	run_seed = int(d.get("seed", run_seed))
	rerolls = maxi(0, int(d.get("rerolls", 0)))
	last_order = d.get("last_order", {}) if d.get("last_order") is Dictionary else {}
	special_id = str(d.get("special", ""))
	_roll_forecast()
	roll_offer()

## Endless unlocks once the campaign has been beaten (rescue reached) on this machine.
static func endless_unlocked() -> bool:
	var cf := ConfigFile.new()
	return cf.load(BEST_PATH) == OK and bool(cf.get_value("endless", "unlocked", false))

static func unlock_endless() -> void:
	var cf := ConfigFile.new()
	cf.load(BEST_PATH)
	cf.set_value("endless", "unlocked", true)
	cf.save(BEST_PATH)

## Day number shown to the player: endless restarts the count at 1.
func shown_day(day: int = -1) -> int:
	var d := current_sol if day < 0 else day
	return maxi(1, d - total_days) if endless else d

static func best_endless() -> int:
	var cf := ConfigFile.new()
	return int(cf.get_value("endless", "best", 0)) if cf.load(BEST_PATH) == OK else 0

func record_endless(day: int) -> void:
	if TestMode.active or day <= best_endless():
		return
	var cf := ConfigFile.new()
	cf.load(BEST_PATH)
	cf.set_value("endless", "best", day)
	cf.save(BEST_PATH)

func _init() -> void:
	for it in ShopCatalog.items():
		inventory[it.id] = 0
		pending_delivery[it.id] = 0

# ---------------------------------------------------------------- shop rules (no UI here)
func can_add(item_id: String) -> bool:
	return why_not(item_id) == ""

## Why one more can't go on the rover, in the words the shop shows. "" = it can.
func why_not(item_id: String) -> String:
	var it := ShopCatalog.by_id(item_id)
	if it == null or not it.in_shop:
		return "NOT FOR SALE"
	if at_max(item_id):
		return "ONLY %d PER ORDER" % max_for(item_id)
	if mass_budget < it.cost:
		return "TOO HEAVY"
	return ""

## Put one on the rover. False when over weight, at the limit, or unknown.
func try_add(item_id: String) -> bool:
	if not can_add(item_id):
		return false
	mass_budget -= ShopCatalog.by_id(item_id).cost
	add_to_inventory(item_id)
	return true

## Take one off the rover. Seeded loadout units are never refunded.
func try_remove(item_id: String) -> bool:
	var it := ShopCatalog.by_id(item_id)
	if it == null or refundable(item_id) <= 0 or not remove_from_inventory(item_id):
		return false
	mass_budget += it.cost
	return true

func clear_order() -> void:
	for it in ShopCatalog.items():
		while try_remove(it.id):
			pass

func load_used() -> float:
	return budget_for_day(current_sol) - mass_budget

func add_to_inventory(item_id: String) -> void:
	inventory[item_id] = inventory.get(item_id, 0) + 1

func remove_from_inventory(item_id: String) -> bool:
	if TestMode.infinite_on() and ShopCatalog.by_id(item_id) != null:
		return true
	if inventory.get(item_id, 0) > 0:
		inventory[item_id] -= 1
		return true
	return false

func get_item_count(item_id: String) -> int:
	if TestMode.infinite_on() and ShopCatalog.by_id(item_id) != null:
		return TestMode.PLENTY
	return inventory.get(item_id, 0)

## Per-request purchase limit for an item (999 = effectively unlimited).
func max_for(item_id: String) -> int:
	var it := ShopCatalog.by_id(item_id)
	var m := it.max_limit if it != null and it.max_limit > 0 else 999
	if item_id == special_id and not natural(item_id) and current_phase == Phase.BUILD:
		m = 1   # special order: one unit
	return m

func at_max(item_id: String) -> bool:
	return refundable(item_id) >= max_for(item_id)   # things you already own don't count against the order

## How many of an item the shop may refund (seeded loadout units were never paid for).
func refundable(item_id: String) -> int:
	return maxi(0, get_item_count(item_id) - int(equipped_loadout.get(item_id, 0)))

## The cargo order ships in the crate; equipped loadout stays on the player.
func stage_for_rover_drop() -> bool:
	last_order = {}
	for k in inventory.keys():
		if refundable(k) > 0:
			last_order[k] = refundable(k)
	var has_any := false
	for k in inventory.keys():
		var keep: int = mini(int(inventory[k]), int(equipped_loadout.get(k, 0)))
		var count: int = int(inventory[k]) - keep
		pending_delivery[k] = count
		if count > 0:
			has_any = true
		inventory[k] = keep
	return has_any

## Gear the player still owns and carries (not placed machines, not uncollected cargo).
func owned_loadout() -> Dictionary:
	var out := {}
	for k in inventory.keys():
		if int(inventory[k]) > 0:
			out[k] = int(inventory[k])
	return out

func deliver_pending_supplies() -> void:
	var journal := get_node_or_null("/root/Journal")
	for k in pending_delivery.keys():
		if journal != null and int(pending_delivery[k]) > 0:
			journal.trigger("item:" + str(k))
		get_node("/root/Field").receive(str(k), int(pending_delivery[k]))
		pending_delivery[k] = 0

func budget_for_day(day: int) -> float:
	var b := 2400.0 + 600.0 * float(mini(day, RESOURCE_CAP_DAY) - 1)
	if day == current_sol and has_cond("SUPPLY SHORTAGE"):
		b *= 0.8
	var f := get_node_or_null("/root/Field")
	if day == current_sol and f != null:
		b = maxf(600.0, b - f.owed_today)   # yesterday's crafting came out of today's rover
	return b

func begin_day() -> void:
	equipped_loadout = {}
	for k in inventory.keys():
		inventory[k] = 0
	for k in pending_delivery.keys():
		pending_delivery[k] = 0
	_give_hammer()
	rerolls = 0
	special_id = ""
	_roll_forecast()
	mass_budget = budget_for_day(current_sol)
	var f := get_node_or_null("/root/Field")
	if f != null:
		f.restore_kit()   # gathered/crafted gear carried over from yesterday
	roll_offer()
	current_phase = Phase.BUILD
	BaseManager.reset_for_day(current_sol)

## The hammer is part of you: never bought, dropped, stolen or lost.
func _give_hammer() -> void:
	inventory["Hammer"] = 1
	equipped_loadout["Hammer"] = 1

func advance_day() -> void:
	current_sol += 1
	if endless:
		record_endless(current_sol)
	begin_day()

## Same-day retry. Seeds still-owned equipped gear exactly once (replaces, never adds).
func restart_day(loadout: Dictionary = {}) -> void:
	var field := get_node_or_null("/root/Field")
	if field != null:
		field.revert_to_morning()   # crops/kit go back to how they were this morning
	begin_day()
	for k in loadout.keys():
		if inventory.has(k):
			inventory[k] = maxi(0, int(loadout[k]))
			if inventory[k] > 0:
				equipped_loadout[k] = inventory[k]
	_give_hammer()

## Rebuild run state from a validated snapshot (phase is decided by the game scene).
func apply_snapshot(snap: RunSnapshot) -> void:
	var ext: Dictionary = snap.extensions
	var rs: Variant = ext.get("run", {})
	endless = rs is Dictionary and bool(rs.get("endless", false))
	current_sol = clampi(snap.day, 1, 9999 if endless else total_days)
	begin_day()
	apply_run_state(rs)
	var field := get_node_or_null("/root/Field")
	if field != null:
		field.load_state(ext.get("field", {}))
	for k in inventory.keys():
		inventory[k] = int(snap.inventory.get(k, 0))
		pending_delivery[k] = int(snap.pending_delivery.get(k, 0))
	for k in snap.equipped_loadout.keys():
		if inventory.has(k):
			equipped_loadout[k] = int(snap.equipped_loadout[k])
	if field != null and snap.inventory.is_empty():
		field.restore_kit()   # a fresh morning: what you kept overnight lives in the field state
	_give_hammer()
	mass_budget = clampf(snap.mass_remaining, 0.0, budget_for_day(current_sol))
	roll_offer()   # include restored cart items on the sheet

func restart_all() -> void:
	last_order = {}
	current_sol = 1
	endless = false
	run_seed = randi()
	begin_day()

## Menu "Endless Mode". Its days are stored after the campaign's (day 1 = total_days + 1); shown_day() translates.
func start_endless(day: int = -1) -> void:
	endless = true
	if run_seed == 0:
		run_seed = randi()
	current_sol = maxi(total_days + 1, day)
	begin_day()
