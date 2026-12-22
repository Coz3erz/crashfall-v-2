extends Node2D
class_name OutsideWorld
## The Martian plain outside the airlock. It never ends: 1024 px chunks are generated around the player
## from the run seed (same run = same map), and forgotten when you walk away.
##   ResNode  gatherable spots (hold E): iron rocks, scrap, puddles (Brine), salt flats, sulfur vents
##            (toxic fumes), craters (Meteor Shards) and, far out, Glow Lichen. Farther = richer.
##   Devil    the permanent dust devil. Huge, always out there. Pulls you in, shreds the suit and steals
##            from your belt. A Grapple Line (ANCHOR) keeps you on your feet. Stronger in dust storms.

const CHUNK := 1024.0
const RADIUS := 2              ## chunks kept around the player (5x5)
const SAFE := 420.0            ## no nodes this close to the airlock (garden, breaker, crate)

var origin := Vector2.ZERO
var devil: Devil
var _chunks := {}              ## Vector2i -> Chunk
var _seed := 0

func _ready() -> void:
	z_index = -20
	_seed = int(GameManager.get("run_seed")) if GameManager.get("run_seed") != null else 1234
	devil = Devil.new()
	devil.home = origin
	get_parent().add_child.call_deferred(devil)
	devil.position = origin + Vector2(1400, 600)

func _player() -> Node2D:
	return get_tree().get_first_node_in_group("player") as Node2D

func _process(_d: float) -> void:
	var p := _player()
	var center := origin
	if p != null and "is_outside" in p and p.is_outside:
		center = p.global_position
	var c := Vector2i(floori(center.x / CHUNK), floori(center.y / CHUNK))
	var want := {}
	for y in range(c.y - RADIUS, c.y + RADIUS + 1):
		for x in range(c.x - RADIUS, c.x + RADIUS + 1):
			want[Vector2i(x, y)] = true
	for k in _chunks.keys():
		if not want.has(k):
			_chunks[k].queue_free()
			_chunks.erase(k)
	for k in want:
		if not _chunks.has(k):
			_make(k)

func _rng(k: Vector2i, salt: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash([_seed, k.x, k.y, salt])
	return r

func _make(k: Vector2i) -> void:
	var ch := Chunk.new()
	ch.key = k
	ch.r_seed = hash([_seed, k.x, k.y, 7])
	add_child(ch)
	ch.position = Vector2(k) * CHUNK
	_chunks[k] = ch
	var r := _rng(k, 1)
	var n := r.randi_range(3, 6)
	for i in n:
		var at := ch.position + Vector2(r.randf_range(60, CHUNK - 60), r.randf_range(60, CHUNK - 60))
		if at.distance_to(origin) < SAFE:
			continue
		var id := "%d,%d,%d" % [k.x, k.y, i]
		if Field.gathered.has(id):
			continue
		var dist := at.distance_to(origin)
		var node := ResNode.new()
		node.id = id
		node.kind = _pick_kind(r, dist)
		node.rich = 1 + int(dist > 2600.0) + int(dist > 5200.0)
		ch.add_child(node)
		node.global_position = at.snapped(Vector2(4, 4))

func _pick_kind(r: RandomNumberGenerator, dist: float) -> String:
	var pool := ["iron", "iron", "scrap", "scrap", "puddle", "puddle", "salt", "vent", "crater"]
	if dist > 2200.0:
		pool.append_array(["lichen", "vent", "crater"])
	if dist > 4500.0:
		pool.append_array(["lichen", "lichen"])
	return pool[r.randi() % pool.size()]

## Velocity the devil adds to the player this frame.
func pull_at(pos: Vector2) -> Vector2:
	if not is_instance_valid(devil):
		return Vector2.ZERO
	return devil.pull_at(pos)

# ================================================================ ground chunk
class Chunk extends Node2D:
	var key := Vector2i.ZERO
	var r_seed := 0

	func _ready() -> void:
		z_index = -20
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	func _draw() -> void:
		var r := RandomNumberGenerator.new()
		r.seed = r_seed
		var S := OutsideWorld.CHUNK
		draw_rect(Rect2(0, 0, S, S), Color(0.5, 0.24, 0.14))
		# big soft patches of lighter / darker dust
		for i in 10:
			var p := Vector2(r.randf_range(0, S), r.randf_range(0, S)).snapped(Vector2(16, 16))
			var sz := Vector2(r.randf_range(80, 260), r.randf_range(40, 140)).snapped(Vector2(16, 16))
			draw_rect(Rect2(p - sz * 0.5, sz), Color(0.58, 0.29, 0.17, 0.5) if i % 2 else Color(0.43, 0.2, 0.12, 0.5))
		# pebbles + speckles on a 4 px grid
		for i in 220:
			var p := Vector2(r.randf_range(0, S), r.randf_range(0, S)).snapped(Vector2(4, 4))
			var c := Color(0.36, 0.17, 0.1) if i % 3 == 0 else Color(0.66, 0.36, 0.22)
			draw_rect(Rect2(p, Vector2(4, 4)), c)
		for i in 14:
			var p := Vector2(r.randf_range(0, S), r.randf_range(0, S)).snapped(Vector2(4, 4))
			draw_rect(Rect2(p + Vector2(0, 4), Vector2(12, 4)), Color(0, 0, 0, 0.2))
			draw_rect(Rect2(p, Vector2(12, 8)), Color(0.32, 0.15, 0.1))
			draw_rect(Rect2(p, Vector2(8, 4)), Color(0.6, 0.33, 0.21))

# ================================================================ resource node
class ResNode extends Node2D:
	const GIVES := {"iron": "Iron Nodule", "scrap": "Scrap Metal", "puddle": "Brine", "salt": "Perchlorate Salt",
		"vent": "Sulfur Crust", "lichen": "Glow Lichen", "crater": "Meteor Shard"}
	const LABEL := {"iron": "IRON ROCK", "scrap": "WRECKAGE", "puddle": "BRINE PUDDLE", "salt": "SALT FLAT",
		"vent": "SULFUR VENT", "lichen": "GLOW LICHEN", "crater": "SMALL CRATER"}
	const HOLD := 1.2
	var id := ""
	var kind := "iron"
	var rich := 1
	var _t := 0.0
	var _hold := 0.0
	var _near := false
	var _fume_cd := 0.0

	func _ready() -> void:
		z_index = 1
		_t = randf() * 5.0

	func _process(d: float) -> void:
		_t += d
		var p := get_tree().get_first_node_in_group("player") as Node2D
		var dist := INF
		if p != null and "is_outside" in p and p.is_outside:
			dist = p.global_position.distance_to(global_position)
		_near = dist < 80.0
		if kind == "vent" and dist < 150.0 and Field.k_of("FILTER") <= 0.0 and GameManager.current_phase == GameManager.Phase.SURVIVE:
			BaseManager.oxygen_level = maxf(0.0, BaseManager.oxygen_level - 1.8 * d)
			_fume_cd -= d
			if _fume_cd <= 0.0:
				_fume_cd = 6.0
				Field._say("TOXIC FUMES", "The vent is eating my air. A Filter Mask would help.", "warn")
		if _near and p != null and not ("current_wire" in p and p.current_wire != null) and Input.is_action_pressed("interact"):
			_hold += d
			if _hold >= HOLD:
				_gather()
		else:
			_hold = maxf(0.0, _hold - d * 2.0)
		if dist < 900.0:
			queue_redraw()

	func _gather() -> void:
		var item: String = GIVES[kind]
		var n := rich if kind != "lichen" else 1
		var adds: Array = []
		for i in n:
			adds.append({"kind": "item", "id": item})
		if not Field._commit([], adds):
			_hold = 0.0
			return
		Field.gathered[id] = true
		GameAudio.sfx("ui_select", -6.0, 0.1, 0.0)
		Field._say("GATHERED %s x%d" % [item.to_upper(), n], "", "good")
		queue_free()

	func _px(x: float, y: float, w: float, h: float, c: Color) -> void:
		draw_rect(Rect2(x * 4.0, y * 4.0, w * 4.0, h * 4.0), c)

	func _draw() -> void:
		var o := Color(0.047, 0.055, 0.094)
		match kind:
			"iron":
				_px(-6, 1, 12, 2, Color(0, 0, 0, 0.25))
				_px(-5, -5, 10, 7, o)
				_px(-4, -6, 7, 1, o)
				_px(-4, -5, 8, 6, Color(0.3, 0.27, 0.3))
				_px(-3, -5, 5, 2, Color(0.45, 0.42, 0.46))
				for s in [[-2, -2], [1, -3], [2, -1]]:
					_px(s[0], s[1], 1, 1, Color(0.75, 0.42, 0.3))   # rust flecks
			"scrap":
				_px(-6, 1, 12, 2, Color(0, 0, 0, 0.25))
				_px(-5, -3, 10, 4, o)
				_px(-4, -3, 8, 3, Color(0.5, 0.52, 0.6))
				_px(-2, -6, 2, 4, o)
				_px(-2, -6, 1, 3, Color(0.7, 0.72, 0.8))
				_px(2, -4, 3, 1, Color(0.95, 0.45, 0.18))
			"puddle":
				_px(-8, -2, 16, 5, o)
				_px(-7, -2, 14, 4, Color(0.2, 0.35, 0.55))
				_px(-6, -2, 10, 1, Color(0.35, 0.55, 0.8))
				var sh := 0.4 + 0.3 * sin(_t * 2.0)
				_px(-4 + roundf(sin(_t) * 2.0), -1, 3, 1, Color(0.8, 0.95, 1.0, sh))
				_px(-9, 0, 1, 1, Color(0.9, 0.9, 0.85))   # salt rim
				_px(8, -1, 1, 1, Color(0.9, 0.9, 0.85))
			"salt":
				_px(-9, -2, 18, 4, Color(0.85, 0.83, 0.78, 0.9))
				_px(-7, -3, 12, 1, Color(0.95, 0.94, 0.9))
				for s in [[-5, -1], [0, 0], [4, -1]]:
					_px(s[0], s[1], 2, 1, Color(0.7, 0.68, 0.64))
				_px(-1, -5, 2, 2, o)
				_px(-1, -5, 1, 1, Color(1, 1, 1))
			"vent":
				_px(-5, -1, 10, 3, o)
				_px(-4, -1, 8, 2, Color(0.75, 0.65, 0.2))
				_px(-2, -1, 4, 1, Color(0.15, 0.1, 0.08))
				for i in 5:
					var k := fmod(_t * 0.7 + i / 5.0, 1.0)
					var x := roundf(sin(i * 1.7 + _t) * 3.0 * k)
					_px(x - 1, -3 - k * 18.0, 2 + roundf(k * 2.0), 2 + roundf(k * 2.0), Color(0.9, 0.85, 0.3, 0.45 * (1.0 - k)))
			"lichen":
				var g := 0.6 + 0.4 * sin(_t * 2.5)
				draw_circle(Vector2.ZERO, 34.0, Color(0.4, 1.0, 0.6, 0.08 * g))
				_px(-5, 0, 10, 2, Color(0.3, 0.2, 0.15))
				for s in [[-4, -2], [-1, -3], [2, -2], [0, -1], [3, -1]]:
					_px(s[0], s[1], 1, 2, Color(0.4, 1.0, 0.55).lightened(0.3 * g))
					_px(s[0], s[1] - 1, 1, 1, Color(1.0, 0.95, 0.5, g))
			"crater":
				_px(-9, -3, 18, 6, Color(0.35, 0.16, 0.1))
				_px(-7, -2, 14, 4, Color(0.25, 0.11, 0.07))
				_px(-9, -3, 18, 1, Color(0.62, 0.34, 0.22))
				var gl := 0.6 + 0.4 * sin(_t * 3.0)
				_px(-1, -1, 3, 2, o)
				_px(-1, -1, 2, 1, Color(1.0, 0.6, 0.25).lightened(0.3 * gl))
		if rich > 1:
			for i in rich - 1:
				_px(6 + i * 2, -8, 1, 1, Color(1.0, 0.86, 0.3))
		if _near:
			var txt := "HOLD %s  %s" % [InputSupport.label("interact"), LABEL[kind]]
			PixelKit.plate(self, Vector2(0, -50), txt, Color(0.55, 1.0, 0.7), 12)
			if _hold > 0.0:
				draw_rect(Rect2(-24, 14, 48, 6), o)
				draw_rect(Rect2(-23, 15, 46.0 * _hold / HOLD, 4), Color(0.55, 1.0, 0.6))

# ================================================================ the dust devil
class Devil extends Node2D:
	const HEIGHT := 680.0
	const REACH := 900.0       ## starts pulling here
	const CORE := 130.0        ## shreds + steals here
	var home := Vector2.ZERO
	var vel := Vector2.ZERO
	var _t := 0.0
	var _hurt_cd := 0.0
	var _steal_cd := 2.5
	var _seen := false
	var _debris: Array = []

	func _ready() -> void:
		z_index = 60
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		vel = Vector2.from_angle(randf() * TAU) * 60.0
		for i in 26:
			_debris.append({"a": randf() * TAU, "h": randf() * HEIGHT * 0.9, "s": randf_range(1.5, 3.5), "big": randi() % 4 == 0})

	func _storm() -> bool:
		return Hazards._state == Hazards.S.STORM

	func _process(d: float) -> void:
		_t += d
		_hurt_cd = maxf(0.0, _hurt_cd - d)
		var p := get_tree().get_first_node_in_group("player") as Node2D
		var outside: bool = p != null and "is_outside" in p and p.is_outside
		# wander: a slow orbit around the base area, drifting toward the player when they're out
		var to_home := home - global_position
		var steer := Vector2.ZERO
		if to_home.length() > 2600.0:
			steer += to_home.normalized() * 40.0
		elif to_home.length() < 700.0:
			steer -= to_home.normalized() * 40.0
		if outside and p.global_position.distance_to(global_position) < 2000.0:
			steer += (p.global_position - global_position).normalized() * 16.0
		vel = (vel + (steer + Vector2.from_angle(_t * 0.4) * 20.0) * d).limit_length(95.0 if _storm() else 70.0)
		global_position += vel * d
		if outside:
			var dist := p.global_position.distance_to(global_position)
			if dist < REACH and not _seen:
				_seen = true
				Journal.trigger("event:devil")
				Field._say("THE DUST DEVIL", "It's pulling at me. Stay out of its reach, or anchor with a Grapple Line.", "warn")
			if dist < CORE and GameManager.current_phase == GameManager.Phase.SURVIVE:
				if _hurt_cd <= 0.0:
					_hurt_cd = 0.6
					Hazards._damage(4.0 if not _storm() else 6.0, "SWALLOWED BY THE DUST DEVIL")
				if Field.k_of("ANCHOR") <= 0.0:
					_steal_cd -= d
					if _steal_cd <= 0.0:
						_steal_cd = 2.5
						var took: String = Field.steal()
						if took != "":
							_fling(took)
			else:
				_steal_cd = minf(2.5, _steal_cd + d)
		if global_position.distance_to(get_viewport().get_camera_2d().get_screen_center_position() if get_viewport().get_camera_2d() != null else global_position) < 1600.0:
			queue_redraw()

	## Stolen things land somewhere out on the plain.
	func _fling(id: String) -> void:
		Field.spawn_pickup(id, global_position + Vector2.from_angle(randf() * TAU) * randf_range(600.0, 1100.0), get_parent())
		Field._say("THE DEVIL TOOK MY " + id.to_upper(), "It'll drop it somewhere out there.", "danger")

	func pull_at(pos: Vector2) -> Vector2:
		if Field.k_of("ANCHOR") > 0.0:
			return Vector2.ZERO
		var to := global_position - pos
		var dist := to.length()
		if dist >= REACH or dist < 1.0:
			return Vector2.ZERO
		var k := 1.0 - dist / REACH
		var strength := 260.0 * k * k + 40.0 * k
		if _storm():
			strength *= 1.6
		var tangent := to.orthogonal().normalized() * strength * 0.35   # it spins you, too
		return to.normalized() * strength + tangent

	func _draw() -> void:
		draw_rect(Rect2(-150, -20, 300, 40), Color(0, 0, 0, 0.22))
		draw_rect(Rect2(-110, -12, 220, 24), Color(0, 0, 0, 0.18))
		var cols := [Color(0.55, 0.28, 0.15, 0.85), Color(0.7, 0.4, 0.22, 0.8), Color(0.84, 0.54, 0.32, 0.72), Color(0.62, 0.34, 0.19, 0.8)]
		var bands := 34
		for i in bands:
			var u := float(i) / bands
			var y := -u * HEIGHT
			var w := 56.0 + pow(u, 1.4) * 340.0
			var off := roundf(sin(_t * 3.0 + i * 0.45) * (8.0 + u * 60.0) / 4.0) * 4.0
			var c: Color = cols[(i + int(_t * 6.0)) % 4]
			var h := 24.0
			draw_rect(Rect2(Vector2(off - w * 0.5, y - h).snapped(Vector2(4, 4)), Vector2(w, h).snapped(Vector2(4, 4))), c)
			# darker inner swirl
			var sx := roundf(cos(_t * 5.0 + i * 0.8) * w * 0.3 / 4.0) * 4.0
			draw_rect(Rect2(Vector2(off + sx - w * 0.15, y - h + 4).snapped(Vector2(4, 4)), Vector2(w * 0.3, 12).snapped(Vector2(4, 4))), Color(0.4, 0.18, 0.1, 0.45))
			# bright streaks on the rim
			if i % 2 == 0:
				var rx := roundf(sin(_t * 7.0 + i) * w * 0.5 / 4.0) * 4.0
				draw_rect(Rect2(Vector2(off + rx - 8, y - h).snapped(Vector2(4, 4)), Vector2(16, 4)), Color(0.98, 0.78, 0.52, 0.8))
		# debris orbiting the column
		for db in _debris:
			var a: float = db["a"] + _t * db["s"]
			var u: float = db["h"] / HEIGHT
			var rad := 40.0 + pow(u, 1.4) * 190.0
			var x := cos(a) * rad + sin(_t * 3.0 + u * 15.0) * (8.0 + u * 60.0)
			var y: float = -db["h"] + sin(a) * 10.0
			var front := sin(a) > 0.0
			var s := 8.0 if db["big"] else 4.0
			draw_rect(Rect2(Vector2(x, y).snapped(Vector2(4, 4)), Vector2(s, s)), Color(0.3, 0.27, 0.3) if front else Color(0.25, 0.12, 0.08, 0.7))
			if db["big"] and front:
				draw_rect(Rect2(Vector2(x, y).snapped(Vector2(4, 4)), Vector2(4, 4)), Color(0.55, 0.55, 0.6))
		# dust skirt at the base
		for i in 12:
			var a := TAU * i / 12.0 + _t * 1.5
			var p := Vector2(cos(a) * 120.0, sin(a) * 18.0)
			draw_rect(Rect2(p.snapped(Vector2(4, 4)) - Vector2(10, 8), Vector2(20, 12)), Color(0.75, 0.45, 0.26, 0.5))
