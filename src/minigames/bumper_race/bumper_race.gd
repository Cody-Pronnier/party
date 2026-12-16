class_name BumperRace
extends Minigame
## Mini-jeu « Autos tamponneuses ».
##
## Course de [constant LAPS] tours sur un petit circuit flottant, sans rambarde. On peut gagner
## de deux façons : boucler les tours en premier, ou être la dernière voiture encore sur la piste
## (les autres sont tombées dans le vide). Au temps limite, la voiture la plus avancée gagne.
##
## Les voitures sont simulées par le serveur (CharacterBody3D) et répliquées par leur
## MultiplayerSynchronizer ; le circuit est généré à l'identique sur tous les pairs.

const CAR_SCENE: PackedScene = preload("res://src/minigames/bumper_race/car/bumper_car.tscn")

const LAPS: int = 3
const TIME_LIMIT: float = 90.0
## Petit délai avant de déclarer le dernier survivant (laisse tomber les voitures en vol).
const FINISH_DELAY: float = 0.8
## Souffle d'un fantôme (voiture éliminée) : force de la poussée sur les voitures touchées.
const GHOST_PUSH: float = 7.0
const GRID_COLUMNS: int = 3
const GRID_SPACING := Vector2(2.4, 2.9)

const POSITION_COLORS: Array[Color] = [Color(1.0, 0.8, 0.25), Color(0.85, 0.88, 0.95), Color(0.9, 0.58, 0.35)]

var track: BumperTrack

var _cars: Dictionary[int, BumperCar] = {}
var _finishing: bool = false
var _standings_left: float = 0.0
var _standing_rows: Array[HBoxContainer] = []

@onready var _cars_root: Node3D = $Cars
@onready var _spawner: MultiplayerSpawner = $CarSpawner
@onready var _camera: Camera3D = $Camera3D
@onready var _timer_label: Label = %TimerLabel
@onready var _feed_label: Label = %FeedLabel
@onready var _standings: VBoxContainer = %Standings
@onready var _lap_label: Label = %LapLabel
@onready var _boost_bar: ProgressBar = %BoostBar
@onready var _local_panel: Control = %LocalPanel
@onready var _fall_sound: AudioStreamPlayer = $FallSound
@onready var _lap_sound: AudioStreamPlayer = $LapSound

var _local_laps: int = -2


func _on_setup() -> void:
	track = $Track as BumperTrack
	track.build()
	_place_camera()
	($Scenery as BumperRaceScenery).build(track.get_bounds())
	_spawner.spawn_function = _spawn_car
	_feed_label.text = ""
	_timer_label.text = str(ceili(TIME_LIMIT))
	_local_panel.visible = false
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.3, 0.85, 1.0)
	fill.set_corner_radius_all(6)
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0, 0, 0, 0.35)
	back.set_corner_radius_all(6)
	_boost_bar.add_theme_stylebox_override(&"fill", fill)
	_boost_bar.add_theme_stylebox_override(&"background", back)


func _on_server_spawn() -> void:
	for index in players.size():
		_spawner.spawn({ "peer_id": players[index].peer_id, "slot": index })


func _on_begin() -> void:
	_set_controls_enabled(true)


func _on_stop() -> void:
	_set_controls_enabled(false)


func _on_server_player_left(peer_id: int) -> void:
	var car: BumperCar = _cars.get(peer_id)
	if car:
		_cars.erase(peer_id)
		car.queue_free()
	_server_check_survivor()


func _on_server_despawn() -> void:
	for car in _cars_root.get_children():
		car.queue_free()


func _place_camera() -> void:
	var bounds := track.get_bounds()
	var extent := maxf(bounds.size.x, bounds.size.z * 1.75)
	var height := extent * 0.78
	var center := bounds.get_center()
	_camera.look_at_from_position(center + Vector3(0.0, height, height * 0.42), center + Vector3(0.0, 0.0, 0.6))
	_camera.v_offset = 1.5 # Laisse la place au tableau des scores en haut.


# --- Apparition --------------------------------------------------------------------------

## Exécutée sur tous les pairs avec les mêmes données → même résultat partout.
## Grille de départ derrière la ligne, par rangées de [constant GRID_COLUMNS].
func _spawn_car(data: Dictionary) -> Node:
	var peer_id: int = data.peer_id
	var slot: int = data.slot
	var info := get_player_info(peer_id)
	var row := slot / GRID_COLUMNS
	var column := slot % GRID_COLUMNS
	var forward := track.direction(0)
	var lateral := (column - (GRID_COLUMNS - 1) * 0.5) * GRID_SPACING.x
	var at := track.point(0) - forward * (1.8 + row * GRID_SPACING.y + (column % 2) * 0.6) \
			+ track.right(0) * lateral + Vector3.UP * 0.1
	var car: BumperCar = CAR_SCENE.instantiate()
	car.name = "Car_%d" % peer_id
	car.configure(peer_id, info, track, at, atan2(forward.x, forward.z))
	_cars[peer_id] = car
	car.tree_exiting.connect(func() -> void: _cars.erase(peer_id))
	if multiplayer.is_server():
		car.fell.connect(_server_on_car_fell)
		if info and info.is_bot:
			var brain := BumperBotBrain.new()
			brain.name = "BotBrain"
			brain.setup(car, self, info.bot_difficulty)
			car.add_child(brain)
	return car


func _set_controls_enabled(enabled: bool) -> void:
	for car: BumperCar in _cars.values():
		if is_instance_valid(car):
			car.controls_enabled = enabled


# --- Règles (serveur) --------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	super(delta)
	if not is_running:
		return
	_timer_label.text = str(ceili(maxf(TIME_LIMIT - elapsed, 0.0)))
	if not multiplayer.is_server() or _finishing:
		return
	for car in get_alive_cars():
		if car.progress >= LAPS * track.length:
			car.finished = true
			_finishing = true
			_rpc_crossed_line.rpc(car.peer_id)
			server_finish(car.peer_id)
			return
	if elapsed >= TIME_LIMIT:
		_finishing = true
		server_finish(_leader())


func _server_on_car_fell(peer_id: int) -> void:
	var fallen: BumperCar = _cars.get(peer_id)
	if fallen:
		server_make_ghost(peer_id, fallen.global_position)
	_rpc_car_fell.rpc(peer_id)
	_server_check_survivor()


func _server_check_survivor() -> void:
	if not is_running or _finishing:
		return
	var alive := get_alive_cars()
	if alive.size() > 1:
		return
	_finishing = true
	await get_tree().create_timer(FINISH_DELAY).timeout
	alive = get_alive_cars()
	server_finish(alive[0].peer_id if alive.size() == 1 else DRAW)


func _leader() -> int:
	var ranking := get_ranking()
	if ranking.is_empty() or ranking[0].is_out:
		return DRAW
	if ranking.size() > 1 and not ranking[1].is_out and is_equal_approx(ranking[0].progress, ranking[1].progress):
		return DRAW
	return ranking[0].peer_id


# --- Requêtes (tous les pairs) -----------------------------------------------------------

func get_alive_cars() -> Array[BumperCar]:
	var list: Array[BumperCar] = []
	for car: BumperCar in _cars.values():
		if is_instance_valid(car) and not car.is_queued_for_deletion() and not car.is_out:
			list.append(car)
	return list


## Voitures en course de la plus avancée à la moins avancée, puis les éliminées.
func get_ranking() -> Array[BumperCar]:
	var list: Array[BumperCar] = []
	for car: BumperCar in _cars.values():
		if is_instance_valid(car) and not car.is_queued_for_deletion():
			list.append(car)
	list.sort_custom(func(a: BumperCar, b: BumperCar) -> bool:
		if a.is_out != b.is_out:
			return b.is_out
		return a.progress > b.progress)
	return list


# --- Interface (tous les pairs) ----------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _rpc_car_fell(peer_id: int) -> void:
	var info := get_player_info(peer_id)
	_feed_label.text = tr(&"BUMPER_FELL") % (info.display_name if info else "?")
	_feed_label.modulate = Color(1.0, 0.5, 0.5)
	_pop(_feed_label)
	_fall_sound.play()
	if peer_id == multiplayer.get_unique_id():
		Settings.vibrate(0.7, 0.5, 0.4)


@rpc("authority", "call_local", "reliable")
func _rpc_crossed_line(peer_id: int) -> void:
	var info := get_player_info(peer_id)
	_feed_label.text = tr(&"BUMPER_FINISHED") % (info.display_name if info else "?")
	_feed_label.modulate = Color(1.0, 0.85, 0.35)
	_pop(_feed_label)


func _process(delta: float) -> void:
	_standings_left -= delta
	if _standings_left <= 0.0 and track:
		_standings_left = 0.2
		_refresh_standings()
	_update_local_panel()


func _refresh_standings() -> void:
	var ranking := get_ranking()
	while _standing_rows.size() < ranking.size():
		var row := HBoxContainer.new()
		row.add_theme_constant_override(&"separation", 10)
		for i in 3:
			var label := Label.new()
			label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			label.add_theme_font_size_override(&"font_size", 20)
			row.add_child(label)
		(row.get_child(0) as Label).custom_minimum_size = Vector2(34, 0)
		(row.get_child(1) as Label).custom_minimum_size = Vector2(150, 0)
		(row.get_child(1) as Label).clip_text = true
		_standings.add_child(row)
		_standing_rows.append(row)
	for i in _standing_rows.size():
		var row := _standing_rows[i]
		row.visible = i < ranking.size()
		if not row.visible:
			continue
		var car := ranking[i]
		var place := row.get_child(0) as Label
		var name_label := row.get_child(1) as Label
		var lap_label := row.get_child(2) as Label
		place.text = str(i + 1) if not car.is_out else "✕"
		place.modulate = POSITION_COLORS[i] if i < POSITION_COLORS.size() and not car.is_out else Color(1, 1, 1, 0.6)
		name_label.text = car.player_name
		name_label.modulate = car.player_color.lightened(0.35) if not car.is_out else Color(1, 1, 1, 0.35)
		lap_label.text = tr(&"BUMPER_OUT") if car.is_out else "%d/%d" % [_lap_of(car), LAPS]
		lap_label.modulate = Color(1, 0.5, 0.5, 0.7) if car.is_out else Color(1, 1, 1, 0.8)


## Tour en cours (1 … LAPS) d'après la progression répliquée.
func _lap_of(car: BumperCar) -> int:
	return clampi(floori(car.progress / track.length) + 1, 1, LAPS)


func _update_local_panel() -> void:
	var car: BumperCar = _cars.get(multiplayer.get_unique_id())
	if car == null or not is_instance_valid(car) or car.is_out:
		_local_panel.visible = false
		return
	_local_panel.visible = true
	var lap := _lap_of(car)
	if lap != _local_laps:
		if _local_laps >= 1 and is_running:
			_lap_sound.play()
			_pop(_lap_label)
		_local_laps = lap
	_lap_label.text = tr(&"BUMPER_FINAL_LAP") if lap == LAPS else tr(&"BUMPER_LAP") % [lap, LAPS]
	# La recharge du coup de boutoir n'est connue que du serveur : on l'estime localement.
	if multiplayer.is_server():
		_boost_bar.value = 1.0 - car.boost_cooldown_left / car.boost_cooldown
	else:
		if car.is_boosting:
			_boost_bar.value = 0.0
		_boost_bar.value = minf(_boost_bar.value + get_process_delta_time() / car.boost_cooldown, 1.0)


func _pop(control: Control) -> void:
	control.pivot_offset = control.size * 0.5
	control.scale = Vector2.ONE * 1.4
	create_tween().tween_property(control, ^"scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)


# --- Fantômes farceurs ---------------------------------------------------------------------

func ghosts_enabled() -> bool:
	return true


func ghost_bounds() -> Rect2:
	var box := track.get_bounds()
	return Rect2(box.position.x, box.position.z, box.size.x, box.size.z)


func ghost_targets() -> Array[Vector3]:
	var targets: Array[Vector3] = []
	for car in get_alive_cars():
		targets.append(car.global_position)
	return targets


## Souffle : les voitures sous le fantôme sont poussées de côté et perdent le contrôle un instant.
func _server_ghost_blast(_ghost_peer_id: int, at: Vector3) -> void:
	for car in get_alive_cars():
		var flat := Vector2(car.global_position.x - at.x, car.global_position.z - at.z)
		if flat.length() <= ghost_blast_radius():
			car.receive_bump(ghost_push_direction(at, car.global_position), GHOST_PUSH)
