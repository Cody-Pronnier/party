class_name GolfBotBrain
extends Node
## IA d'une balle de golf. N'existe que sur le serveur.
##
## Quand sa balle est arrêtée, elle réfléchit un instant (en tournant sa flèche), puis :
##  - soit elle tire sur une balle adverse proche du vide pour l'éjecter (selon son agressivité) ;
##  - soit elle avance vers le trou : elle vise le point le plus lointain du chemin qu'elle peut
##    atteindre en ligne droite sans survoler le vide, avec la puissance adaptée à la distance.
## Les erreurs de visée et de dosage dépendent de la difficulté.

class Profile:
	var think_time: float
	var angle_error: float ## Écart-type (radians).
	var power_error: float ## Écart-type (fraction de la vitesse).
	var aggression: float

	func _init(p_think: float, p_angle: float, p_power: float, p_aggression: float) -> void:
		think_time = p_think
		angle_error = p_angle
		power_error = p_power
		aggression = p_aggression

## Portée maximale d'un tir (m), d'après l'amortissement de la balle.
const MAX_RANGE: float = 16.0
const ATTACK_RANGE: float = 8.0
## Attente maximale du bon moment pour passer le balai (s).
const MAX_SPINNER_WAIT: float = 5.0
## Au début, tout le monde est serré sur le départ : pas d'attaque tout de suite.
const CALM_START: float = 6.0
## Distance à laquelle on espère pousser une balle adverse (m).
const PUSH_REACH: float = 2.6

var _ball: GolfBall
var _game: SkyGolf
var _profile: Profile
var _rng := RandomNumberGenerator.new()
var _think_left: float = -1.0
var _plan_angle: float = 0.0
var _plan_power: float = 0.0
var _wait_left: float = 0.0


static func profile_for(difficulty: PlayerInfo.BotDifficulty) -> Profile:
	match difficulty:
		PlayerInfo.BotDifficulty.EASY:
			return Profile.new(1.6, 0.09, 0.14, 0.25)
		PlayerInfo.BotDifficulty.HARD:
			return Profile.new(0.8, 0.025, 0.05, 0.6)
	return Profile.new(1.2, 0.05, 0.09, 0.4)


func setup(ball: GolfBall, game: SkyGolf, difficulty: PlayerInfo.BotDifficulty) -> void:
	_ball = ball
	_game = game
	_profile = profile_for(difficulty)
	_rng.randomize()


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server() or _ball.is_out or _ball.is_sunk or not _ball.controls_enabled:
		return
	if not _ball.is_ready:
		_think_left = -1.0
		_ball.aim.charging = false
		return
	if _think_left < 0.0:
		_think_left = _profile.think_time * _rng.randf_range(0.7, 1.4)
		_wait_left = MAX_SPINNER_WAIT
		_plan()
	_think_left -= delta
	# La flèche tourne vers la visée choisie, puis la jauge se remplit juste avant le tir.
	_ball.aim.angle = lerp_angle(_ball.aim.angle, _plan_angle, minf(delta * 5.0, 1.0))
	_ball.aim.charging = _think_left < 0.45
	_ball.aim.power = clampf(1.0 - _think_left / 0.45, 0.0, 1.0) * _plan_power
	if _think_left > 0.0:
		return
	# Sur le pont, on attend que le balai soit passé (sans s'éterniser).
	_wait_left -= delta
	if _wait_left > 0.0 and not _spinner_clear():
		_ball.aim.power = _plan_power
		return
	_ball.aim.charging = false
	_ball.server_shoot(_plan_angle, _plan_power)
	_think_left = -1.0


## Vrai si la balle, tirée maintenant, passerait le pont sans croiser le balai.
func _spinner_clear() -> bool:
	var from := _ball.global_position
	var direction := Vector3(sin(_plan_angle), 0.0, cos(_plan_angle))
	var speed := lerpf(GolfBall.MIN_SHOT, GolfBall.MAX_SHOT, _plan_power)
	var damping := _game.ball_damping()
	var bridge: Rect2 = GolfCourse.FLOORS[2].grow(0.4)
	var travelled := 0.0
	while travelled < speed / damping - 0.5:
		var at := from + direction * travelled
		if bridge.has_point(Vector2(at.x, at.z)):
			# Temps pour parcourir « travelled » avec un amortissement exponentiel.
			var time := -log(1.0 - travelled * damping / speed) / damping
			if GolfCourse.spinner_over_bridge(_game.elapsed + time):
				return false
		travelled += 0.5
	return true


func _plan() -> void:
	var from := _ball.global_position
	var target := Vector3.INF
	var distance := 0.0
	var push := 0.0
	var victim := _pick_victim(from)
	if victim:
		target = victim.global_position
		distance = from.distance_to(target)
		push = 4.0 # On vise « à travers » la balle pour la pousser loin.
	else:
		for i in range(GolfCourse.ROUTE.size() - 1, -1, -1):
			var waypoint := GolfCourse.ROUTE[i]
			if from.distance_to(waypoint) <= MAX_RANGE and _clear_line(from, waypoint):
				target = waypoint
				break
		if target == Vector3.INF:
			target = GolfCourse.ROUTE[0] if from.x < GolfCourse.ROUTE[0].x else from + Vector3.RIGHT * 3.0
		distance = Vector2(target.x - from.x, target.z - from.z).length()
		# Au trou : un poil plus fort, la balle doit l'atteindre (le trou l'avale si elle n'est pas trop rapide).
		push = 0.6 if target.is_equal_approx(GolfCourse.CUP) else 0.0
	var direction := target - from
	_plan_angle = atan2(direction.x, direction.z) + _rng.randfn(0.0, _profile.angle_error)
	var speed := (distance + push) * _game.ball_damping() + GolfBall.STOP_SPEED
	speed *= 1.0 + _rng.randfn(0.0, _profile.power_error)
	_plan_power = clampf((speed - GolfBall.MIN_SHOT) / (GolfBall.MAX_SHOT - GolfBall.MIN_SHOT), 0.0, 1.0)


## Balle adverse atteignable en ligne droite, qu'un tir à travers elle enverrait dans le vide.
func _pick_victim(from: Vector3) -> GolfBall:
	if _game.elapsed < CALM_START or _rng.randf() > _profile.aggression:
		return null
	var best: GolfBall
	var best_distance := INF
	for other in _game.get_active_balls():
		if other == _ball:
			continue
		var at := other.global_position
		var distance := from.distance_to(at)
		if distance > ATTACK_RANGE or distance < 0.8 or distance >= best_distance:
			continue
		# Derrière la cible (dans l'axe du tir), il faut du vide assez près.
		var behind := at + (at - from).normalized() * PUSH_REACH
		if GolfCourse.is_on_course(behind) or not _clear_line(from, at):
			continue
		best_distance = distance
		best = other
	return best


## Vrai si le segment reste au-dessus du parcours (marge pour ne pas frôler le bord).
func _clear_line(from: Vector3, to: Vector3) -> bool:
	var steps := ceili(from.distance_to(to) / 0.5)
	for i in range(1, steps + 1):
		if not GolfCourse.is_on_course(from.lerp(to, float(i) / steps), 0.45):
			return false
	return true
