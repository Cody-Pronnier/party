extends RunnerState
## Soufflé par une explosion : spectateur.


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	runner.controls_enabled = false
	runner.moving = false
	runner.is_out = true
