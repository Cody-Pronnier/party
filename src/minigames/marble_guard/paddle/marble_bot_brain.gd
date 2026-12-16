class_name MarbleBotBrain
extends Node
## IA d'un gardien contrôlé par l'ordinateur. N'existe que sur le serveur.
##
## Comme pour la joute, elle se contente d'écrire dans le [PlayerInput] du vaisseau.
## À chaque réflexion :
##   1. elle repère la bille qui atteindra son but en premier (les bots malins ignorent
##      celles qui sont perdues d'avance) et prédit son point d'arrivée, rebonds compris ;
##   2. elle choisit à quel endroit de la palette la recevoir pour la renvoyer vers un
##      adversaire (l'angle de renvoi dépend du point d'impact) ;
##   3. juste avant l'impact, elle peut déclencher un coup de boutoir.

class Profile:
	var think_time: float ## Délai entre deux décisions (temps de réaction).
	var aim_error: float ## Erreur sur le point d'interception (mètres, écart-type).
	var lookahead: float ## Horizon de prédiction : les billes plus lointaines sont ignorées.
	var max_steer: float ## Vitesse maximale utilisée (réflexes).
	var smash_chance: float
	var attack_chance: float ## Chance de viser un adversaire plutôt que de simplement bloquer.
	var smart: bool ## Abandonne les billes perdues d'avance et vise le plus faible.

	func _init(p_think: float, p_error: float, p_lookahead: float, p_steer: float,
			p_smash: float, p_attack: float, p_smart: bool) -> void:
		think_time = p_think
		aim_error = p_error
		lookahead = p_lookahead
		max_steer = p_steer
		smash_chance = p_smash
		attack_chance = p_attack
		smart = p_smart

## En dessous de cet écart, la palette ne bouge plus (évite les tremblements).
const DEADZONE: float = 0.12
const SMASH_WINDOW: float = 0.2
## Part de la palette utilisée pour viser (au-delà, la bille risque de passer à côté).
const AIM_MARGIN: float = 0.75

var _paddle: GuardPaddle
var _minigame: MarbleGuard
var _profile: Profile
var _target_offset: float = 0.0
var _think_left: float = 0.0
var _rng := RandomNumberGenerator.new()
## Visée mémorisée pour la bille suivie (évite de changer d'avis à chaque réflexion).
var _aimed_ball: MarbleBall
var _aim_hit: float = 0.0
var _aim_noise: float = 0.0


static func profile_for(difficulty: PlayerInfo.BotDifficulty) -> Profile:
	match difficulty:
		PlayerInfo.BotDifficulty.EASY:
			return Profile.new(0.4, 1.4, 1.0, 0.7, 0.05, 0.0, false)
		PlayerInfo.BotDifficulty.HARD:
			return Profile.new(0.06, 0.2, 2.5, 1.0, 0.3, 0.9, true)
	return Profile.new(0.2, 0.8, 1.6, 0.85, 0.15, 0.4, false)


func setup(paddle: GuardPaddle, minigame: MarbleGuard, difficulty: PlayerInfo.BotDifficulty) -> void:
	_paddle = paddle
	_minigame = minigame
	_profile = profile_for(difficulty)
	_rng.randomize()
	_think_left = _rng.randf_range(0.0, _profile.think_time)


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	if not _paddle.controls_enabled or _paddle.is_out:
		_paddle.input.move_direction = Vector2.ZERO
		return
	_think_left -= delta
	if _think_left <= 0.0:
		_think_left = _profile.think_time * _rng.randf_range(0.8, 1.2)
		_think()
	# Pilotage continu vers le point visé.
	var gap := _target_offset - _paddle.offset
	var steer := 0.0 if absf(gap) < DEADZONE else clampf(gap * 2.0, -1.0, 1.0)
	_paddle.input.move_direction = Vector2(steer * _profile.max_steer, 0.0)


func _think() -> void:
	var arena := _minigame.get_arena()
	var outward := arena.side_normal(_paddle.side)
	var right := arena.side_right(_paddle.side)
	# Profondeur à laquelle la bille touche la palette.
	var contact_depth := arena.apothem - MarbleArena.PADDLE_INSET - GuardPaddle.RADIUS - MarbleBall.RADIUS
	# Bille la plus urgente, et bille la plus urgente encore rattrapable.
	var urgent: MarbleBall = null
	var urgent_time := INF
	var urgent_arrival := 0.0
	var reachable: MarbleBall = null
	var reachable_time := INF
	var reachable_arrival := 0.0
	for ball in _minigame.get_balls():
		var approach_speed := ball.velocity.dot(outward)
		if approach_speed <= 0.3:
			continue
		var time := (contact_depth - ball.position.dot(outward)) / approach_speed
		if time < -0.15 or time > _profile.lookahead:
			continue
		var arrival := ball.position.dot(right) + ball.velocity.dot(right) * maxf(time, 0.0)
		# Les rebonds sur les murs latéraux sont pris en compte par « pliage » (exact pour
		# une arène carrée, bonne approximation au-delà).
		arrival = _fold(arrival, arena.side_length * 0.5 - MarbleBall.RADIUS)
		# Une bille qui finira dans un mur latéral n'est pas une menace.
		if absf(arrival) > arena.goal_half_width + MarbleBall.RADIUS:
			continue
		if time < urgent_time:
			urgent = ball
			urgent_time = time
			urgent_arrival = arrival
		if time < reachable_time and _can_reach(arrival, time):
			reachable = ball
			reachable_time = time
			reachable_arrival = arrival

	# Les bots malins abandonnent une bille perdue d'avance pour sauver la suivante.
	if _profile.smart and reachable:
		urgent = reachable
		urgent_time = reachable_time
		urgent_arrival = reachable_arrival
	if urgent == null:
		# Rien à défendre : retour tranquille vers le milieu du but.
		_aimed_ball = null
		_target_offset = 0.0
		return

	if urgent != _aimed_ball:
		_aimed_ball = urgent
		_aim_hit = _choose_hit(urgent_arrival) if _rng.randf() < _profile.attack_chance else 0.0
		_aim_noise = _rng.randfn(0.0, 1.0)
	# Pour renvoyer la bille avec un angle, on la reçoit sur le côté de la palette.
	var reach := _paddle.half_length + GuardPaddle.RADIUS
	var error := _aim_noise * _profile.aim_error * clampf(urgent_time, 0.3, 1.0)
	_target_offset = urgent_arrival - _aim_hit * reach + error
	if urgent_time < SMASH_WINDOW and _paddle.can_smash() and _rng.randf() < _profile.smash_chance:
		_paddle.input.press_action(&"action_primary")


## Point d'impact (de -1 à 1 sur la palette) qui renvoie la bille vers un adversaire.
func _choose_hit(arrival: float) -> float:
	var target_side := _pick_victim_side()
	if target_side < 0:
		return 0.0
	var arena := _minigame.get_arena()
	var outward := arena.side_normal(_paddle.side)
	var right := arena.side_right(_paddle.side)
	var contact := outward * (arena.apothem - MarbleArena.PADDLE_INSET) + right * arrival
	var to_goal := (arena.side_normal(target_side) * arena.apothem - contact).normalized()
	# Angle de renvoi voulu par rapport à l'axe « vers le centre ».
	var angle := atan2(to_goal.dot(right), to_goal.dot(-outward))
	var max_angle := _minigame.max_deflect_angle
	return clampf(angle / max_angle, -AIM_MARGIN, AIM_MARGIN)


func _pick_victim_side() -> int:
	var arena := _minigame.get_arena()
	var candidates: Array[int] = []
	var weakest := -1
	var weakest_lives := 1 << 30
	for peer_id in _minigame.get_alive_peers():
		if peer_id == _paddle.peer_id:
			continue
		candidates.append(peer_id)
		var lives := _minigame.get_lives(peer_id)
		if lives < weakest_lives:
			weakest_lives = lives
			weakest = peer_id
	if candidates.is_empty():
		return -1
	var victim := weakest if _profile.smart else candidates[_rng.randi() % candidates.size()]
	return arena.side_of_peer(victim)


## La palette peut-elle couvrir [param arrival] dans le temps imparti ?
func _can_reach(arrival: float, time: float) -> bool:
	var distance := absf(arrival - _paddle.offset) - _paddle.half_length * 0.8
	return distance <= _paddle.max_speed * _profile.max_steer * maxf(time, 0.0)


## Ramène [param x] dans [-half, half] comme une bille qui rebondit entre deux murs.
static func _fold(x: float, half: float) -> float:
	var period := half * 4.0
	var y := fposmod(x + half, period)
	return (y if y <= half * 2.0 else period - y) - half
