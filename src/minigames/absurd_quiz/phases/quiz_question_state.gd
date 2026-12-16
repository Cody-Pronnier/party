extends QuizPhaseState
## Une question est posée. La première bonne réponse l'emporte ; une mauvaise réponse
## bloque son auteur jusqu'à la question suivante.

var _answered: Dictionary[int, bool] = {}


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	time = 0.0
	duration = quiz.question_time
	_answered.clear()
	quiz.server_ask_question()


func physics_update(delta: float) -> void:
	if not quiz.is_running:
		return
	time += delta
	if time >= duration:
		_nobody()


func on_answer(peer_id: int, serial: int, slot: int) -> void:
	if serial != quiz.question_serial or _answered.has(peer_id) or not quiz.is_alive(peer_id):
		return
	_answered[peer_id] = true
	var correct := slot == quiz.correct_slot
	quiz.server_answer_result(peer_id, slot, correct)
	if correct:
		request_transition(AbsurdQuiz.PHASE_TARGET, { "chooser": peer_id })
	elif quiz.alive_players().all(func(p: int) -> bool: return _answered.has(p)):
		_nobody()


func _nobody() -> void:
	quiz.server_nobody()
	request_transition(AbsurdQuiz.PHASE_REVEAL, { "duration": quiz.reveal_time + 0.4 })
