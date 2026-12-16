class_name SlotRace
extends Minigame
## Mini-jeu « Course sur rails » : des petites voitures guidées par un rail.
## On ne contrôle que l'accélérateur et le frein. Trop vite dans un virage, la voiture
## dérape puis sort du rail (et repart arrêtée) ; trop prudent, les autres vous doublent.
## Premier à boucler [constant LAPS] tours = vainqueur (au temps limite : le plus avancé).

const CAR_SCENE: PackedScene = preload("res://src/minigames/slot_race/car/slot_car.tscn")

const LAPS: int = 4
const TIME_LIMIT: float = 100.0

var _cars: Dictionary[int, SlotCar] = {}
var _finishing: bool = false
var _local_lap: int = 0

@onready var _track: SlotTrack = $Track
@onready var _cars_root: Node3D = $Cars
@onready var _spawner: MultiplayerSpawner = $CarSpawner
@onready var _camera: Camera3D = $Camera3D
@onready var _timer_label: Label = %TimerLabel
@onready var _lap_label: Label = %LapLabel
@onready var _rank_label: Label = %RankLabel
@onready var _speed_bar: ProgressBar = %SpeedBar
@onready var _slip_bar: ProgressBar = %SlipBar
@onready var _dashboard: Control = %Dashboard
@onready var _feed_label: Label = %FeedLabel
@onready var _engine_sound: AudioStreamPlayer = $EngineSound
@onready var _skid_sound: AudioStreamPlayer = $SkidSound
@onready var _crash_sound: AudioStreamPlayer = $CrashSound
@onready var _lap_sound: AudioStreamPlayer = $LapSound


func _on_setup() -> void:
	_track.build(players.size())
	_spawner.spawn_function = _spawn_car
	_feed_label.text = ""
	_timer_label.text = str(ceili(TIME_LIMIT))
	_dashboard.visible = false
	_place_camera()
	($Scenery as SlotRaceScenery).build(_track.get_bounds(), _track.half_width * 2.0)
	(_engine_sound.stream as AudioStreamOggVorbis).loop = true
	(_skid_sound.stream as AudioStreamOggVorbis).loop = true


func _on_server_spawn() -> void:
	for index in players.size():
		_spawner.spawn({ "peer_id": players[index].peer_id, "lane": index })


func _on_begin() -> void:
	_set_controls_enabled(true)
	if _cars.has(multiplayer.get_unique_id()):
		_engine_sound.play()


func _on_stop() -> void:
	_set_controls_enabled(false)
	_engine_sound.stop()
	_skid_sound.stop()


func _on_server_player_left(peer_id: int) -> void:
	var car: SlotCar = _cars.get(peer_id)
	if car:
		car.queue_free()
	if _cars.size() <= 2 and is_running and not _finishing:
		# Plus qu'un concurrent (celui qui part est encore compté) : il gagne.
		for other_id in _cars:
			if other_id != peer_id:
				server_finish(other_id)
				return


func _on_server_despawn() -> void:
	for car in _cars_root.get_children():
		car.queue_free()


func _physics_process(delta: float) -> void:
	super(delta)
	if not is_running:
		return
	_timer_label.text = str(ceili(maxf(TIME_LIMIT - elapsed, 0.0)))
	if not multiplayer.is_server():
		return
	var race_length := LAPS * _track.length
	for car: SlotCar in _cars.values():
		if car.distance >= race_length and car.state_machine.current_state_name == SlotCar.STATE_RACING:
			car.state_machine.transition_to(SlotCar.STATE_FINISHED)
			if not _finishing:
				_finishing = true
				_rpc_finished.rpc(car.peer_id)
				server_finish(car.peer_id)
	if elapsed >= TIME_LIMIT and not _finishing:
		server_finish(_leader())


func _process(_delta: float) -> void:
	_update_hud()


# --- Apparition --------------------------------------------------------------------------

## Exécutée sur tous les pairs avec les mêmes données → même résultat partout.
func _spawn_car(data: Dictionary) -> Node:
	var peer_id: int = data.peer_id
	var info := get_player_info(peer_id)
	var car: SlotCar = CAR_SCENE.instantiate()
	car.name = "Car_%d" % peer_id
	car.configure(peer_id, info, _track, data.lane)
	_cars[peer_id] = car
	car.tree_exiting.connect(func() -> void: _cars.erase(peer_id))
	if multiplayer.is_server():
		(car.get_node(^"StateMachine") as StateMachine).state_changed.connect(
				func(_from: StringName, to: StringName) -> void:
					if to == SlotCar.STATE_OFF:
						_rpc_car_off.rpc(peer_id))
		if info and info.is_bot:
			var brain := SlotBotBrain.new()
			brain.name = "BotBrain"
			brain.setup(car, _track, info.bot_difficulty)
			car.add_child(brain)
	if peer_id == multiplayer.get_unique_id():
		_dashboard.visible = true
	return car


func _set_controls_enabled(enabled: bool) -> void:
	for car: SlotCar in _cars.values():
		car.controls_enabled = enabled


## Vue d'ensemble du circuit, légèrement inclinée.
func _place_camera() -> void:
	var bounds := _track.get_bounds()
	var extent := maxf(bounds.size.x, bounds.size.z * 1.6)
	var height := extent * 0.72
	_camera.position = bounds.get_center() + Vector3(0.0, height, height * 0.5)
	_camera.look_at(bounds.get_center() + Vector3(0.0, 0.0, 1.0))


func _leader() -> int:
	var best_peer := DRAW
	var best_distance := -1.0
	for car: SlotCar in _cars.values():
		if car.distance > best_distance:
			best_distance = car.distance
			best_peer = car.peer_id
	return best_peer


# --- Interface (tous les pairs) ----------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _rpc_car_off(peer_id: int) -> void:
	var info := get_player_info(peer_id)
	_feed_label.text = tr(&"SLOT_CAR_OFF") % (info.display_name if info else "?")
	_crash_sound.pitch_scale = randf_range(0.85, 1.1)
	_crash_sound.play()
	if peer_id == multiplayer.get_unique_id():
		Settings.vibrate(0.8, 0.6, 0.4)


@rpc("authority", "call_local", "reliable")
func _rpc_finished(peer_id: int) -> void:
	var info := get_player_info(peer_id)
	_feed_label.text = tr(&"SLOT_FINISHED") % (info.display_name if info else "?")


func _update_hud() -> void:
	var car: SlotCar = _cars.get(multiplayer.get_unique_id())
	if car == null or not is_instance_valid(car):
		return
	var lap := clampi(floori(car.distance / _track.length) + 1, 1, LAPS)
	if lap != _local_lap:
		if _local_lap > 0:
			_lap_sound.play()
		_local_lap = lap
	_lap_label.text = tr(&"SLOT_LAP") % [lap, LAPS]
	var rank := 1
	for other: SlotCar in _cars.values():
		if other != car and other.distance > car.distance:
			rank += 1
	_rank_label.text = tr(&"SLOT_RANK") % [rank, _cars.size()]
	_speed_bar.value = car.speed / car.max_speed * 100.0
	_slip_bar.value = car.slip * 100.0
	_slip_bar.modulate = Color(1.0, 1.0 - car.slip, 1.0 - car.slip).lerp(Color(1, 0.25, 0.25), car.slip)
	# Moteur et crissement de pneus du joueur local.
	_engine_sound.pitch_scale = 0.6 + car.speed / car.max_speed * 1.1
	_engine_sound.volume_db = -14.0 if car.is_off else -6.0
	var skidding := car.slip > 0.08 and not car.is_off and is_running
	if skidding and not _skid_sound.playing:
		_skid_sound.play()
	elif not skidding and _skid_sound.playing:
		_skid_sound.stop()
	if skidding:
		_skid_sound.volume_db = linear_to_db(clampf(car.slip, 0.2, 1.0))
