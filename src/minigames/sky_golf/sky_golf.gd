class_name SkyGolf
extends Minigame
## Mini-jeu « Golf des nuages ».
##
## Tout le monde joue en même temps sur le même trou, sur un parcours qui flotte dans le vide.
## On vise (gauche / droite), on dose (maintenir l'action principale), on tire en relâchant ;
## on ne peut retirer que balle arrêtée. Les balles se percutent : une balle qui tombe juste
## après avoir été touchée par une autre est éliminée ; tombée toute seule, elle revient à son
## dernier point de tir. Première balle dans le trou ou dernière en jeu = vainqueur ; au temps
## limite, la plus proche du trou l'emporte.

const BALL_SCENE: PackedScene = preload("res://src/minigames/sky_golf/ball/golf_ball.tscn")
const TIME_LIMIT: float = 100.0
## Une chute moins de [constant HIT_BLAME_TIME] s après un choc compte comme une éjection.
const HIT_BLAME_TIME: float = 4.0
## Au-delà de cette vitesse, la balle saute par-dessus le trou.
const CUP_MAX_SPEED: float = 7.0
const RESPAWN_DELAY: float = 0.8
const FINISH_DELAY: float = 0.6
## Souffle d'un fantôme (balle éjectée) : vitesse donnée aux balles touchées.
const GHOST_PUSH: float = 4.5

var _balls: Dictionary[int, GolfBall] = {}
var _finishing: bool = false

@onready var _course: GolfCourse = $Course
@onready var _balls_root: Node3D = $Balls
@onready var _spawner: MultiplayerSpawner = $BallSpawner
@onready var _camera: Camera3D = $Camera3D
@onready var _timer_label: Label = %TimerLabel
@onready var _feed_label: Label = %FeedLabel
@onready var _local_panel: Control = %LocalPanel
@onready var _status_label: Label = %StatusLabel
@onready var _power_bar: ProgressBar = %PowerBar
@onready var _strokes_label: Label = %StrokesLabel
@onready var _fall_sound: AudioStreamPlayer = $FallSound
@onready var _cup_sound: AudioStreamPlayer = $CupSound


func _on_setup() -> void:
	_course.build()
	($Scenery as SkyGolfScenery).build()
	_spawner.spawn_function = _spawn_ball
	_camera.look_at_from_position(Vector3(0.0, 31.0, 17.0), Vector3(0.0, 0.0, 0.8))
	_camera.v_offset = 1.4 # Laisse la place au tableau des scores en haut.
	_feed_label.text = ""
	_timer_label.text = str(ceili(TIME_LIMIT))
	_local_panel.visible = false
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(1.0, 0.78, 0.25)
	fill.set_corner_radius_all(7)
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0, 0, 0, 0.35)
	back.set_corner_radius_all(7)
	_power_bar.add_theme_stylebox_override(&"fill", fill)
	_power_bar.add_theme_stylebox_override(&"background", back)


func _on_server_spawn() -> void:
	for index in players.size():
		_spawner.spawn({ "peer_id": players[index].peer_id, "slot": index, "count": players.size() })


func _on_begin() -> void:
	_set_controls_enabled(true)
	if multiplayer.is_server():
		for ball: GolfBall in _balls.values():
			ball.server_start()


func _on_stop() -> void:
	_set_controls_enabled(false)


func _on_server_player_left(peer_id: int) -> void:
	var ball: GolfBall = _balls.get(peer_id)
	if ball:
		_balls.erase(peer_id)
		ball.queue_free()
	_server_check_survivor()


func _on_server_despawn() -> void:
	for ball in _balls_root.get_children():
		ball.queue_free()


# --- Apparition --------------------------------------------------------------------------

## Exécutée sur tous les pairs avec les mêmes données → même résultat partout.
func _spawn_ball(data: Dictionary) -> Node:
	var peer_id: int = data.peer_id
	var info := get_player_info(peer_id)
	var ball: GolfBall = BALL_SCENE.instantiate()
	ball.name = "Ball_%d" % peer_id
	ball.configure(peer_id, info, GolfCourse.tee_position(data.slot, data.count))
	_balls[peer_id] = ball
	ball.tree_exiting.connect(func() -> void: _balls.erase(peer_id))
	if multiplayer.is_server():
		ball.fell.connect(_server_on_ball_fell)
		if info and info.is_bot:
			var brain := GolfBotBrain.new()
			brain.name = "BotBrain"
			brain.setup(ball, self, info.bot_difficulty)
			ball.add_child(brain)
	return ball


func _set_controls_enabled(enabled: bool) -> void:
	for ball: GolfBall in _balls.values():
		if is_instance_valid(ball):
			ball.controls_enabled = enabled


# --- Règles (serveur) --------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	super(delta)
	_course.update_spinner(elapsed)
	if not is_running:
		return
	_timer_label.text = str(ceili(maxf(TIME_LIMIT - elapsed, 0.0)))
	if not multiplayer.is_server() or _finishing:
		return
	for ball in get_active_balls():
		var offset := ball.global_position - GolfCourse.CUP
		var speed := Vector2(ball.linear_velocity.x, ball.linear_velocity.z).length()
		if Vector2(offset.x, offset.z).length() < GolfCourse.CUP_RADIUS and absf(offset.y) < 0.6 and speed < CUP_MAX_SPEED:
			_finishing = true
			ball.server_sink(GolfCourse.CUP)
			_rpc_sunk.rpc(ball.peer_id, ball.strokes)
			await get_tree().create_timer(FINISH_DELAY).timeout
			server_finish(ball.peer_id)
			return
	if elapsed >= TIME_LIMIT:
		_finishing = true
		server_finish(_closest_to_cup())


func _server_on_ball_fell(ball: GolfBall) -> void:
	if not is_running or ball.is_out or ball.is_sunk:
		return
	var now := Time.get_ticks_msec() / 1000.0
	var hitter := ball.last_hitter if now - ball.last_hit_time < HIT_BLAME_TIME else 0
	if hitter != 0 and _balls.has(hitter):
		ball.server_eliminate()
		_rpc_knocked_out.rpc(hitter, ball.peer_id)
		server_make_ghost(ball.peer_id, ball.global_position)
		_server_check_survivor()
	else:
		# Tombée toute seule : retour au dernier point de tir.
		ball.freeze = true
		ball.is_ready = false
		_rpc_fell_alone.rpc(ball.peer_id)
		await get_tree().create_timer(RESPAWN_DELAY).timeout
		if is_instance_valid(ball) and is_running:
			ball.server_respawn(ball.last_shot_position)


func _server_check_survivor() -> void:
	if not is_running or _finishing:
		return
	var active := get_active_balls()
	if active.size() > 1:
		return
	_finishing = true
	await get_tree().create_timer(FINISH_DELAY).timeout
	active = get_active_balls()
	server_finish(active[0].peer_id if active.size() == 1 else DRAW)


func _closest_to_cup() -> int:
	var best_peer := DRAW
	var best := INF
	for ball in get_active_balls():
		var distance := Vector2(ball.global_position.x - GolfCourse.CUP.x, ball.global_position.z - GolfCourse.CUP.z).length()
		if distance < best - 0.01:
			best = distance
			best_peer = ball.peer_id
		elif absf(distance - best) <= 0.01:
			best_peer = DRAW
	return best_peer


# --- Requêtes (tous les pairs) -----------------------------------------------------------

## Balles encore en jeu (ni éliminées, ni dans le trou).
func get_active_balls() -> Array[GolfBall]:
	var list: Array[GolfBall] = []
	for ball: GolfBall in _balls.values():
		if is_instance_valid(ball) and not ball.is_queued_for_deletion() and not ball.is_out and not ball.is_sunk:
			list.append(ball)
	return list


## Amortissement des balles (pour que l'IA dose ses tirs).
func ball_damping() -> float:
	return GolfBall.DAMPING


# --- Interface (tous les pairs) ----------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _rpc_knocked_out(hitter_id: int, victim_id: int) -> void:
	if hitter_id == Network.local_peer_id() and Achievements.bump_round(&"golf_ejects") >= Achievements.GOLF_SNIPER_EJECTS:
		Achievements.unlock(Achievements.GOLF_SNIPER)
	var hitter := get_player_info(hitter_id)
	var victim := get_player_info(victim_id)
	_feed(tr(&"GOLF_KNOCKED_OUT") % [hitter.display_name if hitter else "?", victim.display_name if victim else "?"],
		hitter.color.lightened(0.35) if hitter else Color.WHITE)
	_fall_sound.play()
	if victim_id == multiplayer.get_unique_id():
		Settings.vibrate(0.7, 0.6, 0.4)


@rpc("authority", "call_local", "reliable")
func _rpc_fell_alone(peer_id: int) -> void:
	var info := get_player_info(peer_id)
	_feed(tr(&"GOLF_FELL_ALONE") % (info.display_name if info else "?"), Color(1.0, 1.0, 1.0, 0.85))
	_fall_sound.pitch_scale = 1.3
	_fall_sound.play()


@rpc("authority", "call_local", "reliable")
func _rpc_sunk(peer_id: int, strokes: int) -> void:
	var info := get_player_info(peer_id)
	_feed(tr(&"GOLF_SUNK") % [info.display_name if info else "?", strokes], Color(1.0, 0.85, 0.35))
	_cup_sound.play()


func _feed(text: String, color: Color) -> void:
	_feed_label.text = text
	_feed_label.modulate = color
	_feed_label.pivot_offset = _feed_label.size * 0.5
	_feed_label.scale = Vector2.ONE * 1.4
	create_tween().tween_property(_feed_label, ^"scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)


func _process(_delta: float) -> void:
	var ball: GolfBall = _balls.get(multiplayer.get_unique_id())
	if ball == null or not is_instance_valid(ball) or not is_running:
		_local_panel.visible = false
		return
	_local_panel.visible = true
	_power_bar.value = ball.aim.power if ball.aim.charging else 0.0
	if ball.is_out:
		_status_label.text = tr(&"GOLF_YOU_OUT")
		_status_label.modulate = Color(1.0, 0.45, 0.45)
	elif ball.is_sunk:
		_status_label.text = tr(&"GOLF_YOU_SUNK")
		_status_label.modulate = Color(1.0, 0.85, 0.35)
	elif ball.is_ready:
		_status_label.text = tr(&"GOLF_YOUR_SHOT")
		_status_label.modulate = Color(0.55, 1.0, 0.6)
	else:
		_status_label.text = tr(&"GOLF_ROLLING")
		_status_label.modulate = Color(1, 1, 1, 0.7)
	_strokes_label.text = tr(&"GOLF_STROKES") % ball.strokes



# --- Fantômes farceurs ---------------------------------------------------------------------

func ghosts_enabled() -> bool:
	return true


func ghost_bounds() -> Rect2:
	return Rect2(-21.0, -7.5, 42.0, 15.5)


func ghost_height() -> float:
	return 2.6


func ghost_blast_radius() -> float:
	return 2.2


func ghost_targets() -> Array[Vector3]:
	var targets: Array[Vector3] = []
	for ball in get_active_balls():
		targets.append(ball.global_position)
	return targets


## Souffle : un coup de vent pousse les balles sous le fantôme (sans compter comme un choc :
## une balle qui tombe à cause du vent revient à son dernier tir).
func _server_ghost_blast(_ghost_peer_id: int, at: Vector3) -> void:
	for ball in get_active_balls():
		if ball.freeze:
			continue
		var flat := Vector2(ball.global_position.x - at.x, ball.global_position.z - at.z)
		if flat.length() <= ghost_blast_radius():
			ball.linear_velocity += ghost_push_direction(at, ball.global_position) * GHOST_PUSH
