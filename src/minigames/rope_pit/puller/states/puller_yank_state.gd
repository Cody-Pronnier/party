extends PullerState
## Coup sec : on se fige un court instant, l'anneau reçoit une impulsion vers soi.

var _left: float = 0.0


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	_left = puller.yank_time
	puller.moving = false
	puller.game.server_yank(puller)


func physics_update(delta: float) -> void:
	_left -= delta
	puller.update_effort(puller.rope_direction(), delta)
	if _left <= 0.0:
		state_machine.transition_to(RopePuller.STATE_ACTIVE)
