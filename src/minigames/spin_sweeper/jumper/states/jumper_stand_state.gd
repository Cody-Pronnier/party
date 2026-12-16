extends JumperState
## Debout, prêt à sauter ou à se baisser.


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	jumper.ducking = false


func physics_update(delta: float) -> void:
	jumper.move_planar(delta, 1.0)
	if jumper.consume_jump():
		request_transition(SweepJumper.STATE_JUMP)
	elif jumper.wants_duck():
		request_transition(SweepJumper.STATE_DUCK)
