class_name SumoBotBrain
extends Node
## IA d'un cavalier contrôlé par l'ordinateur. N'existe que sur le serveur.
##
## Elle « appuie » sur les mêmes commandes qu'un joueur ([PlayerInput]) : le cavalier
## n'a aucune logique spécifique aux bots. À chaque réflexion (plus fréquente en
## difficile), elle choisit par ordre de priorité :
##   1. esquiver un adversaire qui bondit vers elle ;
##   2. près du bord : charger l'adversaire qui lui barre la route du centre, sinon y revenir ;
##   3. se placer « derrière » sa cible (côté centre) puis bondir pour la pousser vers le vide.

## Réglages d'une difficulté.
class Profile:
	var think_time: float ## Délai entre deux décisions (temps de réaction).
	var aim_noise: float ## Imprécision du bond (radians, écart-type).
	var edge_margin: float ## Distance au bord à partir de laquelle on se replie.
	var dash_range: float ## Distance max. pour tenter un bond sur la cible.
	var dodge_chance: float
	var counter_chance: float ## Chance de charger un adversaire qui nous coince au bord.
	var caution: float ## Chance de renoncer à un bond qui nous ferait tomber.
	var smart_targeting: bool ## Vise ceux qui sont près du bord et attend d'être bien placé.

	func _init(p_think: float, p_noise: float, p_margin: float, p_range: float,
			p_dodge: float, p_counter: float, p_caution: float, p_smart: bool) -> void:
		think_time = p_think
		aim_noise = p_noise
		edge_margin = p_margin
		dash_range = p_range
		dodge_chance = p_dodge
		counter_chance = p_counter
		caution = p_caution
		smart_targeting = p_smart

## Distance à laquelle le bot cherche à se placer derrière sa cible.
const ATTACK_OFFSET: float = 2.5
const THREAT_DISTANCE: float = 6.0

var _rider: SumoRider
var _minigame: SumoJoust
var _profile: Profile
var _target: SumoRider
var _think_left: float = 0.0
var _rng := RandomNumberGenerator.new()


static func profile_for(difficulty: PlayerInfo.BotDifficulty) -> Profile:
	match difficulty:
		PlayerInfo.BotDifficulty.EASY:
			return Profile.new(0.45, 0.5, 1.5, 3.2, 0.1, 0.2, 0.4, false)
		PlayerInfo.BotDifficulty.HARD:
			return Profile.new(0.12, 0.08, 2.6, 4.8, 0.85, 0.9, 1.0, true)
	return Profile.new(0.25, 0.22, 2.0, 4.2, 0.45, 0.5, 0.8, false)


func setup(rider: SumoRider, minigame: SumoJoust, difficulty: PlayerInfo.BotDifficulty) -> void:
	_rider = rider
	_minigame = minigame
	_profile = profile_for(difficulty)
	_rng.randomize()
	# Désynchronise les bots entre eux pour qu'ils ne réagissent pas tous à la même frame.
	_think_left = _rng.randf_range(0.0, _profile.think_time)


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	if not _rider.controls_enabled or _rider.is_eliminated:
		_set_wish(Vector3.ZERO)
		return
	_think_left -= delta
	if _think_left > 0.0:
		return
	_think_left = _profile.think_time * _rng.randf_range(0.7, 1.3)
	_think()


func _think() -> void:
	var position := _flat(_rider.global_position)
	var radius := _minigame.get_arena_radius()

	# 1. Un adversaire bondit vers nous : pas de côté, en restant du côté du centre.
	var threat := _find_threat(position)
	if threat and _rng.randf() < _profile.dodge_chance:
		var away := (position - _flat(threat.global_position)).normalized()
		var side := Vector3(-away.z, 0.0, away.x)
		if side.dot(-position) < 0.0:
			side = -side
		_set_wish(side)
		return

	# 2. Trop près du bord (ou en train d'y glisser : sur la glace on raisonne
	#    sur la position où l'on finira de freiner).
	if _predict_stop(position).length() > radius - _profile.edge_margin:
		var toward_center := -position.normalized()
		# Celui qui nous barre la route est repoussé vers l'intérieur : bond sans risque.
		var blocker := _find_blocker(position, toward_center)
		if blocker and _rider.can_dash() and _rng.randf() < _profile.counter_chance:
			_dash_towards(position, blocker)
			return
		_set_wish(toward_center)
		return

	# 3. Attaque.
	_target = _pick_target(position)
	if _target == null:
		_set_wish(-position * 0.2)
		return
	var target_position := _flat(_target.global_position)
	var to_target := target_position - position
	var outward := target_position.normalized() if target_position.length() > 0.5 else to_target.normalized()
	var well_placed := to_target.normalized().dot(outward) > 0.3 or not _profile.smart_targeting

	if to_target.length() < _profile.dash_range and well_placed and _rider.can_dash():
		var direction := _aim(to_target)
		if _is_dash_safe(position, direction, radius) or _rng.randf() > _profile.caution:
			_dash(direction)
			return

	var attack_point := target_position - outward * ATTACK_OFFSET
	var to_attack_point := attack_point - position
	_set_wish(to_attack_point.normalized() if to_attack_point.length() > 0.5 else to_target.normalized())


func _pick_target(position: Vector3) -> SumoRider:
	var radius := _minigame.get_arena_radius()
	var best: SumoRider = null
	var best_score := INF
	for other in _minigame.get_alive_riders():
		if other == _rider:
			continue
		var other_position := _flat(other.global_position)
		var score := position.distance_to(other_position)
		# Les bots malins visent en priorité ceux qui sont déjà près du bord.
		if _profile.smart_targeting:
			score -= other_position.length() / radius * 4.0
		# Un peu de constance : on garde sa cible actuelle si elle reste intéressante.
		if other == _target:
			score -= 1.5
		if score < best_score:
			best_score = score
			best = other
	return best


func _find_threat(position: Vector3) -> SumoRider:
	for other in _minigame.get_alive_riders():
		if other == _rider or not other.is_dashing:
			continue
		var from_other := position - _flat(other.global_position)
		if from_other.length() < THREAT_DISTANCE and other.get_facing().dot(from_other.normalized()) > 0.75:
			return other
	return null


## Adversaire à portée de bond, situé entre nous et le centre.
func _find_blocker(position: Vector3, toward_center: Vector3) -> SumoRider:
	for other in _minigame.get_alive_riders():
		if other == _rider:
			continue
		var to_other := _flat(other.global_position) - position
		if to_other.length() < _profile.dash_range and to_other.normalized().dot(toward_center) > 0.5:
			return other
	return null


func _dash_towards(position: Vector3, other: SumoRider) -> void:
	_dash(_aim(_flat(other.global_position) - position))


func _dash(direction: Vector3) -> void:
	# La direction doit être posée AVANT l'appui : le bond la lit à son déclenchement.
	_set_wish(direction)
	_rider.input.press_action(&"action_primary")


func _aim(to_target: Vector3) -> Vector3:
	return to_target.normalized().rotated(Vector3.UP, _rng.randfn(0.0, _profile.aim_noise))


func _is_dash_safe(position: Vector3, direction: Vector3, radius: float) -> bool:
	# Bond + glissade résiduelle en contre-braquant (vitesse de sortie ≈ 30 % du bond).
	var exit_speed := _rider.dash_speed * 0.3
	var dash_distance := _rider.dash_speed * _rider.dash_duration \
			+ exit_speed * exit_speed / (2.0 * _rider.acceleration) + 0.5
	return (position + direction * dash_distance).length() < radius - 0.5


## Position où le cavalier s'arrêterait en freinant maintenant (distance v² / 2a).
func _predict_stop(position: Vector3) -> Vector3:
	var velocity := _flat(_rider.velocity)
	return position + velocity * (velocity.length() / (2.0 * _rider.acceleration))


func _set_wish(direction: Vector3) -> void:
	var wish := direction.limit_length(1.0)
	_rider.input.move_direction = Vector2(wish.x, wish.z)


func _flat(vector: Vector3) -> Vector3:
	return Vector3(vector.x, 0.0, vector.z)
