extends PullerState
## Sur son rayon : tirer (stick à l'opposé de l'anneau) ou souffler.


func physics_update(delta: float) -> void:
	puller.update_effort(puller.wanted_direction(), delta)
