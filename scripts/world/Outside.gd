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

## The plain uses the SAME ground tiles as the original outdoor area (tileset source 3), painted into the
## station TileMapLayer around the player. Existing cells (the hand-made area) are never touched.
const GROUND_SRC := 3
const GROUND_TILES := [Vector2i(0, 0), Vector2i(1, 0), Vector2i(3, 0)]
var _tm: TileMapLayer

func _paint(k: Vector2i) -> void:
	if _tm == null:
		_tm = get_tree().current_scene.get_node_or_null("spacestation") as TileMapLayer if get_tree().current_scene != null else null
	if _tm == null:
		return
	var a := _tm.local_to_map(_tm.to_local(Vector2(k) * CHUNK))
	var b := _tm.local_to_map(_tm.to_local(Vector2(k + Vector2i.ONE) * CHUNK))
	for y in range(a.y, b.y):
		for x in range(a.x, b.x):
			var c := Vector2i(x, y)
			if _tm.get_cell_source_id(c) != -1:
				continue
			var h: int = abs(hash([_seed, x, y]))
			_tm.set_cell(c, GROUND_SRC, GROUND_TILES[h % GROUND_TILES.size()])

func _make(k: Vector2i) -> void:
	_paint(k)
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
		if node.kind == "sinkhole" or node.kind == "geyser":
			node.queue_free()
			var hz := Hazard.new()
			hz.kind = node.kind
			hz.phase = r.randf() * 6.0
			ch.add_child(hz)
			hz.global_position = at.snapped(Vector2(4, 4))
			continue
		node.rich = 1 + int(dist > 2600.0) + int(dist > 5200.0)
		ch.add_child(node)
		node.global_position = at.snapped(Vector2(4, 4))

func _pick_kind(r: RandomNumberGenerator, dist: float) -> String:
	var pool := ["iron", "iron", "scrap", "puddle", "puddle", "seed", "seed", "crater", "sinkhole", "geyser"]
	if dist > 2200.0:
		pool.append_array(["salt", "vent", "seed", "sinkhole", "geyser"])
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


# ================================================================ resource node
class ResNode extends Node2D:
	const GIVES := {"iron": "Iron Nodule", "scrap": "Scrap Metal", "puddle": "Brine", "salt": "Perchlorate Salt",
		"vent": "Sulfur Crust", "lichen": "Glow Lichen", "crater": "Meteor Shard", "seed": ""}
	const LABEL := {"iron": "IRON ROCK", "scrap": "WRECKAGE", "puddle": "BRINE PUDDLE", "salt": "SALT FLAT",
		"vent": "SULFUR VENT", "lichen": "GLOW LICHEN", "crater": "SMALL CRATER", "seed": "SPROUT - DIG UP SEED"}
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
		if kind == "seed":
			n = 1
			item = "seed"
			adds.append({"kind": "seeds", "data": Field.call("_rand_seed")})
		for i in (n if kind != "seed" else 0):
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
			"seed":
				_px(-4, 0, 8, 2, o)
				_px(-3, 0, 6, 1, Color(0.42, 0.22, 0.14))
				var sw := roundf(sin(_t * 2.0) * 0.5)
				for s2 in [[-2, -3, 1], [0, -4, -1], [2, -3, 1]]:
					_px(s2[0] + sw, s2[1], 1, 3, Color(0.35, 0.7, 0.35))
					_px(s2[0] + s2[2] + sw, s2[1], 1, 1, Color(0.5, 0.9, 0.45))
				_px(-1 + sw, -5, 2, 1, Color(0.95, 0.85, 0.4, 0.6 + 0.4 * sin(_t * 3.0)))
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

# ================================================================ outdoor hazards
## sinkhole: a dark crack that's easy to miss. Step on it and the ground gives: damage + you're stuck a moment.
## geyser: a CO2 vent that rumbles, then erupts every ~7 s. Caught in the blast = damage + knocked back.
class Hazard extends Node2D:
	var kind := "sinkhole"
	var phase := 0.0
	var _t := 0.0
	var _cd := 0.0
	var _erupt := 0.0

	func _ready() -> void:
		z_index = 1
		_t = phase

	func _process(d: float) -> void:
		_t += d
		_cd = maxf(0.0, _cd - d)
		var p := get_tree().get_first_node_in_group("player") as Node2D
		var live := GameManager.current_phase == GameManager.Phase.SURVIVE
		var dist := INF
		if p != null and "is_outside" in p and p.is_outside:
			dist = p.global_position.distance_to(global_position)
		match kind:
			"sinkhole":
				if dist < 40.0 and _cd <= 0.0 and live:
					_cd = 3.0
					Hazards._damage(10.0, "SWALLOWED BY A SINKHOLE")
					Hazards.slow_left = maxf(Hazards.slow_left, 1.5)
					Hazards.shake(10.0)
					GameAudio.sfx("meteor_impact", -10.0, 0.2, 0.0)
					Field._say("SINKHOLE!", "The ground gave way under me.", "danger")
			"geyser":
				var cyc := fmod(_t, 7.0)
				_erupt = 1.0 if cyc > 5.8 else 0.0
				if _erupt > 0.0 and dist < 90.0 and _cd <= 0.0 and live:
					_cd = 1.5
					Hazards._damage(12.0, "BLASTED BY A CO2 GEYSER")
					Hazards.shake(14.0)
					if "_move_vel" in p:
						p._move_vel += (p.global_position - global_position).normalized() * 700.0
					Field._say("GEYSER!", "It rumbles before it blows. Keep clear.", "danger")
		if dist < 1000.0:
			queue_redraw()

	func _px(x: float, y: float, w: float, h: float, c: Color) -> void:
		draw_rect(Rect2(x * 4.0, y * 4.0, w * 4.0, h * 4.0), c)

	func _draw() -> void:
		var o := Color(0.047, 0.055, 0.094)
		match kind:
			"sinkhole":
				_px(-6, -2, 12, 4, Color(0.28, 0.13, 0.08, 0.55))
				_px(-4, -1, 8, 2, Color(0.12, 0.06, 0.04, 0.85))
				for c in [[-7, 0], [6, -1], [-2, 2], [3, 2], [-5, -2]]:
					_px(c[0], c[1], 2, 1, Color(0.2, 0.1, 0.06, 0.7))
			"geyser":
				var cyc := fmod(_t, 7.0)
				var warn := cyc > 4.2 and cyc <= 5.8
				var jit := (randf() - 0.5) * 2.0 if warn else 0.0
				_px(-5 + jit * 0.25, -1, 10, 3, o)
				_px(-4 + jit * 0.25, -1, 8, 2, Color(0.45, 0.32, 0.28))
				_px(-2, -1, 4, 1, Color(0.08, 0.05, 0.04))
				if warn:
					for i in 3:
						_px(-3 + i * 2 + jit, -2 - fmod(_t * 6.0 + i, 2.0), 1, 1, Color(0.9, 0.9, 0.95, 0.6))
				if cyc > 5.8:
					var k := (cyc - 5.8) / 1.2
					for i in 14:
						var y := -2.0 - float(i) * 3.0 * (0.6 + 0.4 * sin(k * PI))
						var w := 2.0 + float(i) * 0.45
						_px(-w * 0.5 + sin(_t * 20.0 + i) * 0.6, y, w, 3, Color(0.92, 0.94, 1.0, 0.75 - float(i) * 0.04))
					draw_circle(Vector2.ZERO, 90.0, Color(1, 1, 1, 0.05))

# ================================================================ the dust devil
class Devil extends Node2D:
	const HEIGHT := 520.0
	const REACH := 700.0       ## starts pulling here
	const CORE := 120.0        ## hurts + steals here
	var home := Vector2.ZERO
	var vel := Vector2.ZERO
	var _t := 0.0
	var _hurt_cd := 0.0
	var _steal_cd := 4.0
	var _seen := false
	var _debris: Array = []
	var _lunge := 0.0

	func _ready() -> void:
		z_index = 60
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		vel = Vector2.from_angle(randf() * TAU) * 120.0
		for i in 34:
			_debris.append({"a": randf() * TAU, "h": randf() * HEIGHT * 0.95, "s": randf_range(2.0, 5.0), "big": randi() % 4 == 0})

	## Only out there from day 4 (after day 3) in the campaign; always in endless.
	func active() -> bool:
		return GameManager.endless or GameManager.current_sol > 3

	func _storm() -> bool:
		return Hazards._state == Hazards.S.STORM

	func _process(d: float) -> void:
		visible = active()
		if not visible:
			return
		_t += d
		_hurt_cd = maxf(0.0, _hurt_cd - d)
		var p := get_tree().get_first_node_in_group("player") as Node2D
		var outside: bool = p != null and "is_outside" in p and p.is_outside
		var to_home := home - global_position
		var steer := Vector2.from_angle(_t * 0.7) * 60.0
		if to_home.length() > 2200.0:
			steer += to_home.normalized() * 90.0
		var max_v := 150.0
		if outside:
			var to_p := p.global_position - global_position
			if to_p.length() < 1600.0:
				# it hunts you: drifts in, then every few seconds LUNGES
				steer += to_p.normalized() * 110.0
				_lunge -= d
				if _lunge <= 0.0 and to_p.length() < 900.0:
					_lunge = randf_range(4.0, 6.0)
					vel = to_p.normalized() * 380.0
					GameAudio.sfx("ui_slide", -6.0, 0.3, 0.0)
				max_v = 240.0
		if _storm():
			max_v *= 1.35
		vel = (vel + steer * d * 2.0).limit_length(maxf(max_v, vel.length() - 200.0 * d))
		global_position += vel * d
		if outside and GameManager.current_phase == GameManager.Phase.SURVIVE:
			var dist := p.global_position.distance_to(global_position)
			if dist < REACH and not _seen:
				_seen = true
				Journal.trigger("event:devil")
				Field._say("DUST DEVIL!", "Get away from it!", "danger")
			if dist < CORE:
				if _hurt_cd <= 0.0:
					_hurt_cd = 0.5
					Hazards._damage(6.0 if not _storm() else 9.0, "SHREDDED BY THE DUST DEVIL")
					Hazards.shake(6.0)
				if Field.k_of("ANCHOR") <= 0.0:
					_steal_cd -= d
					if _steal_cd <= 0.0:
						_steal_cd = 4.0
						var took: String = Field.steal()
						if took != "":
							_fling(took)
			else:
				_steal_cd = minf(4.0, _steal_cd + d)
		var cam := get_viewport().get_camera_2d()
		if cam == null or global_position.distance_to(cam.get_screen_center_position()) < 1500.0:
			queue_redraw()

	## Stolen things land somewhere out on the plain.
	func _fling(id: String) -> void:
		Field.spawn_pickup(id, global_position + Vector2.from_angle(randf() * TAU) * randf_range(500.0, 900.0), get_parent())
		Field._say("IT TOOK MY " + id.to_upper(), "", "danger")

	## Strong near the core, but a straight run (300) always gets you out.
	func pull_at(pos: Vector2) -> Vector2:
		if not active() or Field.k_of("ANCHOR") > 0.0:
			return Vector2.ZERO
		var to := global_position - pos
		var dist := to.length()
		if dist >= REACH or dist < 1.0:
			return Vector2.ZERO
		var k := 1.0 - dist / REACH
		var strength := 230.0 * k * k + 30.0 * k
		if _storm():
			strength *= 1.2
		var tangent := to.orthogonal().normalized() * strength * 0.45   # it spins you around it
		return (to.normalized() * strength + tangent).limit_length(240.0)

	func _draw() -> void:
		if not visible:
			return
		var o := Color(0.047, 0.055, 0.094)
		# ground: dark scoured ring + a churning dust skirt
		draw_circle(Vector2.ZERO, 150.0, Color(0, 0, 0, 0.18))
		for i in 18:
			var a := TAU * i / 18.0 + _t * 3.0
			var r := 90.0 + sin(_t * 5.0 + i) * 20.0
			var p := Vector2(cos(a) * r, sin(a) * r * 0.25)
			var s := 16.0 + fmod(float(i) * 7.0, 12.0)
			draw_rect(Rect2((p - Vector2(s, s * 0.5) * 0.5).snapped(Vector2(4, 4)), Vector2(s, s * 0.5).snapped(Vector2(4, 4))), Color(0.78, 0.48, 0.28, 0.55))
		# the funnel: rows of rotating bands, lit on the left, shadowed on the right
		var rows := 40
		for i in rows:
			var u := float(i) / rows
			var y := -u * HEIGHT
			var w := 36.0 + pow(u, 1.6) * 300.0
			var sway := sin(_t * 2.2 + u * 5.0) * (10.0 + u * 70.0) + sin(_t * 0.9) * u * 40.0
			var x0 := sway - w * 0.5
			var h := 16.0
			var segs := maxi(4, int(w / 16.0))
			for sgi in segs:
				var sx := x0 + float(sgi) * w / segs
				var side := float(sgi) / segs
				var band := fposmod(side * 3.0 - _t * 2.6 + u * 4.0, 1.0)
				var c := Color(0.8, 0.52, 0.32) if side < 0.3 else (Color(0.66, 0.38, 0.22) if side < 0.72 else Color(0.46, 0.24, 0.14))
				if band < 0.18:
					c = c.lightened(0.18)
				elif band > 0.82:
					c = c.darkened(0.2)
				var a := 0.55 + 0.35 * (1.0 - u)
				draw_rect(Rect2(Vector2(sx, y - h).snapped(Vector2(4, 4)), Vector2(w / segs + 4.0, h).snapped(Vector2(4, 4))), Color(c, a))
			# hard outline pixels on the edges so it reads against the ground
			draw_rect(Rect2(Vector2(x0 - 4.0, y - h).snapped(Vector2(4, 4)), Vector2(4, h)), Color(o, 0.5))
			draw_rect(Rect2(Vector2(x0 + w, y - h).snapped(Vector2(4, 4)), Vector2(4, h)), Color(o, 0.5))
		# debris whipping around it (behind = dim, in front = solid)
		for db in _debris:
			var a: float = db["a"] + _t * db["s"]
			var u: float = db["h"] / HEIGHT
			var rad := 26.0 + pow(u, 1.6) * 160.0
			var sway := sin(_t * 2.2 + u * 5.0) * (10.0 + u * 70.0) + sin(_t * 0.9) * u * 40.0
			var p := Vector2(cos(a) * rad + sway, -db["h"] + sin(a) * 8.0)
			var front := sin(a) > 0.0
			var s := 8.0 if db["big"] else 4.0
			draw_rect(Rect2(p.snapped(Vector2(4, 4)), Vector2(s, s)), Color(0.32, 0.28, 0.3) if front else Color(0.3, 0.15, 0.09, 0.6))
			if db["big"] and front:
				draw_rect(Rect2(p.snapped(Vector2(4, 4)), Vector2(4, 4)), Color(0.6, 0.6, 0.66))
		# static sparks inside the funnel
		if fmod(_t, 0.9) < 0.08:
			var sy := -randf_range(0.2, 0.8) * HEIGHT
			var px := Vector2(randf_range(-30, 30), sy)
			for j in 4:
				var q := px + Vector2(randf_range(-20, 20), randf_range(10, 26))
				draw_line(px.snapped(Vector2(4, 4)), q.snapped(Vector2(4, 4)), Color(0.85, 0.9, 1.0, 0.9), 2.0)
				px = q
