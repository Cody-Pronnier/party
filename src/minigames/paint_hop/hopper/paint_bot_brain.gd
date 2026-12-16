class_name PaintBotBrain
extends Node
## IA d'un joueur de Saute-Peinture. N'existe que sur le serveur.
## Elle vise les zones riches en cases à peindre (de préférence celles d'un adversaire qui a
## beaucoup de cases non encaissées), file vers un pot d'or quand elle a assez de cases à
## encaisser, et éclabousse quand beaucoup de cases ou un adversaire sont à portée.

class Profile:
	var think_time: float
	var mistake: float ## Probabilité de partir dans une direction au hasard.
	var bank_threshold: int ## Cases non encaissées à partir desquelles elle file vers un pot.
	var splash_min: int ## Cases à gagner pour déclencher l'éclaboussure.
	var steal_bias: float ## Attrait des cases adverses par rapport aux neutres.
	var contest: bool ## Fonce sur un pot dès qu'elle en est la plus proche.

	func _init(p_think: float, p_mistake: float, p_bank: int, p_splash: int, p_steal: float, p_contest: bool) -> void:
		think_time = p_think
		mistake = p_mistake
		bank_threshold = p_bank
		splash_min = p_splash
		steal_bias = p_steal
		contest = p_contest

## Rayon (en cases) autour d'une cible pris en compte pour juger d'une zone.
const AREA_RADIUS: int = 1

var _hopper: PaintHopper
var _game: PaintHop
var _profile: Profile
var _rng := RandomNumberGenerator.new()
var _think_left: float = 0.0
var _target: Vector2i = Vector2i(-1, -1)
var _wander: Vector2i = Vector2i.ZERO
var _wander_left: float = 0.0


static func profile_for(difficulty: PlayerInfo.BotDifficulty) -> Profile:
	match difficulty:
		PlayerInfo.BotDifficulty.EASY:
			return Profile.new(0.4, 0.2, 14, 6, 1.0, false)
		PlayerInfo.BotDifficulty.HARD:
			return Profile.new(0.1, 0.02, 6, 4, 1.6, true)
	return Profile.new(0.22, 0.08, 9, 5, 1.3, false)


func setup(hopper: PaintHopper, game: PaintHop, difficulty: PlayerInfo.BotDifficulty) -> void:
	_hopper = hopper
	_game = game
	_profile = profile_for(difficulty)
	_rng.randomize()
	_think_left = _rng.randf_range(0.0, _profile.think_time)


func _physics_process(delta: float) -> void:
	if not _game.is_running or not _hopper.controls_enabled:
		_hopper.input.move_direction = Vector2.ZERO
		return
	_wander_left -= delta
	_think_left -= delta
	if _think_left <= 0.0:
		_think_left = _profile.think_time * _rng.randf_range(0.7, 1.3)
		_think()
	if _hopper.is_hopping():
		return # La direction n'est lue qu'à l'atterrissage.
	if _target == _hopper.cell or not PaintBoard.in_bounds(_target):
		_target = _pick_target()
	var step := _wander if _wander_left > 0.0 else _step_towards(_target)
	_hopper.input.move_direction = Vector2(step)


func _think() -> void:
	if _rng.randf() < _profile.mistake:
		var directions: Array[Vector2i] = [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]
		_wander = directions[_rng.randi_range(0, 3)]
		_wander_left = _hopper.hop_time * 1.5
	_target = _pick_target()
	if _hopper.splash_ready and _should_splash():
		_hopper.input.press_action(&"action_primary")


func _pick_target() -> Vector2i:
	var me := _hopper.cell
	var unbanked := _game.board.count_for(_hopper.peer_id)
	var pickups := _game.pickup_cells()
	# Encaisser : un pot proche, ou assez de cases pour que le détour en vaille la peine.
	var best_pickup := Vector2i(-1, -1)
	var best_pickup_distance := 99
	for cell in pickups:
		var distance := _distance(me, cell)
		if distance < best_pickup_distance:
			best_pickup_distance = distance
			best_pickup = cell
	if best_pickup.x >= 0:
		if unbanked >= _profile.bank_threshold or (unbanked >= 4 and best_pickup_distance <= 2):
			return best_pickup
		# Prendre le pot avant un adversaire qui a plus à encaisser (et l'en priver).
		if _profile.contest and unbanked >= 3 and _closest_to(best_pickup) == _hopper:
			return best_pickup
	# Sinon : la case dont la zone rapporte le plus, rapporté à la distance.
	var best := me
	var best_score := -INF
	for y in PaintBoard.SIZE:
		for x in PaintBoard.SIZE:
			var cell := Vector2i(x, y)
			if cell == me:
				continue
			var value := _cell_value(cell)
			if value <= 0.0:
				continue
			for dy in range(-AREA_RADIUS, AREA_RADIUS + 1):
				for dx in range(-AREA_RADIUS, AREA_RADIUS + 1):
					if dx != 0 or dy != 0:
						value += _cell_value(cell + Vector2i(dx, dy)) * 0.3
			if cell in pickups and unbanked < 4:
				value -= 2.0 # Ne pas gâcher un pot pour presque rien.
			var score := value / (_distance(me, cell) + 1.5) + _rng.randf() * 0.05
			if score > best_score:
				best_score = score
				best = cell
	return best


func _cell_value(cell: Vector2i) -> float:
	if not PaintBoard.in_bounds(cell):
		return 0.0
	var owner_id := _game.board.owner_at(cell)
	if owner_id == _hopper.peer_id:
		return 0.0
	if owner_id == PaintBoard.NEUTRAL:
		return 1.0
	# Voler un adversaire riche en cases non encaissées rapporte double.
	return _profile.steal_bias + _game.board.count_for(owner_id) * 0.015


func _should_splash() -> bool:
	var gain := 0
	for dy in range(-PaintHop.SPLASH_RADIUS, PaintHop.SPLASH_RADIUS + 1):
		for dx in range(-PaintHop.SPLASH_RADIUS, PaintHop.SPLASH_RADIUS + 1):
			var cell := _hopper.cell + Vector2i(dx, dy)
			if PaintBoard.in_bounds(cell) and _game.board.owner_at(cell) != _hopper.peer_id:
				gain += 1
	if gain >= _profile.splash_min:
		return true
	for other in _game.get_hoppers():
		if other != _hopper and not other.stunned:
			var gap := other.cell - _hopper.cell
			if maxi(absi(gap.x), absi(gap.y)) <= PaintHop.SPLASH_RADIUS:
				return true
	return false


## Prochain pas vers [param target] : l'axe le plus long d'abord, l'autre s'il est bloqué.
func _step_towards(target: Vector2i) -> Vector2i:
	var gap := target - _hopper.cell
	if gap == Vector2i.ZERO:
		return Vector2i.ZERO
	var along_x := Vector2i(signi(gap.x), 0)
	var along_y := Vector2i(0, signi(gap.y))
	var options: Array[Vector2i] = []
	if absi(gap.x) >= absi(gap.y):
		options = [along_x, along_y]
	else:
		options = [along_y, along_x]
	for option in options:
		if option != Vector2i.ZERO and _game.is_cell_free(_hopper.cell + option, _hopper):
			return option
	# Bloqué par quelqu'un : un pas de côté.
	var sides: Array[Vector2i] = [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]
	sides.shuffle()
	for side in sides:
		if _game.is_cell_free(_hopper.cell + side, _hopper):
			return side
	return Vector2i.ZERO


func _closest_to(cell: Vector2i) -> PaintHopper:
	var best: PaintHopper = null
	var best_distance := 99
	for other in _game.get_hoppers():
		var distance := _distance(other.cell, cell)
		# À égalité, on considère qu'on y arrive le premier.
		if distance < best_distance or (distance == best_distance and other == _hopper):
			best_distance = distance
			best = other
	return best


static func _distance(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)
