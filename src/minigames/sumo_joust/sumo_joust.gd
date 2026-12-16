class_name SumoJoust
extends Minigame
## Mini-jeu « Joute » : poussez les autres cavaliers hors de l'arène.
## Dernier cavalier debout = vainqueur. L'arène rétrécit pour forcer un dénouement.

const RIDER_SCENE: PackedScene = preload("res://src/minigames/sumo_joust/rider/sumo_rider.tscn")
const SPAWN_RADIUS: float = 5.0
## Au-delà, le cavalier le plus proche du centre l'emporte.
const TIME_LIMIT: float = 90.0
## Petit délai avant de déclarer le vainqueur (laisse tomber les derniers cavaliers).
const FINISH_DELAY: float = 0.8
const SPLASH_SCENE: PackedScene = preload("res://src/minigames/sumo_joust/environment/splash.tscn")
## Hauteur de la surface de l'eau (gerbes d'éclaboussures).
const SEA_LEVEL: float = -1.3
## Souffle d'un fantôme (joueur éliminé) : force de la poussée sur les cavaliers touchés.
const GHOST_PUSH: float = 6.0

var _alive: Array[int] = []
var _finishing: bool = false

@onready var _arena: ShrinkingArena = $Arena
@onready var _riders: Node3D = $Riders
@onready var _spawner: MultiplayerSpawner = $RiderSpawner
@onready var _alive_label: Label = %AliveLabel
@onready var _timer_label: Label = %TimerLabel
@onready var _feed_label: Label = %FeedLabel
@onready var _fall_sound: AudioStreamPlayer = $FallSound
@onready var _sea_material: ShaderMaterial = ($Sea as MeshInstance3D).mesh.surface_get_material(0)


func _on_setup() -> void:
	($Scenery as SumoJoustScenery).build()
	_spawner.spawn_function = _spawn_rider
	_feed_label.text = ""
	_update_hud()


func _on_server_spawn() -> void:
	_alive.clear()
	for index in players.size():
		var info := players[index]
		_spawner.spawn({ "peer_id": info.peer_id, "index": index, "count": players.size() })
		_alive.append(info.peer_id)


func _on_begin() -> void:
	_arena.start()
	_set_controls_enabled(true)


func _on_stop() -> void:
	_arena.stop()
	_set_controls_enabled(false)


func _on_server_player_left(peer_id: int) -> void:
	var rider := _riders.get_node_or_null("Rider_%d" % peer_id)
	if rider:
		rider.queue_free()
	_alive.erase(peer_id)
	_server_check_winner()


func _on_server_despawn() -> void:
	for rider in _riders.get_children():
		rider.queue_free()


func _physics_process(delta: float) -> void:
	super(delta)
	# L'écume suit le bord de la banquise qui fond.
	_sea_material.set_shader_parameter(&"iceberg_radius", _arena.radius)
	if not is_running:
		return
	_timer_label.text = str(ceili(maxf(TIME_LIMIT - elapsed, 0.0)))
	if multiplayer.is_server() and elapsed >= TIME_LIMIT:
		server_finish(_closest_to_center())


# --- Apparition --------------------------------------------------------------------------

## Exécutée sur tous les pairs avec les mêmes données → même résultat partout.
func _spawn_rider(data: Dictionary) -> Node:
	var peer_id: int = data.peer_id
	var rider: SumoRider = RIDER_SCENE.instantiate()
	rider.name = "Rider_%d" % peer_id
	rider.configure(peer_id, get_player_info(peer_id))
	var angle := TAU * float(data.index) / float(data.count)
	var spawn_position := Vector3(cos(angle), 0.0, sin(angle)) * SPAWN_RADIUS
	rider.position = spawn_position + Vector3.UP * 0.1
	# Tourné vers le centre de l'arène.
	rider.get_node(^"Visual").rotation.y = atan2(spawn_position.x, spawn_position.z)
	if multiplayer.is_server():
		rider.eliminated.connect(_server_on_rider_eliminated)
		var info := get_player_info(peer_id)
		if info and info.is_bot:
			var brain := SumoBotBrain.new()
			brain.name = "BotBrain"
			brain.setup(rider, self, info.bot_difficulty)
			rider.add_child(brain)
	return rider


func _set_controls_enabled(enabled: bool) -> void:
	for rider: SumoRider in _riders.get_children():
		rider.controls_enabled = enabled


# --- Règles (serveur) --------------------------------------------------------------------

func _server_on_rider_eliminated(peer_id: int) -> void:
	_alive.erase(peer_id)
	var rider := _riders.get_node_or_null("Rider_%d" % peer_id) as Node3D
	var fall_position := Vector2(rider.global_position.x, rider.global_position.z) if rider else Vector2.ZERO
	_rpc_announce_fall.rpc(peer_id, _alive.size(), fall_position)
	server_make_ghost(peer_id, Vector3(fall_position.x, 0.0, fall_position.y))
	_server_check_winner()


func _server_check_winner() -> void:
	if not is_running or _finishing or _alive.size() > 1:
		return
	_finishing = true
	await get_tree().create_timer(FINISH_DELAY).timeout
	_finishing = false
	server_finish(_alive[0] if _alive.size() == 1 else DRAW)


func _closest_to_center() -> int:
	var best_peer := DRAW
	var best_distance := INF
	for peer_id in _alive:
		var rider := _riders.get_node_or_null("Rider_%d" % peer_id) as Node3D
		if rider == null:
			continue
		var distance := Vector2(rider.global_position.x, rider.global_position.z).length()
		if distance < best_distance:
			best_distance = distance
			best_peer = peer_id
	return best_peer


# --- Interface (tous les pairs) ----------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _rpc_announce_fall(peer_id: int, alive_count: int, fall_position: Vector2) -> void:
	var info := get_player_info(peer_id)
	_feed_label.text = tr(&"SUMO_PLAYER_FELL") % (info.display_name if info else "?")
	_fall_sound.play()
	var splash := SPLASH_SCENE.instantiate() as Node3D
	add_child(splash)
	splash.global_position = Vector3(fall_position.x, SEA_LEVEL, fall_position.y)
	_update_hud(alive_count)


func _update_hud(alive_count: int = -1) -> void:
	if alive_count < 0:
		alive_count = players.size()
	_alive_label.text = tr(&"SUMO_ALIVE_COUNT") % alive_count
	_timer_label.text = str(ceili(TIME_LIMIT))


# --- Requêtes utilisées par les IA (serveur) ---------------------------------------------

func get_arena_radius() -> float:
	return _arena.radius


func get_alive_riders() -> Array[SumoRider]:
	var result: Array[SumoRider] = []
	for rider: SumoRider in _riders.get_children():
		if not rider.is_eliminated and not rider.is_queued_for_deletion():
			result.append(rider)
	return result


# --- Fantômes farceurs ---------------------------------------------------------------------

func ghosts_enabled() -> bool:
	return true


func ghost_bounds() -> Rect2:
	var reach := _arena.radius + 1.5
	return Rect2(-reach, -reach, reach * 2.0, reach * 2.0)


func ghost_targets() -> Array[Vector3]:
	var targets: Array[Vector3] = []
	for rider in get_alive_riders():
		targets.append(rider.global_position)
	return targets


## Souffle : les cavaliers sous le fantôme sont repoussés (et sonnés un instant).
func _server_ghost_blast(_ghost_peer_id: int, at: Vector3) -> void:
	for rider in get_alive_riders():
		var flat := Vector2(rider.global_position.x - at.x, rider.global_position.z - at.z)
		if flat.length() <= ghost_blast_radius():
			rider.receive_hit(ghost_push_direction(at, rider.global_position), GHOST_PUSH)
