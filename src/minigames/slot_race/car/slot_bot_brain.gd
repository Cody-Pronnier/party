class_name SlotBotBrain
extends Node
## IA d'une voiture contrôlée par l'ordinateur. N'existe que sur le serveur.
##
## Elle regarde la piste devant elle sur sa distance de freinage et calcule la vitesse
## maximale qui lui permet de passer tous les virages à venir :
##   v_max = min sur x de √(v_sûre(x)² + 2 · freinage · x).
## Elle vise une fraction de cette vitesse (« audace ») : au-delà de 1, elle profite de la
## marge de dérapage… au risque de sortir. Elle ne réévalue la situation qu'à chaque
## réflexion : plus le temps de réaction est long, plus elle freine tard.

class Profile:
	var think_time: float
	var boldness: float ## Fraction de l'adhérence visée (1 = limite exacte).
	var boldness_noise: float ## Variation d'audace d'un virage à l'autre.

	func _init(p_think: float, p_bold: float, p_noise: float) -> void:
		think_time = p_think
		boldness = p_bold
		boldness_noise = p_noise

const LOOK_STEP: float = 0.5
const NOISE_PERIOD: float = 2.5

var _car: SlotCar
var _track: SlotTrack
var _profile: Profile
var _rng := RandomNumberGenerator.new()
var _think_left: float = 0.0
var _noise_left: float = 0.0
var _boldness: float = 1.0


static func profile_for(difficulty: PlayerInfo.BotDifficulty) -> Profile:
	match difficulty:
		PlayerInfo.BotDifficulty.EASY:
			return Profile.new(0.2, 0.86, 0.07)
		PlayerInfo.BotDifficulty.HARD:
			return Profile.new(0.06, 1.04, 0.04)
	return Profile.new(0.12, 0.98, 0.06)


func setup(car: SlotCar, track: SlotTrack, difficulty: PlayerInfo.BotDifficulty) -> void:
	_car = car
	_track = track
	_profile = profile_for(difficulty)
	_rng.randomize()
	_boldness = _profile.boldness


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	if not _car.controls_enabled or _car.is_off:
		_set_pedals(false, false)
		return
	_noise_left -= delta
	if _noise_left <= 0.0:
		_noise_left = NOISE_PERIOD
		_boldness = _profile.boldness + _rng.randfn(0.0, _profile.boldness_noise)
	_think_left -= delta
	if _think_left > 0.0:
		return
	_think_left = _profile.think_time * _rng.randf_range(0.8, 1.2)
	var target := _allowed_speed()
	if _car.speed > target + 0.3:
		_set_pedals(false, true)
	elif _car.speed < target - 0.2:
		_set_pedals(true, false)
	else:
		_set_pedals(false, false)


func _allowed_speed() -> float:
	var grip := _car.grip * _boldness
	var braking := _car.brake_force * 0.9
	var horizon := _car.speed * _car.speed / (2.0 * braking) + 3.0
	var allowed := _car.max_speed
	var x := 0.0
	while x <= horizon:
		var safe := _track.safe_speed_at(_car.distance + x, grip, _car.max_speed)
		allowed = minf(allowed, sqrt(safe * safe + 2.0 * braking * x))
		x += LOOK_STEP
	return allowed


func _set_pedals(gas: bool, brake: bool) -> void:
	_car.input.set_held(&"action_primary", gas)
	_car.input.set_held(&"action_secondary", brake)
