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
@export_enum("machine", "power_source", "heal", "none") var effect_type: String = "machine"
@export var effect_value: float = 0.0

@export_group("Presentation")
## Scene placed in build mode. Empty = carried item.
@export_file("*.tscn") var scene_path: String = ""
## "Why it matters" note on the item card and encyclopedia page.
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
			parts.append("USES %s KW" % value_text())
		"power_source":
			parts.append("+%s KW" % value_text())
		"heal":
			parts.append("+%s HEALTH" % value_text())
	if max_limit > 0:
		parts.append("MAX %d" % max_limit)
	return "   ".join(parts)
