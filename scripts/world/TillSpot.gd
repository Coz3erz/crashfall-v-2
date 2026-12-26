class_name TillSpot
extends Node2D
## The patch of ground the hoe is working on. Before you dig it's the finished bed at half opacity; while you
## dig, every swing of the hoe turns over one more piece of it (sprites/garden/soil_dig.png, one frame a swing).
## The player (scripts/entities/Player.gd) owns the rules, this only draws.

const DIG := preload("res://sprites/garden/soil_dig.png")
const SOIL := preload("res://sprites/garden/soil.png")
const STEPS := 9                 ## frames in soil_dig.png = swings per bed
const RECT := Rect2(-68, -28, 136, 80)   ## same place GardenPlot draws its soil, around the plot centre

var step := 0
var blocked := false
var fill := false                ## aiming at a bed that's already there: filling it back in
var ghost := true

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	z_as_relative = false
	z_index = 0

func show_as(at: Vector2, new_step: int, bad: bool, filling: bool, with_ghost: bool) -> void:
	global_position = at
	if new_step != step or bad != blocked or filling != fill or with_ghost != ghost:
		step = new_step
		blocked = bad
		fill = filling
		ghost = with_ghost
		queue_redraw()

func _draw() -> void:
	if ghost and not fill:
		draw_texture_rect_region(SOIL, RECT, Rect2(0, 0, 34, 20), Color(1.0, 0.35, 0.3, 0.5) if blocked else Color(1, 1, 1, 0.5))
	if step > 0 and not fill:
		draw_texture_rect_region(DIG, RECT, Rect2((step - 1) * 34, 0, 34, 20))
