class_name QuizPhaseState
extends State
## Base des phases du quiz (serveur uniquement). Chaque phase décide quoi faire des
## réponses et des choix de cible qu'elle reçoit.

var quiz: AbsurdQuiz:
	get:
		return owner as AbsurdQuiz

var duration: float = 0.0
var time: float = 0.0


## Un joueur a choisi la proposition [param slot] pour la question [param serial].
func on_answer(_peer_id: int, _serial: int, _slot: int) -> void:
	pass


## Un joueur a désigné [param target] pour lui faire perdre une vie.
func on_target(_peer_id: int, _target: int) -> void:
	pass
