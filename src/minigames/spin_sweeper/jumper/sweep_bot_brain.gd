class_name SweepBotBrain
extends Node
## IA d'un joueur du Tourniquet. N'existe que sur le serveur.
## Elle reste à bonne distance du bord et du centre, calcule quand chaque bras atteindra sa
## position réelle (saute avant un bras bas, se baisse avant un bras haut) et fonce parfois
## sur un adversaire proche du bord pour le faire tomber. Réflexes, précision et agressivité
## dépendent de la difficulté.

class Profile:
	var think_time: float
	var timing_noise: float ## Écart-type de l'instant du saut (s).
	var duck_margin: float ## Avance avec laquelle elle se baisse (s).
	var aggression: float ## Probabilité par seconde de charger un adversaire bien placé.

	func _init(p_think: float, p_noise: float, p_margin: float, p_aggression: float) -> void:
		think_time = p_think
		timing_noise = p_noise
		duck_margin = p_margin
		aggression = p_aggression

## Sauter ce temps avant l'arrivée du bras place le milieu du saut sur son passage.
const JUMP_LEAD: float = 0.36
const JUMP_COOLDOWN: float = 0.75
## Rayon où l'IA aime se tenir, et zone dangereuse près du bord.
const COMFORT_RADIUS: float = 4.6
const EDGE_DANGER: float = 6.1
const CHARGE_RANGE: float = 3.2
const CHARGE_DURATION: float = 1.3
## Pas de charge si un bras arrive dans moins de ce temps : on se concentre.
const FOCUS_TIME: float = 0.7

var _jumper: SweepJumper
var _sweeper: SpinSweeper
var _profile: Profile
var _rng := RandomNumberGenerator.new()
var _think_left: float = 0.0
var _lead: float = JUMP_LEAD
var _since_jump: float = 10.0
var _wander_angle: float = 0.0
var _wander_left: float = 0.0
var _target: SweepJumper = null
var _charge_left: float = 0.0


static func profile_for(difficulty: PlayerInfo.BotDifficulty) -> Profile:
	match difficulty:
		PlayerInfo.BotDifficulty.EASY:
			return Profile.new(0.18, 0.13, 0.06, 0.15)
		PlayerInfo.BotDifficulty.HARD:
			return Profile.new(0.05, 0.05, 0.14, 0.6)
	return Profile.new(0.1, 0.085, 0.1, 0.35)


func setup(jumper: SweepJumper, sweeper: SpinSweeper, difficulty: PlayerInfo.BotDifficulty) -> void:
	_jumper = jumper
	_sweeper = sweeper
	_profile = profile_for(difficulty)
	_rng.randomize()
	_new_lead()


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	_since_jump += delta
	_charge_left -= delta
	_wander_left -= delta
	if not _jumper.controls_enabled or _jumper.is_knocked or _jumper.is_out:
		_jumper.input.set_held(&"action_secondary", false)
		_jumper.input.move_direction = Vector2.ZERO
		_target = null
		return
	_think_left -= delta
	if _think_left > 0.0:
		return
	var step := _profile.think_time * _rng.randf_range(0.8, 1.2)
	_think_left = step
	var next_arm := _handle_arms()
	_steer(next_arm, step)


## Saute / se baisse selon les bras. Renvoie le temps avant l'arrivée du prochain bras.
func _handle_arms() -> float:
	var flat := Vector3(_jumper.position.x, 0.0, _jumper.position.z)
	var radius := flat.length()
	var angle := SpinSweeper.polar_angle(flat)
	var speed := _sweeper.current_speed()
	var half_width := _sweeper.hit_angle(radius)
	var reach := half_width / speed
	var duck := false
	var soonest := INF
	for arm in _sweeper.active_arms():
		# Angle restant à parcourir par le bras avant d'atteindre l'IA.
		var ahead := wrapf((angle - _sweeper.arm_angle(arm)) * _sweeper.sweep_direction, 0.0, TAU)
		var arrival := ahead / speed
		soonest = minf(soonest, arrival)
		var passing := TAU - ahead < half_width # Bras en train de passer.
		if _sweeper.arm_kind(arm) == SpinSweeper.ArmKind.HIGH:
			if passing or arrival < reach + _profile.duck_margin + _profile.think_time:
				duck = true
		elif arrival <= _lead + reach * 0.5 and _since_jump > JUMP_COOLDOWN:
			_jumper.input.press_action(&"action_primary")
			_since_jump = 0.0
			_new_lead()
	_jumper.input.set_held(&"action_secondary", duck)
	return soonest


func _steer(next_arm: float, step: float) -> void:
	var position := Vector3(_jumper.position.x, 0.0, _jumper.position.z)
	var radius := position.length()
	if _target and (not is_instance_valid(_target) or not _target.is_active() or _charge_left <= 0.0):
		_target = null
	if _target == null and next_arm > FOCUS_TIME and _rng.randf() < _profile.aggression * step:
		_target = _pick_victim(position, radius)
		_charge_left = CHARGE_DURATION
	var goal: Vector3
	if _target:
		# Fonce sur la victime en visant un peu au-delà, vers l'extérieur.
		var victim := Vector3(_target.position.x, 0.0, _target.position.z)
		goal = victim + victim.normalized() * 0.8
	else:
		if _wander_left <= 0.0:
			_wander_left = _rng.randf_range(1.5, 3.5)
			_wander_angle = SpinSweeper.polar_angle(position) + _rng.randf_range(-0.6, 0.6)
		var comfort := COMFORT_RADIUS + _rng.randf_range(-0.4, 0.4)
		goal = Vector3(cos(_wander_angle), 0.0, sin(_wander_angle)) * comfort
		# S'écarte des adversaires trop proches (pour ne pas se faire pousser).
		for other: SweepJumper in _sweeper.get_jumpers():
			if other == _jumper or not other.is_active():
				continue
			var away := position - Vector3(other.position.x, 0.0, other.position.z)
			if away.length() < 1.6:
				goal += away.normalized() * 1.2
	var wish := goal - position
	if radius > EDGE_DANGER:
		wish += -position.normalized() * 3.0
	var move := Vector2(wish.x, wish.z)
	_jumper.input.move_direction = move.limit_length(1.0) if move.length() > 0.25 else Vector2.ZERO


## Adversaire proche, de préférence déjà près du bord.
func _pick_victim(position: Vector3, radius: float) -> SweepJumper:
	var best: SweepJumper = null
	var best_score := -INF
	for other: SweepJumper in _sweeper.get_jumpers():
		if other == _jumper or not other.can_be_hit():
			continue
		var at := Vector3(other.position.x, 0.0, other.position.z)
		var distance := at.distance_to(position)
		var other_radius := at.length()
		if distance > CHARGE_RANGE or other_radius < radius - 0.5:
			continue
		var score := other_radius - distance * 0.5
		if score > best_score:
			best_score = score
			best = other
	return best


func _new_lead() -> void:
	_lead = JUMP_LEAD + _rng.randfn(0.0, _profile.timing_noise)
