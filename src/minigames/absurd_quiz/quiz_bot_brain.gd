class_name QuizBotBrain
extends Node
## IA d'un joueur du quiz. N'existe que sur le serveur.
## Elle « lit » la question pendant un temps aléatoire puis répond, juste ou non selon
## sa précision. Les symboles demandent plus de temps et sont plus piégeux.

class Profile:
	var answer_time: float ## Temps de réponse moyen (questions texte).
	var accuracy: float
	var smart_targeting: bool ## Vise le joueur qui a le plus de vies (sinon au hasard).

	func _init(p_time: float, p_accuracy: float, p_smart: bool) -> void:
		answer_time = p_time
		accuracy = p_accuracy
		smart_targeting = p_smart

const GLYPH_SLOWDOWN: float = 1.3
const GLYPH_ACCURACY_LOSS: float = 0.08

var _peer_id: int = 0
var _quiz: AbsurdQuiz
var _profile: Profile
var _rng := RandomNumberGenerator.new()
var _answer_in: float = -1.0
var _answer_slot: int = 0
var _answer_serial: int = 0
var _target_in: float = -1.0
var _ink_delay: float = 0.0 ## Retard dû à l'encre d'un fantôme (appliqué à la prochaine réponse).


static func profile_for(difficulty: PlayerInfo.BotDifficulty) -> Profile:
	match difficulty:
		PlayerInfo.BotDifficulty.EASY:
			return Profile.new(4.6, 0.7, false)
		PlayerInfo.BotDifficulty.HARD:
			return Profile.new(2.6, 0.92, true)
	return Profile.new(3.5, 0.82, true)


func setup(peer_id: int, quiz: AbsurdQuiz, difficulty: PlayerInfo.BotDifficulty) -> void:
	_peer_id = peer_id
	_quiz = quiz
	_profile = profile_for(difficulty)
	_rng.randomize()


func on_question(serial: int, kind: int, correct_slot: int) -> void:
	_target_in = -1.0
	if not _quiz.is_alive(_peer_id):
		_answer_in = -1.0
		return
	var glyph := kind == AbsurdQuiz.Kind.GLYPH
	var mean := _profile.answer_time * (GLYPH_SLOWDOWN if glyph else 1.0)
	_answer_in = maxf(_rng.randfn(mean, mean * 0.25), 0.9) + _ink_delay
	_ink_delay = 0.0
	_answer_serial = serial
	var accuracy := _profile.accuracy - (GLYPH_ACCURACY_LOSS if glyph else 0.0)
	_answer_slot = correct_slot
	if _rng.randf() > accuracy:
		_answer_slot = (correct_slot + _rng.randi_range(1, 3)) % 4


## Taché par un fantôme : répond plus tard (à cette question, ou à la suivante).
func on_ink(seconds: float) -> void:
	if _answer_in >= 0.0:
		_answer_in += seconds
	else:
		_ink_delay = seconds


func on_target_choice(chooser: int) -> void:
	_target_in = _rng.randf_range(0.8, 1.8) if chooser == _peer_id else -1.0


func _physics_process(delta: float) -> void:
	if not _quiz.is_running:
		return
	if _answer_in >= 0.0:
		_answer_in -= delta
		if _answer_in < 0.0:
			_quiz.server_answer(_peer_id, _answer_serial, _answer_slot)
	if _target_in >= 0.0:
		_target_in -= delta
		if _target_in < 0.0:
			var candidates := _quiz.target_candidates(_peer_id)
			if candidates.is_empty():
				return
			var target := _quiz.auto_target(_peer_id) if _profile.smart_targeting \
					else candidates[_rng.randi() % candidates.size()]
			_quiz.server_pick_target(_peer_id, target)


func is_for(peer_id: int) -> bool:
	return _peer_id == peer_id
