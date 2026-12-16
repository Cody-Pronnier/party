class_name RopeBotBrain
extends Node
## IA d'un joueur de « Tire-Corde ». N'existe que sur le serveur.
##
## Chacun tire sur son rayon : toute la stratégie tient dans le *quand* tirer.
##  - en danger (près de la fosse, ou entraîné par l'anneau) : tire à fond et donne des coups secs ;
##  - un adversaire est au bord : tire et donne des coups secs pour l'achever ;
##  - sinon tire tant qu'il reste de l'endurance au-dessus d'un seuil, et souffle en dessous.
## Les profils jouent sur les réflexes, la gestion de l'endurance et l'usage des coups secs.

class Profile:
	var think_time: float
	var rest_below: float ## Souffle (sans danger) sous cette endurance.
	var resume_above: float ## Reprend l'attaque au-dessus de cette endurance.
	var finish_margin: float ## Adversaire à moins de cette distance de la fosse = on achève.
	var panic_margin: float ## Soi-même à moins de cette distance = danger.
	var yank_skill: float ## Probabilité d'utiliser le coup sec quand il le faut.
	var smart_recover: bool ## Garde une réserve plutôt que de tirer jusqu'à l'épuisement.
	var opportunist: bool ## Attaque quand un adversaire est épuisé.
	var lapse: float ## Probabilité de « décrocher » (ne pas tirer) à une réflexion.
	var footwork: float ## Usage du pas de côté (viser, esquiver), 0 = jamais.

	func _init(p_think: float, p_rest: float, p_resume: float, p_finish: float, p_panic: float,
			p_yank: float, p_recover: bool, p_opportunist: bool, p_lapse: float, p_footwork: float) -> void:
		think_time = p_think
		rest_below = p_rest
		resume_above = p_resume
		finish_margin = p_finish
		panic_margin = p_panic
		yank_skill = p_yank
		smart_recover = p_recover
		opportunist = p_opportunist
		lapse = p_lapse
		footwork = p_footwork


var _puller: RopePuller
var _game: RopePit
var _profile: Profile
var _rng := RandomNumberGenerator.new()
var _think_left: float = 0.0
var _direction: Vector2 = Vector2.ZERO
var _resting: bool = false


static func profile_for(difficulty: PlayerInfo.BotDifficulty) -> Profile:
	match difficulty:
		PlayerInfo.BotDifficulty.EASY:
			return Profile.new(0.4, 0.0, 0.0, 0.5, 0.8, 0.25, false, false, 0.3, 0.0)
		PlayerInfo.BotDifficulty.HARD:
			return Profile.new(0.1, 8.0, 22.0, 1.3, 1.0, 1.0, true, true, 0.0, 1.0)
	return Profile.new(0.22, 15.0, 50.0, 0.9, 0.9, 0.6, true, false, 0.12, 0.5)


func setup(puller: RopePuller, game: RopePit, difficulty: PlayerInfo.BotDifficulty) -> void:
	_puller = puller
	_game = game
	_profile = profile_for(difficulty)
	_rng.randomize()
	_think_left = _rng.randf_range(0.1, 0.4)


func _physics_process(delta: float) -> void:
	if not _game.is_running or not _puller.controls_enabled or _puller.is_out:
		_puller.input.move_direction = Vector2.ZERO
		return
	_think_left -= delta
	if _think_left <= 0.0:
		_think_left = _profile.think_time * _rng.randf_range(0.8, 1.2)
		_think()
	_puller.input.move_direction = _direction


func _think() -> void:
	var rope := _puller.rope_direction()
	var my_margin := _game.pit_margin(_puller.flat_position())
	var dragged := -_game.knot_velocity().dot(rope) # > 0 : l'anneau s'éloigne de moi.
	var danger := my_margin < _profile.panic_margin or (dragged > 0.4 and my_margin < _profile.panic_margin + 1.0)
	var target_margin := _weakest_margin()

	if _puller.stamina < _profile.rest_below:
		_resting = true
	elif _puller.stamina > _profile.resume_above:
		_resting = false

	var opening := _profile.opportunist and _puller.stamina > 35.0 and _opponent_exhausted(rope)
	var pull := false
	if danger or target_margin < _profile.finish_margin or opening:
		pull = true
	elif dragged > 0.25 and not (_profile.smart_recover and _puller.stamina < _profile.rest_below):
		pull = true # On perd du terrain : on résiste (sauf s'il faut garder une réserve).
	else:
		pull = not _resting
	if pull and _rng.randf() < _profile.lapse:
		pull = false
	_direction = (rope if pull else Vector2.ZERO) + _sidestep(danger, dragged)

	var wants_yank := danger or target_margin < _profile.finish_margin or opening
	if wants_yank and _puller.can_yank() and _rng.randf() < _profile.yank_skill:
		_puller.input.move_direction = rope
		_puller.input.press_action(&"action_primary")


## Un adversaire épuisé plutôt en face (c'est lui que l'on entraîne en tirant).
func _opponent_exhausted(rope: Vector2) -> bool:
	for other in _game.get_pullers():
		if other != _puller and not other.is_out and other.exhausted and other.rope_direction().dot(rope) < -0.3:
			return true
	return false


func _weakest_margin() -> float:
	var best := INF
	for other in _game.get_pullers():
		if other != _puller and not other.is_out:
			best = minf(best, _game.pit_margin(other.flat_position()))
	return best


## Pas de côté : en danger, se mettre de biais par rapport au mouvement de l'anneau (on est
## moins entraîné) ; sinon se placer face à l'adversaire le plus proche de la fosse.
func _sidestep(danger: bool, dragged: float) -> Vector2:
	if _profile.footwork <= 0.0 or _rng.randf() > _profile.footwork:
		return Vector2.ZERO
	var tangent := Vector2.from_angle(_puller.angle).rotated(PI * 0.5)
	var side := 0.0
	if danger and dragged > 0.2:
		side = signf(_game.knot_velocity().dot(tangent))
	else:
		var target := _weakest_opponent()
		if target == null:
			return Vector2.ZERO
		var wanted := target.angle + PI
		side = clampf(angle_difference(_puller.angle, wanted) * 3.0, -1.0, 1.0)
		if absf(side) < 0.15:
			return Vector2.ZERO
	return tangent * side


func _weakest_opponent() -> RopePuller:
	var best: RopePuller = null
	var best_margin := INF
	for other in _game.get_pullers():
		if other == _puller or other.is_out:
			continue
		var margin := _game.pit_margin(other.flat_position())
		if margin < best_margin:
			best_margin = margin
			best = other
	return best
