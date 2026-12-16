extends Node
## Réactions (émotes) envoyées pendant une partie : rire, colère, larmes, « GG ».
##
## Le joueur appuie sur une touche (1 à 4, ou la croix directionnelle) → demande au serveur, qui
## limite la cadence puis diffuse à tout le monde. Les bots réagissent aussi aux fins de manche.
## L'affichage est fait par l'interface de jeu (signal [signal reaction_shown]).

signal reaction_shown(peer_id: int, reaction: int)

enum Reaction { LAUGH, ANGRY, CRY, GG }

const COUNT: int = 4
const ACTIONS: Array[StringName] = [&"emote_1", &"emote_2", &"emote_3", &"emote_4"]
const COOLDOWN_MS: int = 700

var _last_sent: Dictionary[int, int] = {} ## peer_id → Time.get_ticks_msec() (côté serveur).
var _local_last: int = -100000
## Réactions envoyées par chaque joueur depuis le début de la partie (distinction « bavard »).
var counts: Dictionary[int, int] = {}


func _ready() -> void:
	MatchManager.round_finished.connect(_on_round_finished)
	MatchManager.match_ended.connect(_on_round_finished)
	MatchManager.match_started.connect(func() -> void: counts.clear())
	MatchManager.match_restarted.connect(func() -> void: counts.clear())


## Envoie une réaction du joueur local.
func send(reaction: int) -> void:
	if Network.transport == Network.Transport.NONE or reaction < 0 or reaction >= COUNT:
		return
	var now := Time.get_ticks_msec()
	if now - _local_last < COOLDOWN_MS:
		return
	_local_last = now
	if multiplayer.is_server():
		_server_broadcast(Network.local_peer_id(), reaction)
	else:
		_rpc_request.rpc_id(1, reaction)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request(reaction: int) -> void:
	if multiplayer.is_server():
		_server_broadcast(multiplayer.get_remote_sender_id(), reaction)


func _server_broadcast(peer_id: int, reaction: int) -> void:
	if not Network.players.has(peer_id) or reaction < 0 or reaction >= COUNT:
		return
	var now := Time.get_ticks_msec()
	if now - _last_sent.get(peer_id, -100000) < COOLDOWN_MS - 100:
		return
	_last_sent[peer_id] = now
	_rpc_show.rpc(peer_id, reaction)


@rpc("authority", "call_local", "reliable")
func _rpc_show(peer_id: int, reaction: int) -> void:
	counts[peer_id] = counts.get(peer_id, 0) + 1
	reaction_shown.emit(peer_id, reaction)


# --- Bots ----------------------------------------------------------------------------------

## (Serveur) Les bots réagissent parfois au résultat : le gagnant se moque ou dit « GG »,
## les autres râlent, pleurent ou félicitent.
func _on_round_finished(winner_peer_id: int) -> void:
	if not Network.is_host():
		return
	for info: PlayerInfo in Network.players.values():
		if not info.is_bot or randf() > 0.55:
			continue
		var reaction: int
		if info.peer_id == winner_peer_id:
			reaction = [Reaction.LAUGH, Reaction.GG].pick_random()
		else:
			reaction = [Reaction.ANGRY, Reaction.CRY, Reaction.GG, Reaction.LAUGH].pick_random()
		_bot_react_later(info.peer_id, reaction, randf_range(0.3, 1.8))


func _bot_react_later(peer_id: int, reaction: int, delay: float) -> void:
	await get_tree().create_timer(delay).timeout
	if Network.is_host():
		_server_broadcast(peer_id, reaction)
