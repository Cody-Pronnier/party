extends QuizPhaseState
## Le plus rapide choisit qui perd une vie. Sans choix dans le temps imparti (ou s'il n'y a
## qu'un adversaire), la cible est désignée automatiquement.

var _chooser: int = 0
var _done: bool = false


func enter(_previous_state: StringName, data: Dictionary) -> void:
	time = 0.0
	_done = false
	_chooser = data.chooser
	if quiz.target_candidates(_chooser).size() <= 1:
		duration = 0.9 # Juste le temps de voir qui a trouvé.
	else:
		duration = quiz.target_time
		quiz.server_open_target_choice(_chooser, duration)


func physics_update(delta: float) -> void:
	if not quiz.is_running:
		return
	time += delta
	if time >= duration:
		_apply(quiz.auto_target(_chooser))


func on_target(peer_id: int, target: int) -> void:
	if peer_id == _chooser and target in quiz.target_candidates(_chooser):
		_apply(target)


func _apply(target: int) -> void:
	if _done:
		return
	_done = true
	if target == 0 or not quiz.server_hit(_chooser, target):
		request_transition(AbsurdQuiz.PHASE_REVEAL, { "duration": quiz.reveal_time })
