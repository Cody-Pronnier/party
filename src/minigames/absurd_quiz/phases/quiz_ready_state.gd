extends QuizPhaseState
## « 3, 2, 1… » : courte préparation avant chaque question.


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	time = 0.0
	duration = quiz.ready_time
	if quiz.question_serial >= quiz.max_questions:
		quiz.server_finish_by_lives()
		return
	quiz.server_get_ready()


func physics_update(delta: float) -> void:
	if not quiz.is_running:
		return
	time += delta
	if time >= duration:
		request_transition(AbsurdQuiz.PHASE_QUESTION)
