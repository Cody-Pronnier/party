extends FreezePhaseState
## La statue compte, dos tourné : on avance en alternant les deux touches.
## La durée est tirée au hasard pour qu'on ne puisse pas deviner le moment exact où elle se retourne.


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	time = 0.0
	duration = race.rng.randf_range(race.count_min_duration, race.count_max_duration)
	for runner in race.get_runners():
		runner.is_caught = false
		runner.last_action = &""
		runner.reset_combo()
	race.server_set_phase(FreezeRace.PHASE_COUNTING, duration)


func physics_update(delta: float) -> void:
	if not race.is_running:
		return
	time += delta
	if time >= duration:
		request_transition(FreezeRace.PHASE_WATCHING)


func on_runner_action(runner: FreezeRunner, action: StringName) -> void:
	if runner.is_caught or action == runner.last_action:
		return # Appuyer deux fois sur la même touche ne fait pas avancer.
	runner.last_action = action
	race.server_advance(runner, race.step_length)
