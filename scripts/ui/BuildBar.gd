extends KitMenu
class_name BuildBar
## The strip that slides up above the hotbar while the hammer is out: every machine you're carrying, the one
## you're placing, and the keys. The player (scripts/entities/Player.gd) owns all the rules; this only draws.

const SLOT := 56.0
const GAP := 6.0
const H := 138.0
const BOTTOM := 104.0        ## clears the hotbar panel

var p: Node2D
var open := 0.0              ## 0 = tucked away, 1 = up
var _pop := 0.0
var _last := -1

func _ready() -> void:
	_setup_kit()
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _process(d: float) -> void:
	var on: bool = is_instance_valid(p) and p.is_build_mode
	open = move_toward(open, 1.0 if on else 0.0, d * 6.0)
	visible = open > 0.0
	if not visible:
		return
	if p.selected_module_index != _last:
		_last = p.selected_module_index
		_pop = 1.0
	_pop = move_toward(_pop, 0.0, d * 6.0)
	queue_redraw()

## How far the hotbar's own labels have to move up to stay clear of this.
func lift() -> float:
	return (H + 4.0) * open

func _draw() -> void:
	if not is_instance_valid(p):
		return
	var list: Array = p.build_options
	var tearing: bool = is_instance_valid(p.tear_target)
	var w := maxf(470.0, list.size() * (SLOT + GAP) - GAP + 48.0)
	var e := 1.0 - pow(1.0 - open, 3.0)
	var o := Vector2(roundf((size.x - w) * 0.5), size.y - BOTTOM - H + (1.0 - e) * 60.0)
	modulate.a = e
	box("panel", Rect2(o, Vector2(w, H)))
	var title := "NOTHING TO PUT UP"
	var note := "Aim at a machine to take it down"
	var col := DIM
	var note_col := DIM
	if tearing:
		title = "TAKE DOWN " + p.machine_title(p.tear_target.module_name).to_upper()
		note = "you get it back"
		col = RED
	elif p.selected_module_index < list.size():
		var it := ShopCatalog.by_id(list[p.selected_module_index]["id"])
		title = it.name.to_upper()
		col = GOLD
		note = "Uses %s kW" % it.value_text() if it.effect_type == "machine" and it.effect_value > 0.0 else ("+%s kW" % it.value_text() if it.effect_type == "power_source" else "Needs no power")
		if not p.can_place:
			note = "Can't go here"
			note_col = RED
	text(o + Vector2(24, 32), title, 18, col, w - 230)
	text(o + Vector2(w - 204, 32), note, 14, note_col, 180, HORIZONTAL_ALIGNMENT_RIGHT)
	var x := o.x + roundf((w - (list.size() * (SLOT + GAP) - GAP)) * 0.5)
	for i in list.size():
		var id: String = list[i]["id"]
		var on: bool = i == p.selected_module_index and not tearing
		var r := Rect2(x + i * (SLOT + GAP), o.y + 42, SLOT, SLOT)
		slot(r.grow(_pop * 3.0) if on else r, {"kind": "item", "id": id}, maxi(1, GameManager.get_item_count(id)), "", i, on, 0.4 if tearing else 1.0)
	var key := InputSupport.label("interact")
	var keys := "HOLD %s  TAKE DOWN" % key if tearing else ("%s  PLACE" % key if not list.is_empty() else "")
	if list.size() > 1 and not tearing:
		keys += "      %s  NEXT" % InputSupport.label("cycle_module")
	keys += "      %s  PUT AWAY" % InputSupport.label("field_use")
	text(o + Vector2(20, H - 18), keys.strip_edges().to_upper(), 13, CREAM, w - 40, HORIZONTAL_ALIGNMENT_CENTER)
