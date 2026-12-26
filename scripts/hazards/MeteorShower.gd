class_name MeteorShower
extends Node2D
## One meteor shower over the base (Hazards owns the lifetime; the node lives in the game world).
##
## Each rock: a red pixel target ring telegraphs the exact damage radius while a growing
## shadow and a shrinking inner ring count down the fall. The rock streaks in from the
## top-right with an ember trail, hits (flash, shockwave, debris, dust, shake), breaks any
## machine whose footprint contains the impact point, then leaves a crater that BURNS for
## FIRE_SECONDS. Art: sprites/hazards/meteor*, fire, crater* (tools/art/hazards.py).
##
## Tuning lives in the constants below. Damage / slow / burn rules are applied through
## Hazards.hit_player() and Hazards.ignite(), so the numbers stay in one place.

const PX := 4.0
const FALL := 1.45              ## seconds from telegraph to impact
const FIRE_SECONDS := 4.0       ## how long a crater burns
const SCORCH_SECONDS := 9.0     ## crater stays visible this long after impact (fades at the end)
const RADIUS := 160.0           ## impact damage radius (the outer ring shows exactly this)
const FIRE_RADIUS := RADIUS * 0.6      ## stepping this close to a burning crater ignites you
const ROCKS := 28
const GAP := 0.55               ## seconds between rocks (shower lasts ~16 s)
const SPREAD := 520.0           ## a new rock avoids landing this close to the last few
const REACTOR_HIT_CHANCE := 0.04   ## a rock that lands on the reactor almost always glances off
const FROM := Vector2(420.0, -1700.0)   ## far above the screen top, so the spawn is never visible
   ## where a rock starts relative to its target
const TRAIL := 18
const ROCK_PX := RADIUS * 0.7       ## rock sprite size on impact (scaled to the danger ring)
const CRATER := Vector2(RADIUS * 1.6, RADIUS * 0.92)   ## crater footprint matches the ring

const WALL_GAP := Vector2(112.0, 100.0)   ## impacts keep this far off the walls; the ring still reaches the corners
const OUTSIDE_X := 10000.0      ## the plain is a separate place far to the east of the room

const RED := Color(1.0, 0.28, 0.2)
const AMBER := Color(1.0, 0.78, 0.3)
const HOT := Color(1.0, 0.55, 0.2)

var lead_in := 0.0              ## quiet seconds before the first rock (the alarm plays meanwhile)
var standalone := false         ## dev single rock: frees itself when done
var remaining := ROCKS
var _break_cap := 2 + randi() % 2   ## a shower disables at most 2-3 machines; later hits just scorch
var _broken := 0
var _next := 0.0
var _rocks: Array[Dictionary] = []     # falling: {pos, t, frame_off}
var _spots: Array[Dictionary] = []     # landed: {pos, age, light, flames:[Vector2]}
var _bits: Array[Dictionary] = []      # debris / dust / embers: {pos, vel, life, age, kind}
var _t := 0.0
var _room := Rect2()          ## the inside of the base; nothing lands or gets drawn past it
var _ground: Node2D
var _fire_audio: AudioStreamPlayer
var _recent: Array[Vector2] = []

func _ready() -> void:
	z_as_relative = false
	z_index = 260
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_next = lead_in
	_ground = Ground.new()
	_ground.shower = self
	add_child(_ground)
	_fire_audio = AudioStreamPlayer.new()
	_fire_audio.bus = &"SFX"
	var path := "res://sounds/sfx/gen/fire_loop.wav"
	if ResourceLoader.exists(path):
		var st := (load(path) as AudioStream).duplicate() as AudioStream
		if st is AudioStreamWAV:
			(st as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
			(st as AudioStreamWAV).loop_end = int(st.get_length() * (st as AudioStreamWAV).mix_rate)
		_fire_audio.stream = st
	_fire_audio.volume_db = -60.0
	add_child(_fire_audio)
	_room = BaseRoom.rect(get_tree())

func finished() -> bool:
	return remaining <= 0 and _rocks.is_empty() and _spots.is_empty()

## Dev console: drop one rock right here, right now (counts as an extra rock).
func drop(pos: Vector2) -> void:
	_launch(pos)

# ------------------------------------------------------------------ simulation
func _process(delta: float) -> void:
	_t += delta
	var player := get_tree().get_first_node_in_group("player") as Node2D
	_next -= delta
	if remaining > 0 and _next <= 0.0:
		remaining -= 1
		_next += GAP * randf_range(0.8, 1.2)
		_launch(_target(player))
	for i in range(_rocks.size() - 1, -1, -1):
		var r: Dictionary = _rocks[i]
		r.t += delta
		if r.t >= FALL:
			_rocks.remove_at(i)
			_impact(r.pos, player, r.clip)
		elif GameSettings.particles_enabled() and randf() < delta * 30.0:
			var p: Vector2 = _rock_pos(r)
			_bits.append({"pos": p, "vel": Vector2(randf_range(-20, 20), randf_range(-30, 10)), "life": randf_range(0.25, 0.5), "age": 0.0, "kind": "ember"})
	var burning := 0
	for i in range(_spots.size() - 1, -1, -1):
		var s: Dictionary = _spots[i]
		s.age += delta
		var on_fire: bool = s.age < FIRE_SECONDS
		if not s.out and s.age >= FIRE_SECONDS - 0.8:
			s.out = true
			for sf in s.fires:
				if is_instance_valid(sf):
					sf.fade_out(0.8)
		if on_fire:
			burning += 1
			if player != null and player.global_position.distance_to(s.pos) <= FIRE_RADIUS:
				Hazards.ignite()
			if GameSettings.particles_enabled() and randf() < delta * 10.0:
				var fp: Vector2 = s.pos + Vector2(randf_range(-30, 30), randf_range(-14, 10))
				_bits.append({"pos": fp, "vel": Vector2(randf_range(-10, 10), randf_range(-70, -40)), "life": randf_range(0.5, 0.9), "age": 0.0, "kind": "ember"})
		var light: PointLight2D = s.light
		if is_instance_valid(light):
			var k := clampf((FIRE_SECONDS - s.age) / 0.8, 0.0, 1.0)
			light.energy = (1.1 + 0.25 * sin(_t * 17.0 + s.pos.x)) * k
			if k <= 0.0:
				light.queue_free()
				s.light = null
		if s.age >= SCORCH_SECONDS:
			_spots.remove_at(i)
	for i in range(_bits.size() - 1, -1, -1):
		var b: Dictionary = _bits[i]
		b.age += delta
		if b.age >= b.life:
			_bits.remove_at(i)
			continue
		b.pos += b.vel * delta
		if b.kind == "rock":
			b.vel.y += 520.0 * delta
		elif b.kind == "dust":
			b.vel *= 1.0 - minf(1.0, 3.0 * delta)
	var target_db := -60.0 if burning == 0 else -13.0 + minf(4.0, burning * 1.5)
	_fire_audio.volume_db = move_toward(_fire_audio.volume_db, target_db, delta * 60.0)
	if burning > 0 and not _fire_audio.playing and _fire_audio.stream != null:
		_fire_audio.play()
	elif burning == 0 and _fire_audio.playing and _fire_audio.volume_db <= -59.0:
		_fire_audio.stop()
	queue_redraw()
	_ground.queue_redraw()
	if standalone and finished():
		queue_free()

func _launch(pos: Vector2) -> void:
	pos = _keep_in(pos)
	_rocks.append({"pos": pos.snapped(Vector2(PX, PX)), "t": 0.0, "frame_off": randi() % 4, "clip": _room if _room.has_point(pos) else Rect2()})
	GameAudio.sfx("meteor_fall", -9.0, 0.08, 0.0)

func _impact(pos: Vector2, player: Node2D, clip := Rect2()) -> void:
	GameAudio.sfx("meteor_impact", -3.0, 0.1, 0.0)
	for m in BaseManager.active_modules.duplicate():
		if is_instance_valid(m) and not m.is_broken and not m.is_constructing and m.get_footprint().grow(8.0).has_point(pos):
			if m.module_name == "Reactor":
				if randf() >= REACTOR_HIT_CHANCE:
					continue
				# the core got hit: the sky goes quiet, nothing else falls this shower
				remaining = 0
				_rocks.clear()
			if _broken >= _break_cap and m.module_name != "Reactor":
				continue
			_broken += 1
			BaseManager.break_module_with_fx(m, true)
	if player != null and player.global_position.distance_to(pos) <= RADIUS:
		Hazards.hit_player()
	Field.on_meteor_impact(pos)
	var near := 1.0
	if player != null:
		near = clampf(1.0 - player.global_position.distance_to(pos) / 900.0, 0.25, 1.0)
	Hazards.shake(26.0 * near)
	var light := PointLight2D.new()
	light.texture = Polish.soft_tex
	light.texture_scale = RADIUS / 40.0
	light.color = Color(1.0, 0.5, 0.18)
	light.energy = 2.2
	light.global_position = pos + Vector2(0, -10)
	add_child(light)
	var flames: Array[Vector2] = []
	for k in 5:
		var a := TAU * k / 5.0 + randf() * 0.6
		flames.append((Vector2(cos(a) * randf_range(0.2, 0.55) * RADIUS, sin(a) * randf_range(0.08, 0.25) * RADIUS)).snapped(Vector2(PX, PX)))
	flames.append(Vector2.ZERO)
	flames.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.y < b.y)
	var fires: Array = []
	for off in flames:
		var sf := ShaderFire.new()
		var big: bool = off == Vector2.ZERO
		sf.size = Vector2(RADIUS * 0.6, RADIUS * 0.85) if big else Vector2(RADIUS * 0.38, RADIUS * 0.55)
		sf.position = pos + off
		sf.z_as_relative = false
		sf.z_index = 255
		add_child(sf)
		sf.fade_in(0.25 + randf() * 0.15)
		fires.append(sf)
	_spots.append({"pos": pos, "age": 0.0, "light": light, "flames": flames, "fires": fires, "out": false, "clip": clip})
	if GameSettings.particles_enabled():
		for k in 14:
			var a := randf() * TAU
			var sp := randf_range(120, 300)
			_bits.append({"pos": pos, "vel": Vector2(cos(a) * sp, sin(a) * sp * 0.55 - 160.0), "life": randf_range(0.45, 0.8), "age": 0.0, "kind": "rock", "clip": clip})
		for k in 10:
			var a := TAU * k / 10.0
			_bits.append({"pos": pos, "vel": Vector2(cos(a), sin(a) * 0.55) * randf_range(90, 150), "life": randf_range(0.5, 0.8), "age": 0.0, "kind": "dust", "clip": clip})

## Rocks alternate: every other one hunts the player, most of the rest go for machines (never aimed at
## the reactor). Candidates near the last few impacts are rerolled so the shower spreads over the base.
func _target(player: Node2D) -> Vector2:
	var best := _pick(player)
	for i in 20:
		var ok := true
		for r in _recent:
			if r.distance_to(best) < SPREAD:
				ok = false
				break
		if ok:
			break
		best = _pick(player)
	best = _keep_in(best)
	_recent.append(best)
	if _recent.size() > 6:
		_recent.pop_front()
	return best

## Rocks only ever land on walkable station floor: anything off the floor snaps to the nearest floor cell.
## The only two places a rock can land: on the floor inside the hull, or on open ground outside. A target inside is
## pulled in from the walls, one that would hit the roof of the base is moved to the ground in front of it.
func _keep_in(p: Vector2) -> Vector2:
	if _room.size == Vector2.ZERO:
		return p
	var world := get_tree().current_scene
	if p.x < OUTSIDE_X:
		var inner := _room.grow_individual(-WALL_GAP.x, -WALL_GAP.y, -WALL_GAP.x, -WALL_GAP.y)
		return p.clamp(inner.position, inner.end)
	if "FACILITY_SOLID" in world:
		for r: Rect2 in world.FACILITY_SOLID:
			var roof := Rect2(world.FACILITY_AT + r.position * 4.0, r.size * 4.0).grow(CRATER.y * 0.5)
			if roof.has_point(p):
				p.y = roof.end.y
	return p

func _pick(player: Node2D) -> Vector2:
	if player != null and player.is_outside:
		# out on the surface the sky isn't safe either: rocks hunt you and the garden
		var roll := remaining % 3
		if roll == 1:
			var pv: Vector2 = player.velocity if "velocity" in player else Vector2.ZERO
			return player.global_position + pv * 0.4 + Vector2(randf_range(-40, 40), randf_range(-40, 40))
		var plots := get_tree().get_nodes_in_group("garden_plot")
		if roll == 2 and (plots.is_empty() or randf() < 0.6):
			return player.global_position + Vector2.from_angle(randf() * TAU) * randf_range(120.0, 460.0)
		if roll == 2:
			return (plots.pick_random() as Node2D).call("center") + Vector2(randf_range(-20, 20), randf_range(-14, 14))
	if player != null and not player.is_outside and remaining % 3 == 1:
		var v: Vector2 = player.velocity if "velocity" in player else Vector2.ZERO
		return player.global_position + v * 0.4 + Vector2(randf_range(-20, 20), randf_range(-20, 20))
	var mods := BaseManager.active_modules.filter(func(m): return is_instance_valid(m) and not m.is_constructing \
		and not m.is_broken and m.module_name != "Reactor")
	if not mods.is_empty() and randf() < 0.5:
		var m: BaseModule = mods.pick_random()
		var half := m.get_half_size() * 0.6
		return m.get_center() + Vector2(randf_range(-half.x, half.x), randf_range(-half.y, half.y))
	if _room.size != Vector2.ZERO:
		return _room.position + _room.size * Vector2(randf(), randf())
	return Vector2(560, 380) + Vector2.RIGHT.rotated(randf() * TAU) * randf_range(60, 300)

## Walkable station floor cells around the reactor (so rocks never land in walls or outside).
func _rock_pos(r: Dictionary) -> Vector2:
	var k: float = clampf(r.t / FALL, 0.0, 1.0)
	return (r.pos as Vector2) + FROM * (1.0 - k * k)

# ------------------------------------------------------------------ drawing (air layer)
func _draw() -> void:
	var glow := Color(1.7, 1.5, 1.3)
	var mtex := PixelKit.tex("meteor")
	var mglow := PixelKit.tex("meteor_glow")
	var ftex := PixelKit.tex("fire")
	# burning craters: flames are ShaderFire children (see _impact); the old sprite path is off
	if false and ftex != null:
		for s in _spots:
			if s.age >= FIRE_SECONDS:
				continue
			var k := clampf(minf(s.age / 0.2, (FIRE_SECONDS - s.age) / 0.7), 0.0, 1.0)
			var i := 0
			for off: Vector2 in s.flames:
				var f := int(_t * 12.0 + i * 2) % 6
				var sc := (1.0 if off == Vector2.ZERO else 0.75) * (0.4 + 0.6 * k)
				var w := snappedf(10.0 * PX * sc, PX)
				var h := snappedf(14.0 * PX * sc, PX)
				var base: Vector2 = (s.pos + off).snapped(Vector2(PX, PX))
				draw_texture_rect_region(ftex, Rect2(base.x - w * 0.5, base.y - h + PX, w, h), Rect2(f * 10, 0, 10, 14), Color(glow.r, glow.g, glow.b, k))
				i += 1
	# debris, dust and embers
	for b in _bits:
		if b.has("clip") and b.clip.size != Vector2.ZERO and not b.clip.has_point(b.pos):
			continue
		var a: float = 1.0 - b.age / b.life
		match str(b.kind):
			"rock":
				PixelKit.px(self, b.pos, Color(0.27, 0.29, 0.38, a), PX * 2.0)
				PixelKit.px(self, b.pos + Vector2(-PX, -PX), Color(0.45, 0.48, 0.6, a))
			"dust":
				PixelKit.px(self, b.pos, Color(0.55, 0.36, 0.38, a * 0.7), PX * (2.0 + 2.0 * b.age / b.life))
			_:
				PixelKit.px(self, b.pos, Color(1.6, 1.0, 0.4, a))
	# falling rocks with an ember trail
	for r in _rocks:
		var k: float = clampf(r.t / FALL, 0.0, 1.0)
		var p := _rock_pos(r)
		var dir := (FROM * -2.0 * k).normalized() if k > 0.01 else -FROM.normalized()
		for j in TRAIL:
			var q := p - dir * (j * ROCK_PX * 0.14 + ROCK_PX * 0.3)
			var tk := 1.0 - float(j) / TRAIL
			var c := Color(1.8, 1.25, 0.5, tk) if j < 4 else Color(1.4, 0.55, 0.22, tk * 0.8)
			PixelKit.px(self, q + Vector2(sin(j * 1.7 + _t * 30.0) * 5.0, 0), c, PX * (6.0 if j < 3 else (4.0 if j < 8 else 2.0)))
		if mtex != null:
			var f := (int(_t * 10.0) + int(r.frame_off)) % 4
			var sz := snappedf(ROCK_PX * (0.75 + 0.25 * k), PX)
			var rect := Rect2((p - Vector2(sz, sz) * 0.5).snapped(Vector2(PX, PX)), Vector2(sz, sz))
			draw_texture_rect_region(mtex, rect, Rect2(f * 16, 0, 16, 16))
			if mglow != null:
				draw_texture_rect_region(mglow, rect, Rect2(f * 16, 0, 16, 16), glow)
	# impact flash + shockwave
	for s in _spots:
		if s.age < 0.12:
			PixelKit.disc(self, s.pos, RADIUS * (0.6 + s.age * 4.0), Color(1.9, 1.6, 1.1, 1.0 - s.age / 0.12), s.clip)
		if s.age < 0.45:
			var k: float = s.age / 0.45
			PixelKit.ring(self, s.pos, RADIUS * (0.6 + 1.3 * k), Color(1.6, 1.2, 0.8, (1.0 - k) * 0.9), 0.0, false, s.clip)

## Ground layer: target rings, fall shadows, craters. Sits just above the floor tiles,
## under machines and the astronaut.
class Ground extends Node2D:
	var shower: MeteorShower

	func _ready() -> void:
		z_as_relative = false
		z_index = -1
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

	func _draw() -> void:
		if shower == null:
			return
		var t := shower._t
		var crater := PixelKit.tex("crater")
		var crater_glow := PixelKit.tex("crater_glow")
		for s in shower._spots:
			if crater == null:
				break
			var fade := clampf((SCORCH_SECONDS - s.age) / 1.5, 0.0, 1.0)
			var r := Rect2((s.pos - CRATER * 0.5).snapped(Vector2(PX, PX)), CRATER.snapped(Vector2(PX, PX)))
			draw_texture_rect(crater, r, false, Color(1, 1, 1, fade))
			if crater_glow != null:
				var heat := clampf(1.0 - s.age / (FIRE_SECONDS + 2.0), 0.0, 1.0)
				draw_texture_rect(crater_glow, r, false, Color(1.8, 1.4, 1.0, heat * (0.75 + 0.25 * sin(t * 9.0 + s.pos.y))))
		for rk in shower._rocks:
			var k: float = clampf(rk.t / FALL, 0.0, 1.0)
			var p: Vector2 = rk.pos
			var blink := 0.65 + 0.35 * (1.0 if fmod(t, 0.24) < 0.12 else 0.0)
			# danger zone fill, then the exact damage radius, then the shrinking timer ring
			PixelKit.disc(self, p, RADIUS, Color(1.0, 0.12, 0.05, 0.10 + 0.12 * k), rk.clip)
			PixelKit.ring(self, p, RADIUS, Color(RED.r, RED.g, RED.b, blink), t * 10.0, true, rk.clip)
			PixelKit.ring(self, p, RADIUS - PX, Color(0.35, 0.05, 0.05, 0.6), 0.0, false, rk.clip)
			PixelKit.ring(self, p, maxf(PX * 2.0, RADIUS * (1.0 - k)), Color(AMBER.r * 1.3, AMBER.g * 1.3, AMBER.b * 1.3, 0.9), 0.0, false, rk.clip)
			# shadow of the incoming rock grows as it gets closer
			PixelKit.disc(self, p + Vector2(0, 8), RADIUS * (0.08 + 0.3 * k), Color(0, 0, 0, 0.25 + 0.35 * k))
			PixelKit.px(self, p, Color(1.5, 0.6, 0.3, blink), PX * 2.0)

## Attached to the astronaut while burning (shader flames that fade in/out) or dazed after a hit (orbiting sparks).
class PlayerFx extends Node2D:
	var t := 0.0
	var _fires: Array = []
	var _burning := false
	func _ready() -> void:
		z_index = 6
		texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	func _process(d: float) -> void:
		t += d
		var burning := Hazards.burn_left > 0.0
		if burning and not _burning:
			for k in 3:
				var sf := ShaderFire.new()
				sf.candle = true
				sf.force_pixel = true   # the pixel candle flame reads best on the sprite at every quality
				sf.size = Vector2(36, 60) if k == 1 else Vector2(26, 40)
				sf.position = Vector2((k - 1) * 13.0, 14.0 - (k % 2) * 16.0)
				add_child(sf)
				sf.fade_in(0.25)
				_fires.append(sf)
		elif not burning and _burning:
			for sf in _fires:
				if is_instance_valid(sf):
					sf.fade_out(0.5)
			_fires.clear()
		_burning = burning
		if not burning and Hazards.slow_left <= 0.0 and _fires.is_empty() and get_child_count() == 0:
			queue_free()
		queue_redraw()
	func _draw() -> void:
		if Hazards.burn_left > 0.0:
			if fmod(t, 0.3) < 0.15:
				PixelKit.px(self, Vector2(sin(t * 7.0) * 12.0, -40.0 - fmod(t * 40.0, 20.0)), Color(1.8, 1.0, 0.4))
		if Hazards.slow_left > 0.0:
			for k in 3:
				var a := t * 5.0 + TAU * k / 3.0
				var p := Vector2(cos(a) * 20.0, -44.0 + sin(a) * 6.0)
				var c := Color(1.6, 1.4, 0.6) if sin(a) > 0.0 else Color(0.9, 0.7, 0.3)
				PixelKit.px(self, p, c)
				PixelKit.px(self, p + Vector2(PX, 0), Color(c, 0.5))
