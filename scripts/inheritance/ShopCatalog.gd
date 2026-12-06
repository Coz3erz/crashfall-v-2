extends RefCounted
class_name ShopCatalog
## Loads every ShopItem in DIR once. Order comes from sort_order, then id.

const DIR := "res://data/shop_items/"

static var _items: Array[ShopItem] = []
static var _loaded := false

static func items() -> Array[ShopItem]:
	if not _loaded:
		_load()
	return _items

static func by_id(id: String) -> ShopItem:
	for it in items():
		if it.id == id:
			return it
	return null

static func first_of(effect_type: String) -> ShopItem:
	for it in items():
		if it.effect_type == effect_type:
			return it
	return null

static func _load() -> void:
	_loaded = true
	_items.clear()
	var seen := {}
	# list_directory resolves exported .remap files, so this also works in builds.
	for f in ResourceLoader.list_directory(DIR):
		if not (f.ends_with(".tres") or f.ends_with(".res")):
			continue
		var r := load(DIR + f)
		if r is ShopItem and (r as ShopItem).id != "" and not seen.has((r as ShopItem).id):
			seen[(r as ShopItem).id] = true
			_items.append(r)
		elif r != null:
			push_warning("ShopCatalog: skipped %s (not a ShopItem, empty id, or duplicate id)" % f)
	_items.sort_custom(func(a: ShopItem, b: ShopItem) -> bool:
		return a.sort_order < b.sort_order if a.sort_order != b.sort_order else a.id < b.id)
