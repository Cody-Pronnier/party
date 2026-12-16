extends Node
## Autoload « MatchManager » : déroulement d'une partie (suite de mini-jeux).
##
## Le serveur décide de tout et diffuse chaque changement de phase via RPC ;
## tous les pairs exécutent alors la même [StateMachine] :
##
##   Idle ─► Intro ─► Playing ─► RoundResult ─┬─► Intro (manche suivante)
##                                           └─► MatchEnd ─► Idle (retour au salon)
##
## L'interface (scène de jeu, HUD) se contente d'écouter les signaux ci-dessous.

signal match_started
signal match_ended(winner_peer_id: int)
signal match_aborted(reason_key: String)
signal returned_to_lobby
signal match_restarted ## Revanche : nouvelle partie avec les mêmes joueurs, sans repasser par le salon.
signal minigame_announced(definition: MinigameDefinition)
signal countdown_tick(value: int) ## 3, 2, 1 puis 0 (« Partez ! »).
signal minigame_began
signal round_finished(winner_peer_id: int)
signal scores_changed
signal world_registered
signal all_players_loaded ## Serveur uniquement.
signal vote_opened(candidates: Array[MinigameDefinition], duration: float)
signal votes_changed ## [member votes] a changé.
signal vote_closed(winner_index: int, tied: Array) ## [param tied] : propositions ex æquo, départagées au hasard.

const STATE_IDLE: StringName = &"Idle"
const STATE_VOTE: StringName = &"Vote"
const STATE_INTRO: StringName = &"Intro"
const STATE_PLAYING: StringName = &"Playing"
const STATE_ROUND_RESULT: StringName = &"RoundResult"
const STATE_MATCH_END: StringName = &"MatchEnd"

const MINIGAME_NODE_NAME: StringName = &"Minigame"
## Durée de l'écran de fin (podium) avant le retour automatique au salon.
const MATCH_END_DURATION: float = 30.0

@export var catalog: MinigameCatalog

var in_match: bool = false
var round_number: int = 0
var wins_to_win: int = GameConfig.DEFAULT_WIN_TARGET
var scores: Dictionary[int, int] = {}
var current_definition: MinigameDefinition
var current_minigame: Minigame
## Résultat de chaque manche jouée : { "winner": peer_id, "minigame": id } (pour les distinctions).
var round_history: Array[Dictionary] = []
## Conteneur 3D fourni par la scène de jeu ([method register_world]).
var world: Node3D

var _rng := RandomNumberGenerator.new()
## (Serveur) Mini-jeu imposé à chaque manche (mode test / choix de l'hôte). Vide = tirage aléatoire.
var forced_minigame_id: StringName = &""
## Vote du prochain mini-jeu entre plusieurs propositions (sinon tirage au sort direct).
## Réglé par l'hôte dans le salon ; ignoré si un mini-jeu est imposé.
var vote_enabled: bool = true
## Propositions du vote en cours (identifiants) et voix : peer_id -> index de la proposition.
var vote_candidates: Array[StringName] = []
var votes: Dictionary[int, int] = {}
## Fin du vote en cours (Time.get_ticks_msec local), pour le compte à rebours affiché.
var vote_deadline_msec: int = 0
var _last_minigame_id: StringName = &""
var _awaiting_load: Dictionary[int, bool] = {}

@onready var state_machine: StateMachine = $StateMachine


func _ready() -> void:
	Network.player_left.connect(_on_player_left)
	Network.session_ended.connect(func(_reason: String) -> void: _reset_local())
	Network.session_failed.connect(func(_reason: String) -> void: _reset_local())


# --- Scène de jeu ------------------------------------------------------------------------

func register_world(node: Node3D) -> void:
	world = node
	world_registered.emit()


func unregister_world(node: Node3D) -> void:
	if world == node:
		world = null


## Instancie le mini-jeu dans le monde (attend que la scène de jeu soit prête).
func load_minigame(definition: MinigameDefinition) -> Minigame:
	unload_minigame()
	if world == null:
		await world_registered
	var scene: PackedScene = load(definition.scene_path)
	var minigame: Minigame = scene.instantiate()
	minigame.name = MINIGAME_NODE_NAME
	world.add_child(minigame)
	minigame.setup(definition, Network.get_players_sorted())
	current_minigame = minigame
	return minigame


func unload_minigame() -> void:
	if is_instance_valid(current_minigame):
		current_minigame.get_parent().remove_child(current_minigame)
		current_minigame.queue_free()
	current_minigame = null


func get_sorted_scores() -> Array[PlayerInfo]:
	var list := Network.get_players_sorted()
	list.sort_custom(func(a: PlayerInfo, b: PlayerInfo) -> bool:
		return scores.get(a.peer_id, 0) > scores.get(b.peer_id, 0))
	return list


# --- API serveur -------------------------------------------------------------------------

func can_start_match() -> bool:
	if not Network.is_host() or in_match:
		return false
	if Network.players.size() < GameConfig.MIN_PLAYERS:
		return false
	return Network.players.values().all(func(p: PlayerInfo) -> bool: return p.is_ready)


func server_start_match() -> void:
	if not can_start_match():
		return
	Network.accepting_players = false
	catalog.reset_bag()
	_rng.randomize()
	_last_minigame_id = &""
	var initial_scores := {}
	for peer_id in Network.players:
		initial_scores[peer_id] = 0
	_rpc_start_match.rpc(Network.lobby_config.wins_to_win, initial_scores)
	server_next_round()


func server_next_round() -> void:
	if forced_minigame_id == &"" and vote_enabled:
		var candidates := catalog.pick_candidates(GameConfig.VOTE_CHOICES, Network.players.size(), _rng, _last_minigame_id)
		if candidates.size() > 1:
			var ids: Array[StringName] = []
			for definition in candidates:
				ids.append(definition.id)
			server_change_state(STATE_VOTE, { "candidates": ids })
			return
	var definition := catalog.get_definition(forced_minigame_id) if forced_minigame_id != &"" \
			else catalog.pick_next(Network.players.size(), _rng, _last_minigame_id)
	if definition == null:
		_rpc_abort_match.rpc("ERR_NO_MINIGAME")
		return
	server_start_minigame(definition.id)


## (Serveur) Lance l'introduction du mini-jeu choisi (tirage ou vote).
func server_start_minigame(id: StringName) -> void:
	_last_minigame_id = id
	server_change_state(STATE_INTRO, { "minigame_id": id })


## (Serveur) Tirage aléatoire partagé (départage des votes).
func server_random_index(count: int) -> int:
	return _rng.randi_range(0, count - 1)


# --- Vote ---------------------------------------------------------------------------------

## Vote du joueur local pour la proposition [param index] (on peut changer d'avis).
func cast_vote(index: int) -> void:
	if multiplayer.is_server():
		server_register_vote(Network.SERVER_ID, index)
	else:
		_rpc_cast_vote.rpc_id(Network.SERVER_ID, index)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_cast_vote(index: int) -> void:
	server_register_vote(multiplayer.get_remote_sender_id(), index)


func server_register_vote(peer_id: int, index: int) -> void:
	if not multiplayer.is_server() or state_machine.current_state_name != STATE_VOTE:
		return
	if not Network.players.has(peer_id) or index < 0 or index >= vote_candidates.size():
		return
	var new_votes: Dictionary = votes.duplicate()
	new_votes[peer_id] = index
	_rpc_set_votes.rpc(new_votes)


@rpc("authority", "call_local", "reliable")
func _rpc_set_votes(data: Dictionary) -> void:
	votes.clear()
	for peer_id in data:
		votes[int(peer_id)] = int(data[peer_id])
	votes_changed.emit()


@rpc("authority", "call_local", "reliable")
func _rpc_vote_result(winner_index: int, tied: Array) -> void:
	vote_closed.emit(winner_index, tied)


func server_change_state(state: StringName, data: Dictionary = {}) -> void:
	if multiplayer.is_server():
		_rpc_change_state.rpc(state, data)


## (Serveur) Revanche depuis l'écran de fin : mêmes joueurs, scores remis à zéro.
func server_rematch() -> void:
	if not multiplayer.is_server() or not in_match or state_machine.current_state_name != STATE_MATCH_END:
		return
	catalog.reset_bag()
	_rng.randomize()
	_last_minigame_id = &""
	var initial_scores := {}
	for peer_id in Network.players:
		initial_scores[peer_id] = 0
	_rpc_rematch.rpc(initial_scores)
	server_next_round()


func server_return_to_lobby() -> void:
	if multiplayer.is_server() and in_match:
		_rpc_return_to_lobby.rpc()


# --- Barrière de chargement --------------------------------------------------------------

func server_begin_load_barrier() -> void:
	_awaiting_load.clear()
	for peer_id in Network.players:
		# Les bots sont simulés par le serveur : rien à charger de leur côté.
		if not Network.players[peer_id].is_bot:
			_awaiting_load[peer_id] = true


func report_minigame_loaded() -> void:
	if multiplayer.is_server():
		_server_on_peer_loaded(Network.SERVER_ID)
	else:
		_rpc_minigame_loaded.rpc_id(Network.SERVER_ID)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_minigame_loaded() -> void:
	_server_on_peer_loaded(multiplayer.get_remote_sender_id())


func _server_on_peer_loaded(peer_id: int) -> void:
	if not multiplayer.is_server() or not _awaiting_load.has(peer_id):
		return
	_awaiting_load.erase(peer_id)
	if _awaiting_load.is_empty():
		all_players_loaded.emit()


func is_everyone_loaded() -> bool:
	return _awaiting_load.is_empty()


# --- RPC diffusés à tous -----------------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _rpc_start_match(target_wins: int, initial_scores: Dictionary) -> void:
	in_match = true
	round_history.clear()
	round_number = 0
	wins_to_win = target_wins
	scores.clear()
	for peer_id in initial_scores:
		scores[int(peer_id)] = int(initial_scores[peer_id])
	match_started.emit()
	scores_changed.emit()


@rpc("authority", "call_local", "reliable")
func _rpc_rematch(initial_scores: Dictionary) -> void:
	round_number = 0
	round_history.clear()
	set_scores_from(initial_scores)
	match_restarted.emit()


@rpc("authority", "call_local", "reliable")
func _rpc_change_state(state: StringName, data: Dictionary) -> void:
	state_machine.transition_to(state, data)


@rpc("authority", "call_local", "reliable")
func _rpc_return_to_lobby() -> void:
	_end_match_locally()
	returned_to_lobby.emit()


@rpc("authority", "call_local", "reliable")
func _rpc_abort_match(reason_key: String) -> void:
	_end_match_locally()
	match_aborted.emit(reason_key)


func _end_match_locally() -> void:
	in_match = false
	state_machine.transition_to(STATE_IDLE)
	if multiplayer.is_server():
		Network.accepting_players = true
		Network.server_reset_ready()


func _reset_local() -> void:
	round_history.clear()
	forced_minigame_id = &""
	in_match = false
	scores.clear()
	_awaiting_load.clear()
	if state_machine.current_state_name != STATE_IDLE:
		state_machine.transition_to(STATE_IDLE)


func set_scores_from(data: Dictionary) -> void:
	scores.clear()
	for peer_id in data:
		scores[int(peer_id)] = int(data[peer_id])
	scores_changed.emit()


# --- Déconnexions ------------------------------------------------------------------------

func _on_player_left(info: PlayerInfo) -> void:
	scores.erase(info.peer_id)
	scores_changed.emit()
	if not multiplayer.is_server() or not in_match:
		return
	if Network.players.size() < GameConfig.MIN_PLAYERS:
		_rpc_abort_match.rpc("ERR_NOT_ENOUGH_PLAYERS")
		return
	if is_instance_valid(current_minigame):
		current_minigame.server_player_left(info.peer_id)
	_server_on_peer_loaded(info.peer_id)
