extends PullerState
## Tombé dans la fosse : spectateur.


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	puller.controls_enabled = false
	puller.moving = false
	puller.pulling = false
	puller.effort = 0.0
	puller.is_out = true
