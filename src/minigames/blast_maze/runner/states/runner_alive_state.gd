extends RunnerState
## En jeu : se déplace dans les couloirs (la pose de bombe arrive par l'action du joueur).


func physics_update(delta: float) -> void:
	if runner.stun_left > 0.0:
		runner.stun_left -= delta
		runner.moving = false
		return
	runner.move_on_grid(runner.wanted_direction(), delta)
