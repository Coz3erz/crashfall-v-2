class_name JournalBench
extends Node2D
## The workbench in the base with the field journal lying on it (game.gd spawns exactly one).
## Origin = top-left of the 128x128 bench sprite (sprites/hazards/bench.png, tools/art/bench.py).
## Walk up and press interact to read the Encyclopedia. The game pauses while the book is open.
## A bobbing "!" shows when something new has been written that hasn't been read yet.

const PX := 4.0
const REACH := 120.0
const SIZE := Vector2(128, 128)
const BOOK := Rect2(14, 6, 96, 66)   # journal art 16x11 at 6x, sits on the 88 px deep bench top

var _t := 0.0
var _near := false
var _layer: CanvasLayer

func _ready() -> void:
	z_index = 1
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_to_group("journal_bench")
	var body := StaticBody2D.new()
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(SIZE.x - 8.0, SIZE.y - 12.0)
	shape.shape = rect
	shape.position = Vector2(SIZE.x * 0.5, SIZE.y * 0.5 + 4.0)
	body.add_child(shape)
	add_child(body)

func _player() -> Node2D:
	return get_tree().get_first_node_in_group("player") as Node2D

func _process(delta: float) -> void:
	_t += delta
	var p := _player()
	var dd: float = p.global_position.distance_to(global_position + Vector2(SIZE.x * 0.5, SIZE.y + 30.0)) if p != null and not p.is_outside and not p.is_build_mode else INF
	_near = dd <= REACH and Field.claim(self, dd)
	queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if not _near or is_instance_valid(_layer) or not event.is_action_pressed("interact") or event.is_echo():
		return
	var p := _player()
	if p == null or p.input_locked or p.current_wire != null or get_tree().paused:
		return
	get_viewport().set_input_as_handled()
	open()

func open() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 155
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().current_scene.add_child(_layer)
	var book := Encyclopedia.new()
	_layer.add_child(book)
	GameAudio.sfx("ui_select", -10.0)
	get_tree().paused = true
	book.closed.connect(func() -> void:
		if is_instance_valid(_layer):
			_layer.queue_free()
		_layer = null
		if not PauseMenu.opened:
			get_tree().paused = false)

func _draw() -> void:
	var bt := PixelKit.tex("bench")
	if bt != null:
		draw_texture_rect(bt, Rect2(Vector2.ZERO, SIZE), false)
	var tex := PixelKit.tex("journal")
	if tex != null:
		draw_texture_rect(tex, BOOK, false)
	var bob := PX if fmod(_t, 0.8) < 0.4 else 0.0
	if _near and not is_instance_valid(_layer):
		PixelKit.plate(self, Vector2(SIZE.x * 0.5, -36 - bob), "%s  READ JOURNAL" % InputSupport.label("interact"), Color(0.55, 1.0, 0.7))
	elif Journal.has_unread():
		# pixel "!" speech mark
		var c := Color(1.0, 0.82, 0.35)
		var x := SIZE.x * 0.5
		var y := -8.0 - bob
		draw_rect(Rect2(x - PX * 2, y - PX * 8, PX * 5, PX * 10), Color("0c0e18"))
		draw_rect(Rect2(x - PX, y - PX * 7, PX * 3, PX * 8), Color("1b1d2b"))
		draw_rect(Rect2(x, y - PX * 6, PX, PX * 4), c * 1.4)
		draw_rect(Rect2(x, y - PX, PX, PX), c * 1.4)
