extends FreezePhaseState
## « Soleil ! » : la statue regarde. Le moindre pas (après un court délai de grâce, qui
## absorbe aussi la latence réseau) est puni, et chacun doit taper sa combinaison de
## touches avant la fin du délai pour prouver qu'il est bien immobile.

var _deadline_passed: bool = false


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	time = 0.0
	_deadline_passed = false
	duration = race.rng.randf_range(race.watch_min_duration, race.watch_max_duration)
	race.server_set_phase(FreezeRace.PHASE_WATCHING, duration)
	for runner in race.get_runners():
		race.server_give_combo(runner)


func physics_update(delta: float) -> void:
	if not race.is_running:
		return
	time += delta
	if not _deadline_passed and time >= race.combo_time:
		_deadline_passed = true
		for runner in race.get_runners():
			if not runner.combo_done and not runner.is_caught:
				race.server_catch(runner)
	if time >= duration:
		request_transition(FreezeRace.PHASE_COUNTING)


func on_runner_action(runner: FreezeRunner, _action: StringName) -> void:
	if time > race.move_grace and not runner.is_caught:
		race.server_catch(runner)


func on_combo_input(runner: FreezeRunner, letter: String, pad: int) -> void:
	if runner.is_caught or runner.combo_done or _deadline_passed or runner.combo_letters.is_empty():
		return
	var step := runner.combo_step
	var correct := (letter != "" and runner.combo_letters[step] == letter) \
			or (pad >= 0 and runner.combo_pads[step] == pad)
	# Une erreur oblige à recommencer la combinaison depuis le début.
	runner.combo_step = step + 1 if correct else 0
	runner.combo_done = runner.combo_step >= runner.combo_letters.size()
	race.server_combo_progress(runner, correct)
