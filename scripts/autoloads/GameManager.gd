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

func _init() -> void:
	for it in ShopCatalog.items():
		inventory[it.id] = 0
		pending_delivery[it.id] = 0

# ---------------------------------------------------------------- shop rules (no UI here)
func can_add(item_id: String) -> bool:
	var it := ShopCatalog.by_id(item_id)
	return it != null and not at_max(item_id) and mass_budget >= it.cost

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
	return 2400.0 + 600.0 * float(mini(day, RESOURCE_CAP_DAY) - 1)

func begin_day() -> void:
	equipped_loadout = {}
	for k in inventory.keys():
		inventory[k] = 0
	for k in pending_delivery.keys():
		pending_delivery[k] = 0
	mass_budget = budget_for_day(current_sol)
	current_phase = Phase.BUILD
	BaseManager.reset_for_day(current_sol)

func advance_day() -> void:
	current_sol += 1
	begin_day()

## Same-day retry. Seeds still-owned equipped gear exactly once (replaces, never adds).
func restart_day(loadout: Dictionary = {}) -> void:
	begin_day()
	for k in loadout.keys():
		if inventory.has(k):
			inventory[k] = mini(maxi(0, int(loadout[k])), max_for(k))
			if inventory[k] > 0:
				equipped_loadout[k] = inventory[k]

## Rebuild run state from a validated snapshot (phase is decided by the game scene).
func apply_snapshot(snap: RunSnapshot) -> void:
	current_sol = clampi(snap.day, 1, total_days)
	begin_day()
	for k in inventory.keys():
		inventory[k] = int(snap.inventory.get(k, 0))
		pending_delivery[k] = int(snap.pending_delivery.get(k, 0))
	for k in snap.equipped_loadout.keys():
		if inventory.has(k):
			equipped_loadout[k] = int(snap.equipped_loadout[k])
	mass_budget = clampf(snap.mass_remaining, 0.0, budget_for_day(current_sol))

func restart_all() -> void:
	current_sol = 1
	begin_day()
