class_name BlastBotBrain
extends Node
## IA d'un joueur du Labyrinthe explosif. N'existe que sur le serveur.
##
## À chaque « réflexion » elle consulte la carte des dangers (instant où chaque case va brûler,
## chaînes comprises) :
##  - menacée : elle fuit vers la case sûre la plus proche, en ne traversant que des cases qui
##    n'exploseront pas pendant son passage ;
##  - sinon, si poser une bombe ici casse des caisses ou menace un adversaire ET qu'une fuite
##    existe une fois la bombe posée, elle la pose et s'enfuit ;
##  - sinon elle va vers la case la plus intéressante (bonus, caisses à casser, adversaires).

class Profile:
	var think_time: float
	var margin: float ## Marge de sécurité (s) avant qu'une case n'explose.
	var aggression: float ## Envie de piéger les adversaires.
	var reckless: float ## Probabilité de poser une bombe sans vérifier la fuite.

	func _init(p_think: float, p_margin: float, p_aggression: float, p_reckless: float) -> void:
		think_time = p_think
		margin = p_margin
		aggression = p_aggression
		reckless = p_reckless


const ARRIVE_DISTANCE: float = 0.12
const BONUS_VALUE: float = 3.0
## Délai avant de recalculer l'objectif (hors danger).
const REPLAN_TIME: float = 0.8

var _runner: BlastRunner
var _game: BlastMaze
var _profile: Profile
var _rng := RandomNumberGenerator.new()
var _think_left: float = 0.0
var _path: Array[Vector2i] = []
var _replan_left: float = 0.0

static func profile_for(difficulty: PlayerInfo.BotDifficulty) -> Profile:
	match difficulty:
		PlayerInfo.BotDifficulty.EASY:
			return Profile.new(0.34, 0.12, 0.25, 0.05)
		PlayerInfo.BotDifficulty.HARD:
			return Profile.new(0.1, 0.3, 0.85, 0.0)
	return Profile.new(0.2, 0.22, 0.5, 0.0)


func setup(runner: BlastRunner, game: BlastMaze, difficulty: PlayerInfo.BotDifficulty) -> void:
	_runner = runner
	_game = game
	_profile = profile_for(difficulty)
	_rng.randomize()
	_think_left = _rng.randf_range(0.2, 0.5)


func _physics_process(delta: float) -> void:
	if not _game.is_running or not _runner.controls_enabled or _runner.is_out:
		_runner.input.move_direction = Vector2.ZERO
		return
	_think_left -= delta
	if _think_left <= 0.0:
		_think_left = _profile.think_time * _rng.randf_range(0.8, 1.2)
		_think()
	_follow_path()

# --- Décisions ---------------------------------------------------------------------------

func _think() -> void:
	var here := _runner.cell()
	var danger := _game.danger_times()
	if danger.has(here):
		# On garde la fuite en cours tant qu'elle mène toujours à l'abri (sinon le bot hésite
		# entre deux refuges équivalents à chaque réflexion).
		if not _path_still_safe(danger):
			_path = _find_path(here, danger, func(cell: Vector2i) -> bool: return not danger.has(cell))
		return
	if _can_bomb(here) and _worth_bombing(here):
		var with_bomb := _game.danger_times(here, _runner.blast_range)
		var escape := _find_path(here, with_bomb, func(cell: Vector2i) -> bool: return not with_bomb.has(cell))
		if not escape.is_empty() or _rng.randf() < _profile.reckless:
			_runner.input.press_action(&"action_primary")
			_path = escape
			return
	_replan_left -= _profile.think_time
	if _replan_left <= 0.0 or not _path_still_safe(danger):
		_replan_left = REPLAN_TIME
		_path = _path_to_goal(here, danger)


## Le chemin courant est-il encore praticable, sans danger au passage, et sûr à l'arrivée ?
func _path_still_safe(danger: Dictionary[Vector2i, float]) -> bool:
	if _path.is_empty() or danger.has(_path.back()):
		return false
	var cell_time := 1.0 / _runner.speed()
	for i in _path.size():
		var cell := _path[i]
		if not _game.is_walkable(cell) or not _passable(cell, i + 1, cell_time, danger):
			return false
	return true


func _can_bomb(cell: Vector2i) -> bool:
	return _runner.bombs_down < _runner.bomb_capacity and not _game.has_bomb(cell)


func _worth_bombing(cell: Vector2i) -> bool:
	var blast := _game.blast_cells(cell, _runner.blast_range)
	for target in blast:
		if _game.grid.cell_at(target) == BlastGrid.Cell.CRATE:
			return true
	if _enemy_in(blast):
		return _rng.randf() < _profile.aggression
	return false


func _enemy_in(cells: Array[Vector2i]) -> bool:
	for other in _game.get_runners():
		if other != _runner and not other.is_out and other.cell() in cells:
			return true
	return false


## Parcourt les cases atteignables sans danger et choisit la plus intéressante.
func _path_to_goal(start: Vector2i, danger: Dictionary[Vector2i, float]) -> Array[Vector2i]:
	var parents := _explore(start, danger)
	var best := start
	var best_score := 0.0
	for cell: Vector2i in parents:
		if danger.has(cell):
			continue
		var steps := _path_length(parents, cell)
		var value := 0.0
		if _game.bonus_at(cell) >= 0:
			value += BONUS_VALUE
		if _runner.bombs_down < _runner.bomb_capacity:
			var blast := _game.blast_cells(cell, _runner.blast_range)
			for target in blast:
				if _game.grid.cell_at(target) == BlastGrid.Cell.CRATE:
					value += 1.0
			if _enemy_in(blast):
				value += 2.5 * _profile.aggression
		var score := value / (1.0 + steps * 0.35) + _rng.randf() * 0.05
		if score > best_score:
			best_score = score
			best = cell
	if best == start:
		# Rien d'intéressant à portée : on se rapproche d'un adversaire.
		var target := _nearest_enemy_cell(parents)
		if target != start:
			best = target
	return _rebuild(parents, best)


func _nearest_enemy_cell(parents: Dictionary) -> Vector2i:
	var best: Vector2i = _runner.cell()
	var best_distance := INF
	for other in _game.get_runners():
		if other == _runner or other.is_out:
			continue
		for cell: Vector2i in parents:
			var distance := float((cell - other.cell()).abs().x + (cell - other.cell()).abs().y)
			if distance < best_distance:
				best_distance = distance
				best = cell
	return best

# --- Recherche de chemin -----------------------------------------------------------------

## Chemin le plus court vers une case satisfaisant [param goal], sans traverser de case qui
## brûle pendant le passage. Vide si aucune.
func _find_path(start: Vector2i, danger: Dictionary[Vector2i, float], goal: Callable) -> Array[Vector2i]:
	var parents := _explore(start, danger)
	var best := Vector2i(-1, -1)
	var best_steps := 1 << 20
	for cell: Vector2i in parents:
		if cell != start and goal.call(cell):
			var steps := _path_length(parents, cell)
			if steps < best_steps:
				best_steps = steps
				best = cell
	if best.x < 0:
		return []
	return _rebuild(parents, best)


## Parcours en largeur ; renvoie case → case précédente (le départ pointe sur lui-même).
func _explore(start: Vector2i, danger: Dictionary[Vector2i, float]) -> Dictionary:
	var cell_time := 1.0 / _runner.speed()
	var parents := { start: start }
	var steps := { start: 0 }
	var queue: Array[Vector2i] = [start]
	while not queue.is_empty():
		var cell: Vector2i = queue.pop_front()
		for direction in BlastMaze.DIRECTIONS:
			var next := cell + direction
			if parents.has(next) or not _game.is_walkable(next):
				continue

			if not _passable(next, steps[cell] + 1, cell_time, danger):
				continue
			parents[next] = cell
			steps[next] = steps[cell] + 1
			queue.append(next)
	return parents


## La case est-elle traversable si c'est la [param steps]-ième du trajet ? On y entre à mi-chemin
## de la précédente et on en sort à mi-chemin de la suivante ; comme le bot n'est pas forcément
## au centre de sa case au départ, on prend des bornes prudentes (une case de marge).
func _passable(cell: Vector2i, steps: int, cell_time: float, danger: Dictionary[Vector2i, float]) -> bool:
	if not danger.has(cell):
		return true
	var enter := maxf(steps - 1.0, 0.0) * cell_time
	var leave := (steps + 1.0) * cell_time
	var blow: float = danger[cell]
	if blow < 0.0:
		return enter > -blow + _profile.margin # En flammes : seulement une fois bien éteinte.
	return leave < blow - _profile.margin or enter > blow + BlastMaze.FLAME_TIME + _profile.margin


func _path_length(parents: Dictionary, cell: Vector2i) -> int:
	var length := 0
	while parents[cell] != cell:
		cell = parents[cell]
		length += 1
	return length


func _rebuild(parents: Dictionary, goal: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	var cell := goal
	while parents.has(cell) and parents[cell] != cell:
		path.push_front(cell)
		cell = parents[cell]
	return path

# --- Déplacement -------------------------------------------------------------------------

func _follow_path() -> void:
	var grid := BlastGrid.world_to_grid(_runner.position)
	while not _path.is_empty() and grid.distance_to(Vector2(_path[0])) < ARRIVE_DISTANCE:
		_path.pop_front()
	if _path.is_empty():
		_runner.input.move_direction = Vector2.ZERO
		return
	var next := _path[0]
	# Une bombe est apparue sur le chemin : on recalcule tout de suite.
	if not _game.is_walkable(next) and next != _runner.cell():
		_path.clear()
		_think_left = 0.0
		return
	var gap := Vector2(next) - grid
	var direction := Vector2(signf(gap.x), 0.0) if absf(gap.x) > absf(gap.y) else Vector2(0.0, signf(gap.y))
	_runner.input.move_direction = direction
