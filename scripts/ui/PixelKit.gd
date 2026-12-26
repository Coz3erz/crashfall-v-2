class_name PixelKit
extends RefCounted
## Small shared helpers for world-space pixel art drawn in code (hazards, breaker box, bench).
## Everything snaps to the 4-world-unit art grid used by the modules and the astronaut.

const PX := 4.0
const DIR := "res://sprites/hazards/"

static var _cache: Dictionary = {}

## Cached texture from sprites/hazards/<name>.png (authored by tools/art/hazards.py). Null if missing.
static func tex(name: String) -> Texture2D:
	if not _cache.has(name):
		var p := DIR + name + ".png"
		_cache[name] = load(p) if ResourceLoader.exists(p) else null
	return _cache[name]

## Prompt plate in the supply-crate style: dark hard-edged plate with a coloured top rule.
## `at` is the top-centre of the plate in the canvas item's local space.
static func plate(ci: CanvasItem, at: Vector2, text: String, col: Color, fs: int = 14) -> void:
	var f := GameFont.get_font()
	var w := snappedf(f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + PX * 4.0, PX)
	var x := snappedf(at.x - w * 0.5, PX)
	var y := snappedf(at.y, PX)
	ci.draw_rect(Rect2(x + PX, y + PX, w, 24), Color(0, 0, 0, 0.6))
	ci.draw_rect(Rect2(x, y, w, 24), Color(0.06, 0.04, 0.04, 0.95))
	ci.draw_rect(Rect2(x, y, w, 2), col)
	ci.draw_rect(Rect2(x, y + 22, w, 2), col.darkened(0.5))
	ci.draw_string(f, Vector2(x + PX * 2.0, y + 17), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)

## One art pixel whose centre is near `p`.
static func px(ci: CanvasItem, p: Vector2, col: Color, size: float = PX) -> void:
	ci.draw_rect(Rect2((p - Vector2(size, size) * 0.5).snapped(Vector2(PX, PX)), Vector2(size, size)), col)

## Filled disc built from 4px rows (no smooth edges).
static func disc(ci: CanvasItem, c: Vector2, r: float, col: Color, clip := Rect2()) -> void:
	var cs := c.snapped(Vector2(PX, PX))
	var y := -snappedf(r, PX)
	while y < r:
		var yy := y + PX * 0.5
		var w := snappedf(sqrt(maxf(0.0, r * r - yy * yy)), PX)
		if w > 0.0:
			var row := Rect2(cs.x - w, cs.y + y, w * 2.0, PX)
			if clip.size != Vector2.ZERO:
				row = row.intersection(clip)
			if row.size.x > 0.0 and row.size.y > 0.0:
				ci.draw_rect(row, col)
		y += PX

## Ring of 4px squares. dash > 0 leaves gaps (pairs of squares on, pairs off) that crawl with `phase`.
static func ring(ci: CanvasItem, c: Vector2, r: float, col: Color, phase: float = 0.0, dashed: bool = false, clip := Rect2()) -> void:
	var n := maxi(12, int(TAU * r / PX))
	var seen := {}
	for i in n:
		if dashed and posmod(int(i + phase) >> 1, 2) == 1:
			continue
		var a := TAU * float(i) / float(n)
		var q := (c + Vector2(cos(a), sin(a)) * r - Vector2(PX, PX) * 0.5).snapped(Vector2(PX, PX))
		if seen.has(q) or (clip.size != Vector2.ZERO and not clip.has_point(q)):
			continue
		seen[q] = true
		ci.draw_rect(Rect2(q, Vector2(PX, PX)), col)

## Pixel arrow pointing down with its tip at `tip` (used to guide the player).
static func arrow_down(ci: CanvasItem, tip: Vector2, col: Color) -> void:
	var t := tip.snapped(Vector2(PX, PX))
	for row in 5:
		var w := (row * 2 + 1) * PX
		ci.draw_rect(Rect2(t.x - w * 0.5, t.y - PX * (row + 1), w, PX), col)
	ci.draw_rect(Rect2(t.x - PX * 1.5, t.y - PX * 10.0, PX * 3.0, PX * 5.0), col)
	ci.draw_rect(Rect2(t.x - PX * 4.5, t.y - PX * 5.0, PX, PX), col.darkened(0.6))
	ci.draw_rect(Rect2(t.x + PX * 3.5, t.y - PX * 5.0, PX, PX), col.darkened(0.6))

## Segmented progress bar centred on `at` (its top edge), k = 0..1.
static func bar(ci: CanvasItem, at: Vector2, w: float, k: float, col: Color) -> void:
	var x := snappedf(at.x - w * 0.5, PX)
	var y := snappedf(at.y, PX)
	ci.draw_rect(Rect2(x - PX, y - PX, w + PX * 2.0, PX * 4.0), Color(0.047, 0.055, 0.094))
	ci.draw_rect(Rect2(x, y, w, PX * 2.0), Color(0.16, 0.17, 0.24))
	var n := int(w / (PX * 3.0))
	for i in int(floorf(clampf(k, 0.0, 1.0) * n + 0.001)):
		ci.draw_rect(Rect2(x + i * PX * 3.0 + 2.0, y, PX * 2.0, PX * 2.0), col)
