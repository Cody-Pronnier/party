class_name BumperBotBrain
extends Node
## IA d'une auto tamponneuse. N'existe que sur le serveur.
##
## Elle suit le circuit en visant un point devant elle sur la ligne centrale (avec un léger
## décalage qui change de temps en temps), revient vers le centre quand elle frôle le bord,
## et cherche la bagarre : si un adversaire est juste devant ou à côté, surtout près du vide,
## elle braque sur lui et donne un coup de boutoir pour l'éjecter.

class Profile:
	var throttle: float ## Fraction du stick poussée en ligne droite.
	var aggression: float ## Probabilité d'aller au contact quand une cible se présente.
	var reaction: float ## Délai entre deux décisions (s).
	var edge_margin: float ## Distance au bord à partir de laquelle elle se recentre.
	var aim_error: float ## Imprécision de visée (radians).
	var corner_slowdown: float ## Fraction de gaz gardée dans les virages les plus serrés.

	func _init(p_throttle: float, p_aggression: float, p_reaction: float, p_margin: float, p_error: float, p_corner: float) -> void:
		throttle = p_throttle
		aggression = p_aggression
		reaction = p_reaction
		edge_margin = p_margin
		aim_error = p_error
		corner_slowdown = p_corner

const LOOKAHEAD: float = 5.0
const ATTACK_RANGE: float = 5.5
const BOOST_RANGE: float = 3.2
## Distance sur laquelle l'IA anticipe les virages.
const BRAKE_LOOKAHEAD: float = 7.0
## Distance parcourue par un coup de boutoir qui ne touche personne (glissade comprise).
const BOOST_TRAVEL: float = 7.5
## Pas d'attaque en tout début de course : on laisse le peloton s'étirer.
const CALM_START: float = 4.0

var _car: BumperCar
var _race: BumperRace
var _profile: Profile
var _rng := RandomNumberGenerator.new()
var _decision_left: float = 0.0
var _lane: float = 0.0
var _target: BumperCar
var _wish := Vector2.ZERO


## Un coup de boutoir raté continue tout droit : on ne le tente que s'il reste sur la piste.
func _boost_stays_on_track(from: Vector3, facing: Vector3) -> bool:
	var track := _race.track
	for distance: float in [3.0, BOOST_TRAVEL]:
		var landing := from + facing * distance
		var index := track.nearest_index(landing, _car.track_index)
		if absf(track.lateral_offset(landing, index)) > BumperTrack.HALF_WIDTH - 0.8:
			return false
	return true


static func profile_for(difficulty: PlayerInfo.BotDifficulty) -> Profile:
	match difficulty:
		PlayerInfo.BotDifficulty.EASY:
			return Profile.new(0.8, 0.25, 0.35, 1.0, 0.25, 0.5)
		PlayerInfo.BotDifficulty.HARD:
			return Profile.new(1.0, 0.75, 0.12, 1.6, 0.05, 0.62)
	return Profile.new(0.92, 0.5, 0.2, 1.3, 0.12, 0.56)


func setup(car: BumperCar, race: BumperRace, difficulty: PlayerInfo.BotDifficulty) -> void:
	_car = car
	_race = race
	_profile = profile_for(difficulty)
	_rng.randomize()


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server() or _car.is_out:
		return
	if not _car.controls_enabled or _car.finished:
		_car.input.move_direction = Vector2.ZERO
		return
	_decision_left -= delta
	if _decision_left <= 0.0:
		_decision_left = _profile.reaction * _rng.randf_range(0.8, 1.2)
		_decide()
	_car.input.move_direction = _wish


func _decide() -> void:
	var track := _race.track
	var index := _car.track_index
	var position := _car.global_position
	var offset := track.lateral_offset(position, index)
	if _rng.randf() < 0.1:
		_lane = _rng.randf_range(-1.5, 1.5)
	# Cible d'attaque : un adversaire proche, devant ou sur le côté.
	if _target and (not is_instance_valid(_target) or _target.is_out or position.distance_to(_target.global_position) > ATTACK_RANGE * 1.4):
		_target = null
	if _target == null and _race.elapsed > CALM_START:
		for other in _race.get_alive_cars():
			if other == _car:
				continue
			var to_other := other.global_position - position
			if to_other.length() > ATTACK_RANGE:
				continue
			var forward := track.direction(index)
			# Pas de demi-tour pour aller taper quelqu'un derrière soi.
			if to_other.normalized().dot(forward) < -0.2:
				continue
			var other_edge := absf(track.lateral_offset(other.global_position, other.track_index))
			var chance := _profile.aggression * (1.5 if other_edge > BumperTrack.HALF_WIDTH - 1.8 else 0.7)
			if _rng.randf() < chance:
				_target = other
				break
	var aim: Vector3
	if _target:
		# Viser un peu « derrière » la cible, côté centre de la piste, pour la pousser vers le vide.
		var target_index := _target.track_index
		var side := signf(track.lateral_offset(_target.global_position, target_index))
		aim = _target.global_position - track.right(target_index) * side * 0.8
		var distance := position.distance_to(_target.global_position)
		var facing := Vector3(sin(_car.heading), 0.0, cos(_car.heading))
		if distance < BOOST_RANGE and facing.dot((aim - position).normalized()) > 0.8 and _car.boost_cooldown_left <= 0.0 \
				and _boost_stays_on_track(position, facing):
			_car.input.press_action(&"action_primary")
	else:
		var ahead := track.point(index + int(LOOKAHEAD / BumperTrack.SAMPLE_STEP))
		aim = ahead + track.right(index) * _lane
	# Trop près du bord : on se recentre, quoi qu'il arrive.
	if absf(offset) > BumperTrack.HALF_WIDTH - _profile.edge_margin:
		var back := track.point(index + int(3.0 / BumperTrack.SAMPLE_STEP))
		aim = back
	var direction := (aim - position)
	direction.y = 0.0
	direction = direction.normalized().rotated(Vector3.UP, _rng.randfn(0.0, _profile.aim_error))
	var facing := Vector3(sin(_car.heading), 0.0, cos(_car.heading))
	# Lève le pied dans les virages serrés (le capot n'est pas encore dans l'axe).
	var throttle := _profile.throttle * lerpf(0.55, 1.0, clampf(facing.dot(direction), 0.0, 1.0))
	# …et avant un virage : plus il est serré (changement de cap sur les prochains mètres), plus on ralentit.
	var bend := track.direction(index).angle_to(track.direction(index + int(BRAKE_LOOKAHEAD / BumperTrack.SAMPLE_STEP)))
	throttle *= lerpf(1.0, _profile.corner_slowdown, clampf(bend / 1.2, 0.0, 1.0))
	_wish = Vector2(direction.x, direction.z) * throttle
