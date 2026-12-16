class_name Minigame
extends Node3D
## Classe de base de tous les mini-jeux.
##
## Cycle de vie (piloté par MatchManager, identique sur tous les pairs) :
##   1. [method setup]        : la scène vient d'être chargée.
##   2. [method server_spawn] : (serveur) apparition des joueurs, une fois que tous ont chargé.
##   3. [method begin]        : fin du compte à rebours, la manche commence.
##   4. [method server_finish] : (serveur) le mini-jeu désigne le vainqueur → [signal finished].
##   5. [method stop]         : la manche est terminée, les joueurs sont figés.
##
## Le serveur fait autorité : seule son instance décide du vainqueur.

## Émis uniquement sur le serveur. [param winner_peer_id] = [constant DRAW] en cas d'égalité.
signal finished(winner_peer_id: int)

## Aucun pair n'a l'identifiant 0 (hôte = 1, clients > 1, bots < 0).
const DRAW: int = 0
const GHOST_SCENE_PATH: String = "res://src/minigames/common/ghost/party_ghost.tscn"

var definition: MinigameDefinition
var players: Array[PlayerInfo] = []
var is_running: bool = false
var elapsed: float = 0.0

var _ghost_layer: Node3D
var _ghost_spawner: MultiplayerSpawner


func setup(minigame_definition: MinigameDefinition, participants: Array[PlayerInfo]) -> void:
	definition = minigame_definition
	players = participants
	_build_ghost_layer()
	_on_setup()


func server_spawn() -> void:
	_on_server_spawn()


func begin() -> void:
	is_running = true
	elapsed = 0.0
	_on_begin()


func stop() -> void:
	is_running = false
	_on_stop()


func server_finish(winner_peer_id: int) -> void:
	if not multiplayer.is_server() or not is_running:
		return
	stop()
	finished.emit(winner_peer_id)


func server_player_left(peer_id: int) -> void:
	players = players.filter(func(p: PlayerInfo) -> bool: return p.peer_id != peer_id)
	if _ghost_layer and _ghost_layer.has_node("Ghost_%d" % peer_id):
		_ghost_layer.get_node("Ghost_%d" % peer_id).queue_free()
	_on_server_player_left(peer_id)


func _physics_process(delta: float) -> void:
	if is_running:
		elapsed += delta


func get_player_info(peer_id: int) -> PlayerInfo:
	for info in players:
		if info.peer_id == peer_id:
			return info
	return null


# --- Méthodes virtuelles -----------------------------------------------------------------

func _on_setup() -> void:
	pass


func _on_server_spawn() -> void:
	pass


func _on_begin() -> void:
	pass


func _on_stop() -> void:
	pass


func _on_server_player_left(_peer_id: int) -> void:
	pass


## (Serveur) Fait disparaître les entités répliquées avant le déchargement de la scène.
func server_despawn() -> void:
	if _ghost_layer:
		for ghost in _ghost_layer.get_children():
			ghost.queue_free()
	_on_server_despawn()


func _on_server_despawn() -> void:
	pass


# --- Fantômes farceurs (joueurs éliminés) ------------------------------------------------
# Un mini-jeu qui les accepte renvoie true dans [method ghosts_enabled], appelle
# [method server_make_ghost] quand un joueur est éliminé, et définit l'effet du souffle
# dans [method _server_ghost_blast] (plus, au besoin, la zone et les cibles des IA).

## Les joueurs éliminés deviennent-ils des fantômes dans ce mini-jeu ?
func ghosts_enabled() -> bool:
	return false


## Zone (x, z) où les fantômes peuvent se déplacer.
func ghost_bounds() -> Rect2:
	return Rect2(-8.0, -8.0, 16.0, 16.0)


## Vue de côté : les fantômes se déplacent dans le plan (x, y) face à la caméra, et
## [method ghost_bounds] décrit alors une zone (x, y). Le souffle part du fantôme lui-même.
func ghost_side_view() -> bool:
	return false


## Clé de traduction du texte d'aide affiché au joueur devenu fantôme.
func ghost_hint_key() -> StringName:
	return &"GHOST_HINT_SIDE" if ghost_side_view() else &"GHOST_HINT"


## Hauteur de vol des fantômes, et hauteur du sol (pour l'onde du souffle).
func ghost_height() -> float:
	return 3.2


func ghost_ground_y() -> float:
	return 0.0


## Rayon d'action du souffle.
func ghost_blast_radius() -> float:
	return 2.4


## Positions des joueurs encore en jeu (cibles des fantômes des bots).
func ghost_targets() -> Array[Vector3]:
	return []


## (Serveur) Effet du souffle d'un fantôme en [param at] (au sol). À redéfinir.
func _server_ghost_blast(_ghost_peer_id: int, _at: Vector3) -> void:
	pass


## (Serveur) Le joueur [param peer_id], éliminé en [param at], devient un fantôme.
func server_make_ghost(peer_id: int, at: Vector3) -> void:
	if not multiplayer.is_server() or not ghosts_enabled() or not is_running or _ghost_layer == null:
		return
	if _ghost_layer.has_node("Ghost_%d" % peer_id) or get_player_info(peer_id) == null:
		return
	_ghost_spawner.spawn({ "peer_id": peer_id, "at": at })


## Direction horizontale (normalisée) du centre du souffle vers [param point].
func ghost_push_direction(center: Vector3, point: Vector3) -> Vector3:
	var offset := Vector3(point.x - center.x, 0.0, point.z - center.z)
	if offset.length_squared() < 0.0001:
		return Vector3.RIGHT.rotated(Vector3.UP, randf() * TAU)
	return offset.normalized()


func _build_ghost_layer() -> void:
	if not ghosts_enabled():
		return
	_ghost_layer = Node3D.new()
	_ghost_layer.name = "Ghosts"
	add_child(_ghost_layer)
	_ghost_spawner = MultiplayerSpawner.new()
	_ghost_spawner.name = "GhostSpawner"
	add_child(_ghost_spawner)
	_ghost_spawner.spawn_path = _ghost_spawner.get_path_to(_ghost_layer)
	_ghost_spawner.spawn_function = _spawn_ghost


func _spawn_ghost(data: Dictionary) -> Node:
	var peer_id: int = data.peer_id
	var ghost: PartyGhost = (load(GHOST_SCENE_PATH) as PackedScene).instantiate()
	ghost.name = "Ghost_%d" % peer_id
	ghost.configure(peer_id, get_player_info(peer_id), self, data.at)
	return ghost
