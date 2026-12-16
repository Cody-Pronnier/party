extends EchoRunnerState
## Rattrapé par un écho : spectateur.


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	runner.controls_enabled = false
	runner.moving = false
	runner.dashing = false
	runner.velocity = Vector3.ZERO
	runner.is_out = true
