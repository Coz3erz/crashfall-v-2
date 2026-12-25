extends Control
class_name KitMenu
## Shared base for the shop, bench and inventory screens. Everything is laid out on a 1280x720 canvas that is
## scaled to the window, and skinned with the pixel sprites in sprites/ui/kit (made by tools/art/round12.py).

const VIEW := Vector2(1280, 720)
const KIT := "res://sprites/ui/kit/"
const CREAM := Color(0.96, 0.92, 0.82)
const DIM := Color(0.62, 0.66, 0.76)
const GOLD := Color(1.0, 0.8, 0.36)
const RED := Color(1.0, 0.45, 0.38)
const GREEN := Color(0.6, 0.93, 0.55)

static var _boxes := {}
var font: Font
var hits: Array = []          ## [Rect2, action, arg], rebuilt every draw
var mouse := Vector2(-1, -1)  ## in canvas units

func _setup_kit() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	font = GameFont.get_font()

func canvas_scale() -> float:
	return maxf(0.01, minf(size.x / VIEW.x, size.y / VIEW.y))

func canvas_origin() -> Vector2:
	return ((size - VIEW * canvas_scale()) * 0.5).round()

func to_canvas(p: Vector2) -> Vector2:
	return (p - canvas_origin()) / canvas_scale()

func to_screen(r: Rect2) -> Rect2:
	return Rect2(canvas_origin() + r.position * canvas_scale(), r.size * canvas_scale())

func begin() -> void:
	hits.clear()
	draw_set_transform(canvas_origin(), 0.0, Vector2.ONE * canvas_scale())

func hit_at(p: Vector2) -> Array:
	for i in range(hits.size() - 1, -1, -1):
		if (hits[i][0] as Rect2).has_point(p):
			return hits[i]
	return []

static func style(kind: String) -> StyleBoxTexture:
	if not _boxes.has(kind):
		var sb := StyleBoxTexture.new()
		sb.texture = load(KIT + kind + ".png")
		sb.set_texture_margin_all(21 if kind == "panel" else 9)
		_boxes[kind] = sb
	return _boxes[kind]

func box(kind: String, r: Rect2) -> void:
	draw_style_box(style(kind), r)

func width(s: String, fs: int) -> float:
	return font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x

## One line of text; shrinks to fit w. `at` is the baseline start.
func text(at: Vector2, s: String, fs: int, col := CREAM, w := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	while w > 0.0 and fs > 10 and width(s, fs) > w:
		fs -= 1
	draw_string(font, at + Vector2(2, 2), s, align, w, fs, Color(0, 0, 0, 0.55 * col.a))
	draw_string(font, at, s, align, w, fs, col)

func para(r: Rect2, s: String, fs: int, col := CREAM) -> void:
	while fs > 10 and font.get_multiline_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, r.size.x, fs).y > r.size.y:
		fs -= 1
	draw_multiline_string(font, r.position + Vector2(0, font.get_ascent(fs)), s, HORIZONTAL_ALIGNMENT_LEFT, r.size.x, fs, -1, col)

func button(r: Rect2, label: String, fs: int, action: String, enabled := true, lit := false, arg: Variant = 0) -> void:
	var on := enabled and (lit or r.has_point(mouse))
	box("btn_on" if on else ("btn" if enabled else "btn_off"), r)
	text(Vector2(r.position.x + 6, r.get_center().y + font.get_ascent(fs) * 0.4), label, fs, CREAM if enabled else DIM, r.size.x - 12, HORIZONTAL_ALIGNMENT_CENTER)
	hits.append([r, action, arg])

func entry_icon(e: Dictionary, r: Rect2, alpha := 1.0) -> void:
	Field.draw_entry(self, e, r, alpha)

func slot(r: Rect2, e: Dictionary, count: int, action: String, arg: Variant, lit := false, alpha := 1.0) -> void:
	var over := r.has_point(mouse)
	box("slot_on" if lit or (over and not e.is_empty()) else "slot", r)
	if not e.is_empty():
		entry_icon(e, r.grow(-10), alpha)
		if (count > 1 and not TestMode.infinite_on()) or count == 0:
			var s := str(count)
			text(r.end - Vector2(width(s, 14) + 7, 8), s, 14, CREAM if count > 0 else RED)
	hits.append([r, action, arg])
