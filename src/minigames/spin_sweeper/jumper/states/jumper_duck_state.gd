extends JumperState
## Baissé tant que la touche est maintenue. On peut sauter directement depuis cette position.


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	jumper.ducking = true


func exit() -> void:
	jumper.ducking = false


func physics_update(delta: float) -> void:
	jumper.move_planar(delta, 1.0)
	if jumper.consume_jump():
		request_transition(SweepJumper.STATE_JUMP)
	elif not jumper.wants_duck():
		request_transition(SweepJumper.STATE_STAND)
