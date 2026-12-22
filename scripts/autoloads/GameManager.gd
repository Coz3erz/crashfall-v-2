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
## Endless Mode: the run continues past total_days with escalating difficulty (see BaseManager.apply_day).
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
	"SOLAR MAX": "Flares likelier, panels +25%. Mutations x3.",
	"SUPPLY SHORTAGE": "The rover carries 20% less today.",
	"CALM SOL": "Hazards come 40% less often.",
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

## Core items always; the rest rotate. Endless: fewer slots and rarer rares the deeper you go.
func roll_offer() -> void:
	offer.clear()
	var r := _rng(rerolls)
	var pool: Array[ShopItem] = []
	for it in ShopCatalog.items():
		if not it.in_shop:
			continue
		if it.core:
			offer.append(it.id)
		elif it.unlock_day <= current_sol:
			pool.append(it)
	var slots := 7 if not endless else clampi(7 - depth() / 8, 5, 7)   # 7 rotating slots
	if not endless and ShopCatalog.by_id("Comms") != null and not offer.has("Comms"):
		offer.append("Comms")   # the campaign always sells the early-warning radio
		slots -= 1
	for i in slots:
		var total := 0.0
		var w: Array[float] = []
		for it in pool:
			var wt: float = [6.0, 3.0, maxf(0.4, 2.0 - 0.1 * depth())][clampi(it.rarity, 0, 2)]
			if offer.has(it.id):
				wt = 0.0
			w.append(wt)
			total += wt
		if total <= 0.0:
			break
		var x := r.randf() * total
		for j in pool.size():
			x -= w[j]
			if x <= 0.0 and w[j] > 0.0:
				offer.append(pool[j].id)
				break
	# Anything already in the cart stays on the sheet so it can still be removed.
	for k in inventory.keys():
		var ki := ShopCatalog.by_id(k)
		if ki != null and ki.in_shop and refundable(k) > 0 and not offer.has(k):
			offer.append(k)
	var order := {}
	for it in ShopCatalog.items():
		order[it.id] = order.size()
	offer.sort_custom(func(a: String, b: String) -> bool: return order.get(a, 0) < order.get(b, 0))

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
	return {"endless": endless, "seed": run_seed, "rerolls": rerolls}

func apply_run_state(d: Variant) -> void:
	if not (d is Dictionary):
		return
	endless = bool(d.get("endless", false))
	run_seed = int(d.get("seed", run_seed))
	rerolls = maxi(0, int(d.get("rerolls", 0)))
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
	if day <= best_endless():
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
	var it := ShopCatalog.by_id(item_id)
	if it != null and it.effect_type == "carry" and get_item_count(item_id) == 0:
		var f := get_node_or_null("/root/Field")
		if f != null and not f.has_free_slot():
			return false   # the Field Kit only has so many slots
	return it != null and it.in_shop and not at_max(item_id) and mass_budget >= it.cost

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
	if inventory.get(item_id, 0) > 0:
		inventory[item_id] -= 1
		return true
	return false

func get_item_count(item_id: String) -> int:
	return inventory.get(item_id, 0)

## Per-request purchase limit for an item (999 = effectively unlimited).
func max_for(item_id: String) -> int:
	var it := ShopCatalog.by_id(item_id)
	return it.max_limit if it != null and it.max_limit > 0 else 999

func at_max(item_id: String) -> bool:
	return get_item_count(item_id) >= max_for(item_id)

## How many of an item the shop may refund (seeded loadout units were never paid for).
func refundable(item_id: String) -> int:
	return maxi(0, get_item_count(item_id) - int(equipped_loadout.get(item_id, 0)))

## The cargo order ships in the crate; equipped loadout stays on the player.
func stage_for_rover_drop() -> bool:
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
		inventory[k] = inventory.get(k, 0) + pending_delivery[k]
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
	rerolls = 0
	_roll_forecast()
	mass_budget = budget_for_day(current_sol)
	var f := get_node_or_null("/root/Field")
	if f != null:
		f.restore_kit()   # gathered/crafted gear carried over from yesterday
	roll_offer()
	current_phase = Phase.BUILD
	BaseManager.reset_for_day(current_sol)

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
			inventory[k] = mini(maxi(0, int(loadout[k])), max_for(k))
			if inventory[k] > 0:
				equipped_loadout[k] = inventory[k]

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
	mass_budget = clampf(snap.mass_remaining, 0.0, budget_for_day(current_sol))
	roll_offer()   # include restored cart items on the sheet

func restart_all() -> void:
	current_sol = 1
	endless = false
	run_seed = randi()
	begin_day()

## Menu "Endless Mode" (campaign skipped) or the post-rescue continuation.
func start_endless(day: int = -1) -> void:
	endless = true
	if run_seed == 0:
		run_seed = randi()
	current_sol = maxi(total_days + 1, day)
	begin_day()
