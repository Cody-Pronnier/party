extends EchoRunnerState
## Dash : courte pointe de vitesse dans la direction demandée (ou celle du regard).

var _left: float = 0.0
var _direction: Vector3 = Vector3.ZERO


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	_left = runner.dash_time
	var wanted := runner.wanted_direction()
	if wanted == Vector3.ZERO:
		wanted = Vector3(-sin(runner.facing), 0.0, -cos(runner.facing))
	_direction = wanted.normalized()
	runner.start_dash()


func physics_update(delta: float) -> void:
	_left -= delta
	runner.dash_step(_direction, delta)
	if _left <= 0.0:
		runner.dashing = false
		state_machine.transition_to(EchoRunner.STATE_MOVE)
