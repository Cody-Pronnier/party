class_name MarbleGuard
extends Minigame
## Mini-jeu « Gardiens des billes » : chaque joueur garde un but avec son vaisseau.
## Des billes jaillissent du centre ; renvoyez-les vers les buts adverses.
## Chaque bille encaissée coûte une vie ; à zéro, le but est muré et le joueur éliminé.
## Dernier gardien en lice = vainqueur (au temps limite : le plus de vies restantes).
##
## Les billes sont simulées « à la main » par le serveur (cercles contre segments) :
## c'est simple, déterministe et suffisant pour un jeu vu de dessus.

const PADDLE_SCENE: PackedScene = preload("res://src/minigames/marble_guard/paddle/guard_paddle.tscn")
const BALL_SCENE: PackedScene = preload("res://src/minigames/marble_guard/ball/marble_ball.tscn")

const START_LIVES: int = 4
const TIME_LIMIT: float = 120.0
const FINISH_DELAY: float = 1.0
const GHOST_DEFLECT: float = 0.8 ## Part de la vitesse redirigée vers l'extérieur du souffle.

@export_group("Balls")
@export var first_spawn_delay: float = 0.6
@export var spawn_interval: float = 1.5
@export var start_speed: float = 8.5
@export var late_speed: float = 14.0
## Durée pour passer de [member start_speed] à [member late_speed].
@export var speed_ramp_time: float = 60.0
@export var max_speed: float = 18.0
@export var smash_multiplier: float = 1.3
@export var hit_speedup: float = 1.02
## Angle de renvoi maximal quand la bille touche l'extrémité de la palette.
@export_range(0.0, 1.4) var max_deflect_angle: float = 0.7
## Dispersion de la direction de lancement (radians).
@export var launch_spread: float = 0.45
@export var ball_max_age: float = 30.0
## Après ce délai, une bille supplémentaire entre en jeu toutes les [member frenzy_interval] s.
@export var frenzy_delay: float = 30.0
@export var frenzy_interval: float = 12.0

const SUBSTEPS: int = 2

var _lives: Dictionary[int, int] = {}
var _alive: Array[int] = []
var _paddles: Dictionary[int, GuardPaddle] = {}
var _spawn_timer: float = 0.0
var _next_ball_id: int = 0
var _finishing: bool = false
var _rng := RandomNumberGenerator.new()
var _camera_shake: float = 0.0
var _camera_base: Transform3D

@onready var _arena: MarbleArena = $Arena
@onready var _paddles_root: Node3D = $Paddles
@onready var _balls_root: Node3D = $Balls
@onready var _paddle_spawner: MultiplayerSpawner = $PaddleSpawner
@onready var _ball_spawner: MultiplayerSpawner = $BallSpawner
@onready var _camera: Camera3D = $Camera3D
@onready var _launcher_crystal: Node3D = $Launcher/Crystal
@onready var _hit_sound: AudioStreamPlayer3D = $HitSound
@onready var _goal_sound: AudioStreamPlayer = $GoalSound
@onready var _launch_sound: AudioStreamPlayer = $LaunchSound
@onready var _timer_label: Label = %TimerLabel
@onready var _feed_label: Label = %FeedLabel
@onready var _lives_label: Label = %LivesLabel


func _on_setup() -> void:
	_rng.randomize()
	_arena.build(players.size())
	($Scenery as MarbleGuardScenery).build(_arena.apothem / cos(PI / _arena.side_count) + 0.6)
	_paddle_spawner.spawn_function = _spawn_paddle
	_ball_spawner.spawn_function = _spawn_ball
	_feed_label.text = ""
	_timer_label.text = str(ceili(TIME_LIMIT))
	_set_local_lives(START_LIVES if local_index_of_me() >= 0 else -1)
	# Chaque joueur voit l'arène depuis son propre but (spectateur : côté 0).
	var local_index := local_index_of_me()
	_place_camera(_arena.side_for_player(local_index, players.size()) if local_index >= 0 else 0)


func _on_server_spawn() -> void:
	_alive.clear()
	_lives.clear()
	for index in players.size():
		var info := players[index]
		_paddle_spawner.spawn({ "peer_id": info.peer_id, "side": _arena.side_for_player(index, players.size()) })
		_alive.append(info.peer_id)
		_lives[info.peer_id] = START_LIVES


func _on_begin() -> void:
	_spawn_timer = first_spawn_delay
	_set_controls_enabled(true)


func _on_stop() -> void:
	_set_controls_enabled(false)


func _on_server_player_left(peer_id: int) -> void:
	_server_eliminate(peer_id)


func _on_server_despawn() -> void:
	for node in _paddles_root.get_children() + _balls_root.get_children():
		node.queue_free()


func _process(delta: float) -> void:
	_launcher_crystal.rotate_y(delta * 1.5)
	# Secousse de caméra quand on encaisse un but.
	if _camera_shake > 0.0:
		_camera_shake = maxf(_camera_shake - delta * 2.5, 0.0)
		var jitter := Vector3(randf_range(-1, 1), randf_range(-1, 1), 0.0) * _camera_shake * 0.35
		_camera.transform = _camera_base.translated_local(jitter)
	else:
		_camera.transform = _camera_base


func _physics_process(delta: float) -> void:
	super(delta)
	if not is_running:
		return
	_timer_label.text = str(ceili(maxf(TIME_LIMIT - elapsed, 0.0)))
	if not multiplayer.is_server():
		return
	_server_update_spawning(delta)
	_server_simulate_balls(delta)
	if elapsed >= TIME_LIMIT and not _finishing:
		server_finish(_most_lives())


# --- Apparition --------------------------------------------------------------------------

## Exécutée sur tous les pairs avec les mêmes données → même résultat partout.
func _spawn_paddle(data: Dictionary) -> Node:
	var peer_id: int = data.peer_id
	var side: int = data.side
	var info := get_player_info(peer_id)
	var paddle: GuardPaddle = PADDLE_SCENE.instantiate()
	paddle.name = "Paddle_%d" % peer_id
	paddle.configure(peer_id, info, _arena, side)
	_paddles[peer_id] = paddle
	_arena.assign_side(side, peer_id, info.color if info else Color.WHITE,
			info.display_name if info else "?", START_LIVES)
	if multiplayer.is_server() and info and info.is_bot:
		var brain := MarbleBotBrain.new()
		brain.name = "BotBrain"
		brain.setup(paddle, self, info.bot_difficulty)
		paddle.add_child(brain)
	return paddle


func _spawn_ball(data: Dictionary) -> Node:
	var ball: MarbleBall = BALL_SCENE.instantiate()
	ball.name = "Ball_%d" % data.id
	ball.position = data.position
	return ball


func _set_controls_enabled(enabled: bool) -> void:
	for paddle: GuardPaddle in _paddles.values():
		if is_instance_valid(paddle):
			paddle.controls_enabled = enabled


func _place_camera(side: int) -> void:
	var n := _arena.side_normal(side)
	var a := _arena.apothem
	var eye := n * (a + 6.5) + Vector3.UP * (a * 1.55 + 4.0)
	_camera_base = Transform3D.IDENTITY.translated(eye).looking_at(-n * a * 0.15, Vector3.UP)
	_camera.transform = _camera_base


# --- Simulation des billes (serveur) -----------------------------------------------------

func _server_update_spawning(delta: float) -> void:
	_spawn_timer -= delta
	if _spawn_timer > 0.0 or _alive.is_empty():
		return
	if get_balls().size() >= max_balls():
		_spawn_timer = 0.3
		return
	_spawn_timer = spawn_interval
	# Lancée vers un gardien encore en lice, avec un peu de dispersion.
	var target_side := _arena.side_of_peer(_alive[_rng.randi() % _alive.size()])
	var direction := _arena.side_normal(target_side).rotated(Vector3.UP, _rng.randf_range(-launch_spread, launch_spread))
	var ball := _ball_spawner.spawn({ "id": _next_ball_id, "position": Vector3(0.0, MarbleBall.RADIUS, 0.0) }) as MarbleBall
	_next_ball_id += 1
	ball.velocity = direction * current_base_speed()
	_rpc_ball_launched.rpc()


func _server_simulate_balls(delta: float) -> void:
	var step := delta / SUBSTEPS
	for ball in get_balls():
		ball.age += delta
		ball.hit_cooldown = maxf(ball.hit_cooldown - delta, 0.0)
		if ball.age > ball_max_age:
			ball.queue_free()
			continue
		for i in SUBSTEPS:
			ball.position += ball.velocity * step
			_collide_paddles(ball)
			var scored_side := _collide_sides(ball)
			if scored_side >= 0:
				_server_goal(scored_side, ball)
				break


## Rebond sur les murs ; renvoie l'indice du côté si la bille est entrée dans un but.
func _collide_sides(ball: MarbleBall) -> int:
	var r := MarbleBall.RADIUS
	var a := _arena.apothem
	for side in _arena.side_count:
		var n := _arena.side_normal(side)
		var depth := ball.position.dot(n)
		if depth <= a - r:
			continue
		var along := ball.position.dot(_arena.side_right(side))
		if _arena.is_goal_open(side) and (absf(along) < _arena.goal_half_width or depth > a):
			if depth > a + r:
				return side
			continue
		# Mur (ou poteau) : réflexion de la vitesse sur la normale.
		var normal_speed := ball.velocity.dot(n)
		if normal_speed > 0.0:
			ball.velocity -= n * normal_speed * 2.0
		ball.position -= n * (depth - (a - r))
	return -1


func _collide_paddles(ball: MarbleBall) -> void:
	for paddle: GuardPaddle in _paddles.values():
		if paddle.is_out:
			continue
		var center := paddle.get_center()
		var axis := paddle.get_axis()
		var relative := ball.position - center
		relative.y = 0.0
		var along := relative.dot(axis)
		var closest := center + axis * clampf(along, -paddle.half_length, paddle.half_length)
		var separation := ball.position - closest
		separation.y = 0.0
		var min_distance := MarbleBall.RADIUS + GuardPaddle.RADIUS
		if separation.length() >= min_distance:
			continue
		var push := separation.normalized() if separation.length() > 0.001 else -_arena.side_normal(paddle.side)
		ball.position = Vector3(closest.x, ball.position.y, closest.z) + push * min_distance
		var outward := _arena.side_normal(paddle.side)
		if ball.hit_cooldown > 0.0 or (ball.velocity.dot(outward) < 0.0 and not paddle.is_smashing):
			continue
		# Renvoi façon casse-briques : l'angle dépend du point d'impact sur la palette
		# et (un peu) de son mouvement → on peut viser un adversaire.
		var hit := clampf(along / (paddle.half_length + GuardPaddle.RADIUS), -1.0, 1.0)
		var angle := hit * max_deflect_angle + clampf(paddle.velocity / paddle.max_speed, -1.0, 1.0) * 0.25
		var speed := ball.velocity.length() * hit_speedup
		if paddle.is_smashing:
			speed *= smash_multiplier
		speed = clampf(speed, current_base_speed(), max_speed)
		ball.velocity = (-outward * cos(angle) + axis * sin(angle)) * speed
		ball.hit_cooldown = 0.12
		ball.last_hit_by = paddle.peer_id
		_rpc_ball_hit.rpc(ball.position, paddle.is_smashing)
		return


## Nombre de billes simultanées : une par gardien, puis de plus en plus (frénésie).
func max_balls() -> int:
	var frenzy := floori(maxf(elapsed - frenzy_delay, 0.0) / frenzy_interval) + (1 if elapsed > frenzy_delay else 0)
	return maxi(_alive.size() - 1, 2) + frenzy


func current_base_speed() -> float:
	return lerpf(start_speed, late_speed, clampf(elapsed / speed_ramp_time, 0.0, 1.0))


# --- Règles (serveur) --------------------------------------------------------------------

func _server_goal(side: int, ball: MarbleBall) -> void:
	var peer_id := _arena.side_owner(side)
	var scorer := ball.last_hit_by
	ball.queue_free()
	if not peer_id in _alive:
		return
	_lives[peer_id] -= 1
	_rpc_goal.rpc(peer_id, side, _lives[peer_id], scorer)
	if _lives[peer_id] <= 0:
		_server_eliminate(peer_id)


func _server_eliminate(peer_id: int) -> void:
	if not peer_id in _alive:
		return
	_alive.erase(peer_id)
	var paddle: GuardPaddle = _paddles.get(peer_id)
	if paddle:
		paddle.knock_out()
		server_make_ghost(peer_id, paddle.global_position)
	_rpc_player_out.rpc(peer_id, _arena.side_of_peer(peer_id))
	_server_check_winner()


func _server_check_winner() -> void:
	if not is_running or _finishing or _alive.size() > 1:
		return
	_finishing = true
	await get_tree().create_timer(FINISH_DELAY).timeout
	_finishing = false
	server_finish(_alive[0] if _alive.size() == 1 else DRAW)


func _most_lives() -> int:
	var best_peer := DRAW
	var best_lives := 0
	for peer_id in _alive:
		var lives: int = _lives[peer_id]
		if lives > best_lives:
			best_lives = lives
			best_peer = peer_id
		elif lives == best_lives:
			best_peer = DRAW
	return best_peer


# --- Interface (tous les pairs) ----------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _rpc_goal(peer_id: int, side: int, lives: int, scorer: int) -> void:
	_arena.set_lives(side, lives)
	if peer_id == multiplayer.get_unique_id():
		_set_local_lives(lives)
	var victim := get_player_info(peer_id)
	var shooter := get_player_info(scorer)
	var victim_name := victim.display_name if victim else "?"
	if shooter and scorer != peer_id:
		_feed_label.text = tr(&"MARBLE_GOAL_BY") % [shooter.display_name, victim_name]
	else:
		_feed_label.text = tr(&"MARBLE_GOAL") % victim_name
	_goal_sound.play()
	if peer_id == multiplayer.get_unique_id():
		_camera_shake = 1.0
		Settings.vibrate(0.4, 0.2, 0.25)


@rpc("authority", "call_local", "reliable")
func _rpc_player_out(peer_id: int, side: int) -> void:
	if side >= 0:
		_arena.close_goal(side)
	var info := get_player_info(peer_id)
	_feed_label.text = tr(&"MARBLE_PLAYER_OUT") % (info.display_name if info else "?")


@rpc("authority", "call_local", "unreliable")
func _rpc_ball_hit(at: Vector3, smashed: bool) -> void:
	_hit_sound.global_position = at
	_hit_sound.pitch_scale = randf_range(1.2, 1.4) if smashed else randf_range(0.9, 1.1)
	_hit_sound.play()


@rpc("authority", "call_local", "unreliable")
func _rpc_ball_launched() -> void:
	_launch_sound.pitch_scale = randf_range(0.6, 0.7)
	_launch_sound.play()
	var tween := create_tween()
	tween.tween_property(_launcher_crystal, ^"scale", Vector3.ONE * 1.35, 0.08)
	tween.tween_property(_launcher_crystal, ^"scale", Vector3.ONE, 0.25)


# --- Requêtes utilisées par les IA (serveur) ---------------------------------------------

func get_balls() -> Array[MarbleBall]:
	var balls: Array[MarbleBall] = []
	for child in _balls_root.get_children():
		if child is MarbleBall and not child.is_queued_for_deletion():
			balls.append(child)
	return balls


func get_alive_peers() -> Array[int]:
	return _alive


func get_lives(peer_id: int) -> int:
	return _lives.get(peer_id, 0)


func get_arena() -> MarbleArena:
	return _arena


# --- HUD ---------------------------------------------------------------------------------

func local_index_of_me() -> int:
	return players.find_custom(func(p: PlayerInfo) -> bool: return p.peer_id == multiplayer.get_unique_id())


## Affiche les vies du joueur local (son propre but est hors champ). -1 = spectateur.
func _set_local_lives(lives: int) -> void:
	_lives_label.visible = lives >= 0
	_lives_label.text = tr(&"MARBLE_YOUR_LIVES") % maxi(lives, 0)


# --- Fantômes farceurs ---------------------------------------------------------------------

func ghosts_enabled() -> bool:
	return true


func ghost_bounds() -> Rect2:
	var reach := _arena.apothem - 0.6
	return Rect2(-reach, -reach, reach * 2.0, reach * 2.0)


func ghost_blast_radius() -> float:
	return 2.6


func ghost_targets() -> Array[Vector3]:
	var targets: Array[Vector3] = []
	for ball in get_balls():
		targets.append(ball.global_position)
	return targets


## Souffle : les billes proches sont déviées (et accélérées) loin du fantôme.
func _server_ghost_blast(ghost_peer_id: int, at: Vector3) -> void:
	for ball in get_balls():
		var flat := Vector2(ball.global_position.x - at.x, ball.global_position.z - at.z)
		if flat.length() > ghost_blast_radius():
			continue
		var speed := maxf(ball.velocity.length(), current_base_speed()) * 1.15
		var away := ghost_push_direction(at, ball.global_position)
		var heading := ball.velocity.normalized().lerp(away, GHOST_DEFLECT)
		heading.y = 0.0
		ball.velocity = (heading if heading.length_squared() > 0.01 else away).normalized() * speed
		ball.last_hit_by = ghost_peer_id
