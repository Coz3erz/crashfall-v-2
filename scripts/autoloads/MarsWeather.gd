extends Node
## Flavour line shown on the supply request sheet. (Was an online lookup; now fully offline.)

signal updated
const LINES := [
	"Rover battery nominal. Weather: dust, then more dust.",
	"Comms window open. Keep the order light, the rover is tired.",
	"Wind from the south. Tie everything down.",
	"Night temps falling. Whatever you do, keep the heater fed.",
]
var status_text := ""

func _ready() -> void:
	status_text = LINES[randi() % LINES.size()]
