class_name BaseRoom
extends RefCounted
## Where the inside of the base is, read from the station tiles once per scene: the floor you can walk on and the
## free bits of the back wall. Meteors, hull breaches and anything else that has to stay in the room ask here.

const VOID := Vector2i(10, 7)      ## the empty-space tile. It has no collision, so "no collision" alone isn't floor

static var _for := 0
static var _rect := Rect2()

static func _tm(tree: SceneTree, name: String) -> TileMapLayer:
	return tree.current_scene.get_node_or_null(name) as TileMapLayer if tree.current_scene != null else null

## World rect of the walkable floor (empty if this scene has no base).
static func rect(tree: SceneTree) -> Rect2:
	var world := tree.current_scene
	if world == null:
		return Rect2()
	if _for == world.get_instance_id():
		return _rect
	_for = world.get_instance_id()
	_rect = Rect2()
	var tm := _tm(tree, "spacestation")
	var r := world.get_node_or_null("Reactor") as Node2D
	if tm == null or r == null:
		return _rect
	# flood fill from the reactor: walls and empty space both stop it
	var todo: Array[Vector2i] = [tm.local_to_map(tm.to_local(r.global_position))]
	var seen := {todo[0]: true}
	var box := Rect2i(todo[0], Vector2i.ONE)
	while not todo.is_empty() and seen.size() < 4000:
		var c: Vector2i = todo.pop_back()
		box = box.merge(Rect2i(c, Vector2i.ONE))
		for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var n: Vector2i = c + d
			if seen.has(n) or tm.get_cell_source_id(n) != 2 or tm.get_cell_atlas_coords(n) == VOID:
				continue
			var td := tm.get_cell_tile_data(n)
			if td != null and td.get_collision_polygons_count(0) > 0:
				continue
			seen[n] = true
			todo.append(n)
	var half := Vector2(tm.tile_set.tile_size) * 0.5
	var a := tm.to_global(tm.map_to_local(box.position) - half)
	var b := tm.to_global(tm.map_to_local(box.end - Vector2i.ONE) + half)
	_rect = Rect2(a, b - a)
	return _rect

## Points along the foot of the back wall with nothing hanging on the wall and nothing standing in front of it.
static func free_wall(tree: SceneTree, half_w := 48.0) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var bare: Array[Vector2] = []
	var room := rect(tree)
	var deco := _tm(tree, "spacestation_layer_2")
	if room.size == Vector2.ZERO:
		return out
	var x := room.position.x + half_w + 16.0
	while x < room.end.x - half_w - 16.0:
		var foot := Vector2(x, room.position.y)
		var on_wall := Rect2(x - half_w, foot.y - 120.0, half_w * 2.0, 150.0)
		var ok := true
		if deco != null:
			var c0 := deco.local_to_map(deco.to_local(on_wall.position))
			var c1 := deco.local_to_map(deco.to_local(on_wall.end))
			for cy in range(c0.y, c1.y + 1):
				for cx in range(c0.x, c1.x + 1):
					ok = ok and deco.get_cell_source_id(Vector2i(cx, cy)) < 0
		for n in tree.get_nodes_in_group("journal_bench") + tree.get_nodes_in_group("breach_patch"):
			var nx: float = n.global_position.x + (64.0 if n.is_in_group("journal_bench") else 0.0)
			ok = ok and absf(nx - x) > half_w + 72.0
		if ok:
			bare.append(foot)
			var stand := Rect2(x - half_w, foot.y, half_w * 2.0, 130.0)   # room to stand and weld
			for m in BaseManager.active_modules:
				if is_instance_valid(m) and m.get_footprint().intersects(stand):
					ok = false
			if ok:
				out.append(foot)
		x += 8.0
	return out if not out.is_empty() else bare
