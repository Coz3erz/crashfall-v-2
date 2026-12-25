extends Resource
class_name ShopItem
## One entry on the rover's cargo list. To add an item, drop a new .tres using this
## script into res://data/shop_items/ - the shop, build menu, saves and encyclopedia
## all pick it up. No shop code changes needed.

## Stable key used by saves and machines (module_name). Never rename after release.
@export var id: String = ""
@export var name: String = ""
## Plain-language summary. "{value}" becomes effect_value; input tags like {use_medkit} work too.
@export_multiline var description: String = ""
## Rover weight in kg.
@export var cost: float = 100.0
## Per-request cap. 0 = no limit.
@export var max_limit: int = 0
## machine: placed module that draws effect_value kW.
## power_source: placed module that feeds the reactor effect_value kW.
## heal: carried consumable that restores effect_value health.
## carry: goes to the Field Kit hotbar ([Q] cycle, [F] use) - see autoloads/Field.gd.
## splitter: placed power junction (Solar Splitter).
@export_enum("machine", "power_source", "heal", "none", "carry", "splitter") var effect_type: String = "machine"
@export var effect_value: float = 0.0

@export_group("Rotation")
## Core items are on the sheet every single day. Everything else rotates (see GameManager.roll_offer).
@export var core: bool = false
## POWER, TOOL, VITAL, BREW or GARDEN. Purely presentational + used for rotation variety.
@export_enum("POWER", "TOOL", "VITAL", "BREW", "GARDEN") var category: String = "TOOL"
## 0 common, 1 uncommon, 2 rare. Rare items get rarer the deeper an endless run goes.
@export_range(0, 2) var rarity: int = 0
## False = never sold: only gathered outside or crafted (still gets a Field Kit slot + journal page).
@export var in_shop: bool = true
## First day the item can show up in rotation.
@export var unlock_day: int = 1

@export_group("Presentation")
## Scene placed in build mode. Empty = carried item.
@export_file("*.tscn") var scene_path: String = ""
## Unused (kept so older .tres files still load).
@export_multiline var fact: String = ""
@export var sort_order: int = 0
## Small doodle beside the row. Same shape format as Diagram.draw.
@export var icon: Array = []
## Bigger sketch on the item card / encyclopedia page.
@export var diagram: Array = []

func is_placeable() -> bool:
	return scene_path != ""

func value_text() -> String:
	return str(int(effect_value)) if is_equal_approx(effect_value, roundf(effect_value)) else "%.1f" % effect_value

func describe() -> String:
	var text := description.replace("{value}", value_text())
	# Looked up at runtime so this resource stays plain data (loadable without autoloads).
	var tree := Engine.get_main_loop() as SceneTree
	var isup: Node = tree.root.get_node_or_null("InputSupport") if tree != null else null
	return isup.call("expand", text) if isup != null else text

func stat_line() -> String:
	var parts: Array[String] = ["%d KG" % int(cost)]
	match effect_type:
		"machine":
			parts.append("USES %s KW" % value_text() if effect_value > 0.0 else "NEEDS NO POWER")
		"power_source":
			parts.append("+%s KW" % value_text())
		"heal":
			parts.append("+%s HEALTH" % value_text())
		"splitter":
			parts.append("2 x INPUT KW")
		"carry":
			parts.append(category)
	if max_limit > 0:
		parts.append("MAX %d" % max_limit)
	if not core:
		parts.append(["COMMON", "UNCOMMON", "RARE"][clampi(rarity, 0, 2)])
	return "   ".join(parts)
