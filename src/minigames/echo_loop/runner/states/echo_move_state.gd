extends EchoRunnerState
## Déplacement libre (le dash arrive par l'action du joueur).


func physics_update(delta: float) -> void:
	runner.tick_cooldown(delta)
	runner.move_free(runner.wanted_direction(), delta)
