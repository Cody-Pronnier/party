extends QuizPhaseState
## Courte pause pour lire le résultat avant la question suivante.


func enter(_previous_state: StringName, data: Dictionary) -> void:
	time = 0.0
	duration = data.get("duration", quiz.reveal_time)


func physics_update(delta: float) -> void:
	if not quiz.is_running:
		return
	time += delta
	if time >= duration:
		request_transition(AbsurdQuiz.PHASE_READY)
