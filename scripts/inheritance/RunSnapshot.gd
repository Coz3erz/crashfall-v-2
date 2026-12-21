extends RefCounted
class_name RunSnapshot
## Plain-data checkpoint of a run. Holds no live nodes; everything is JSON-safe.
## Phases: "BUILD" (shop), "ROVER" (order placed, resumes at a landed crate), "SURVIVE".

const VERSION := 1
const PHASES := ["BUILD", "ROVER", "SURVIVE"]

var version: int = VERSION
var day: int = 1
var phase: String = "BUILD"
var time_left: float = 0.0
var mass_remaining: float = 0.0
var inventory: Dictionary = {}
var pending_delivery: Dictionary = {}
var equipped_loadout: Dictionary = {}   ## owned gear carried into a same-day retry
var vitals: Dictionary = {}             ## energy/o2/warmth/health/commissioning + power (display only)
var modules: Array = []                 ## [{id, type, scene, authored, pos, rot, constructing, build, broken, fix, ports}]
var wires: Array = []                   ## [{src_mod, src_port, state, dst_mod, dst_port, hand}]
var player_state: Dictionary = {}
var delivery_state: Dictionary = {}     ## {"crate": "none"|"landed", "pos": [x, y]}
var extensions: Dictionary = {}         ## namespaced future state (hazards, modes...)
var saved_unix: int = 0

func to_dict() -> Dictionary:
	return {
		"version": version, "day": day, "phase": phase, "time_left": time_left,
		"mass_remaining": mass_remaining, "inventory": inventory, "pending_delivery": pending_delivery,
		"equipped_loadout": equipped_loadout, "vitals": vitals, "modules": modules, "wires": wires,
		"player_state": player_state, "delivery_state": delivery_state, "extensions": extensions,
		"saved_unix": saved_unix,
	}

static func from_dict(d: Variant) -> RunSnapshot:
	## Returns null when the data is not a usable snapshot (wrong type, version, or ranges).
	if not (d is Dictionary):
		return null
	var s := RunSnapshot.new()
	if int(d.get("version", -1)) != VERSION:
		return null
	s.day = int(d.get("day", 0))
	s.phase = str(d.get("phase", ""))
	if s.day < 1 or s.day > 9999 or not PHASES.has(s.phase):
		return null
	s.time_left = maxf(0.0, float(d.get("time_left", 0.0)))
	s.mass_remaining = maxf(0.0, float(d.get("mass_remaining", 0.0)))
	s.inventory = _counts(d.get("inventory"))
	s.pending_delivery = _counts(d.get("pending_delivery"))
	s.equipped_loadout = _counts(d.get("equipped_loadout"))
	s.vitals = d.get("vitals") if d.get("vitals") is Dictionary else {}
	s.modules = d.get("modules") if d.get("modules") is Array else []
	s.wires = d.get("wires") if d.get("wires") is Array else []
	s.player_state = d.get("player_state") if d.get("player_state") is Dictionary else {}
	s.delivery_state = d.get("delivery_state") if d.get("delivery_state") is Dictionary else {}
	s.extensions = d.get("extensions") if d.get("extensions") is Dictionary else {}
	s.saved_unix = int(d.get("saved_unix", 0))
	if s.phase == "SURVIVE" and s.time_left <= 0.0:
		return null   # a zero-second survival state is never a valid resume point
	return s

static func _counts(v: Variant) -> Dictionary:
	var out := {}
	if v is Dictionary:
		for k in v.keys():
			out[str(k)] = maxi(0, int(v[k]))
	return out

static func vec(v: Variant, fallback := Vector2.ZERO) -> Vector2:
	if v is Array and v.size() >= 2:
		return Vector2(float(v[0]), float(v[1]))
	return fallback

static func arr(v: Vector2) -> Array:
	return [snappedf(v.x, 0.01), snappedf(v.y, 0.01)]
