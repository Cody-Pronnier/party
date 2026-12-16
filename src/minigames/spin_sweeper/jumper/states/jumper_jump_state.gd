extends JumperState
## En l'air : impossible de se baisser ou de ressauter avant d'avoir atterri.


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	jumper.ducking = false
	jumper.vertical_speed = jumper.jump_speed


func physics_update(delta: float) -> void:
	jumper.vertical_speed -= jumper.gravity * delta
	jumper.height += jumper.vertical_speed * delta
	jumper.move_planar(delta, jumper.air_control)
	if jumper.height <= 0.0:
		jumper.height = 0.0
		request_transition(SweepJumper.STATE_DUCK if jumper.wants_duck() else SweepJumper.STATE_STAND)
