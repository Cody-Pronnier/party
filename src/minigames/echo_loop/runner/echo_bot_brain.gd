class_name EchoBotBrain
extends Node
## IA d'un joueur de « Échos ». N'existe que sur le serveur.
##
## Le futur est entièrement connu : chaque écho rejoue un trajet enregistré, et ceux de la
## prochaine boucle aussi (le serveur a déjà le trajet). À chaque « réflexion », l'IA essaie
## 16 directions (et l'arrêt) sur un horizon de quelques dixièmes de seconde et garde la plus
## sûre qui la rapproche de son objectif (orbe, ou point de balade loin des échos). Si aucune
## n'est sûre, elle tente un dash. Les profils jouent sur l'horizon, la marge et les réflexes.

class Profile:
	var think_time: float
	var horizon: float ## Durée (s) simulée pour chaque direction.
	var margin: float ## Distance de sécurité en plus du contact.
	var dash_skill: float ## Probabilité de penser au dash quand tout est bloqué.
	var orb_greed: float ## Probabilité de viser un orbe qui apparaît.
	var jitter: float ## Bruit sur les choix.

	func _init(p_think: float, p_horizon: float, p_margin: float, p_dash: float, p_orb: float, p_jitter: float) -> void:
		think_time = p_think
		horizon = p_horizon
		margin = p_margin
		dash_skill = p_dash
		orb_greed = p_orb
		jitter = p_jitter


const STEP: float = 0.1
const DIRECTION_COUNT: int = 16
const WALL_COMFORT: float = 1.0
const WANDER_TIME_MIN: float = 2.0
const WANDER_TIME_MAX: float = 3.5

var _runner: EchoRunner
var _game: EchoLoop
var _profile: Profile
var _rng := RandomNumberGenerator.new()
var _think_left: float = 0.0
var _direction: Vector2 = Vector2.ZERO
var _goal: Vector2 = Vector2.ZERO
var _goal_left: float = 0.0
var _chasing_orb: bool = false
var _orb_seen: Vector2 = Vector2.INF


static func profile_for(difficulty: PlayerInfo.BotDifficulty) -> Profile:
	match difficulty:
		PlayerInfo.BotDifficulty.EASY:
			return Profile.new(0.24, 0.6, 0.04, 0.3, 0.4, 0.6)
		PlayerInfo.BotDifficulty.HARD:
			return Profile.new(0.07, 1.5, 0.28, 1.0, 1.0, 0.1)
	return Profile.new(0.13, 1.0, 0.16, 0.7, 0.75, 0.3)


func setup(runner: EchoRunner, game: EchoLoop, difficulty: PlayerInfo.BotDifficulty) -> void:
	_runner = runner
	_game = game
	_profile = profile_for(difficulty)
	_rng.randomize()
	_think_left = _rng.randf_range(0.1, 0.3)


func _physics_process(delta: float) -> void:
	if not _game.is_running or not _runner.controls_enabled or _runner.is_out:
		_runner.input.move_direction = Vector2.ZERO
		return
	_goal_left -= delta
	_think_left -= delta
	if _think_left <= 0.0:
		_think_left = _profile.think_time * _rng.randf_range(0.8, 1.2)
		_think()
	_runner.input.move_direction = _direction


# --- Décisions ---------------------------------------------------------------------------

func _think() -> void:
	var here := _runner.flat_position()
	var now := _game.elapsed
	var steps := maxi(ceili(_profile.horizon / STEP), 1)
	var dangers: Array[PackedVector2Array] = []
	var reaches := PackedFloat32Array()
	for k in range(1, steps + 1):
		var t := now + k * STEP
		dangers.append(_game.danger_points(t))
		reaches.append(_game.hit_distance(t) + _profile.margin)
	_update_goal(here, dangers)

	var to_goal := _goal - here
	var goal_direction := to_goal.normalized() if to_goal.length() > 0.3 else Vector2.ZERO
	var best := Vector2.ZERO
	var best_score := -INF
	for i in DIRECTION_COUNT + 1:
		var direction := Vector2.ZERO if i == DIRECTION_COUNT else Vector2.from_angle(TAU * i / DIRECTION_COUNT)
		var score := _evaluate(here, direction, false, dangers, reaches, goal_direction)
		if score > best_score:
			best_score = score
			best = direction
	if best_score < -50.0 and _runner.dash_ready and _rng.randf() < _profile.dash_skill:
		var dash_best := Vector2.ZERO
		var dash_score := -INF
		for i in DIRECTION_COUNT:
			var direction := Vector2.from_angle(TAU * i / DIRECTION_COUNT)
			var score := _evaluate(here, direction, true, dangers, reaches, goal_direction)
			if score > dash_score:
				dash_score = score
				dash_best = direction
		if dash_score > best_score:
			_direction = dash_best
			_runner.input.move_direction = dash_best
			_runner.input.press_action(&"action_primary")
			return
	_direction = best


## Note une direction : très négative si elle mène au contact d'un écho (d'autant plus que le
## contact est proche), sinon dégagement + progression vers l'objectif - proximité des bords.
func _evaluate(here: Vector2, direction: Vector2, dash: bool, dangers: Array[PackedVector2Array],
		reaches: PackedFloat32Array, goal_direction: Vector2) -> float:
	var limit := EchoLoop.ARENA_HALF - Vector2.ONE * EchoRunner.RADIUS
	var clearance := INF
	var point := here
	for k in dangers.size():
		var t := (k + 1) * STEP
		var travelled := t * _runner.speed
		if dash:
			var burst := minf(t, _runner.dash_time)
			travelled = burst * _runner.dash_speed + (t - burst) * _runner.speed
		point = here + direction * travelled
		point = Vector2(clampf(point.x, -limit.x, limit.x), clampf(point.y, -limit.y, limit.y))
		for danger in dangers[k]:
			var gap := point.distance_to(danger) - reaches[k]
			if gap < 0.0:
				return -100.0 + t * 20.0
			clearance = minf(clearance, gap)
	var score := minf(clearance, 2.5) * 1.2
	score += goal_direction.dot(direction) * 2.0
	if direction == Vector2.ZERO:
		score -= 0.4
	var wall := minf(limit.x - absf(point.x), limit.y - absf(point.y))
	if wall < WALL_COMFORT:
		score -= (WALL_COMFORT - wall) * 1.5
	return score + _rng.randf() * _profile.jitter


## Objectif : l'orbe (selon l'envie), sinon un point de balade dégagé, renouvelé régulièrement
## (bouger sans cesse évite d'être rattrapé par son propre écho).
func _update_goal(here: Vector2, dangers: Array[PackedVector2Array]) -> void:
	if _game.orb_active:
		if _game.orb_position != _orb_seen:
			_orb_seen = _game.orb_position
			_chasing_orb = _rng.randf() < _profile.orb_greed and _is_closest_to(_orb_seen, here)
		if _chasing_orb:
			_goal = _orb_seen
			return
	else:
		_chasing_orb = false
	if _goal_left > 0.0 and here.distance_to(_goal) > 0.8:
		return
	_goal_left = _rng.randf_range(WANDER_TIME_MIN, WANDER_TIME_MAX)
	var hazards := dangers[dangers.size() - 1] if not dangers.is_empty() else PackedVector2Array()
	var best_score := -INF
	for attempt in 14:
		var candidate := Vector2(_rng.randf_range(-1.0, 1.0) * (EchoLoop.ARENA_HALF.x - 1.4),
				_rng.randf_range(-1.0, 1.0) * (EchoLoop.ARENA_HALF.y - 1.4))
		var distance := here.distance_to(candidate)
		var score := -absf(distance - 4.5) * 0.4
		var nearest := 3.0
		for hazard in hazards:
			nearest = minf(nearest, candidate.distance_to(hazard))
		score += nearest
		if score > best_score:
			best_score = score
			_goal = candidate


## Les bots moins gourmands laissent l'orbe à un adversaire plus proche.
func _is_closest_to(target: Vector2, here: Vector2) -> bool:
	if _profile.orb_greed >= 1.0:
		return true
	var mine := here.distance_to(target)
	for runner in _game.get_runners():
		if runner != _runner and not runner.is_out and runner.flat_position().distance_to(target) < mine * 0.8:
			return false
	return true
