extends Node
## Autoload « Network » : session multijoueur haut niveau (serveur = hôte, peer id 1).
##
## Responsabilités :
##  - créer le [MultiplayerPeer] (Steam P2P, ou ENet pour les tests en local) ;
##  - « handshake » : un client connecté n'est accepté qu'après vérification de la version,
##    du mot de passe et de la place disponible ;
##  - tenir la liste des joueurs ([member players]), dont le serveur est l'unique autorité.
##
## Les clés de traduction passées dans les signaux d'erreur (ERR_*) sont affichables via tr().

signal session_started ## Hôte prêt, ou client accepté par l'hôte.
signal session_failed(reason_key: String) ## Échec de connexion ou refus de l'hôte.
signal session_ended(reason_key: String) ## Fin de session (volontaire ou non). "" = départ volontaire.
signal roster_changed
signal player_joined(info: PlayerInfo)
signal player_left(info: PlayerInfo)

enum Transport { NONE, STEAM, ENET, SOLO }

const CONNECT_TIMEOUT: float = 15.0
const SERVER_ID: int = 1

var transport: Transport = Transport.NONE
var players: Dictionary[int, PlayerInfo] = {}
## Côté serveur : configuration complète. Côté client : version publique (sans mot de passe).
var lobby_config: LobbyConfig
## Le serveur refuse les nouveaux joueurs pendant une partie.
var accepting_players: bool = true

var _is_accepted: bool = false
var _pending_password: String = ""
var _connect_timer: SceneTreeTimer


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


# --- API publique ------------------------------------------------------------------------

func is_in_session() -> bool:
	return transport != Transport.NONE and _is_accepted


func is_host() -> bool:
	return transport != Transport.NONE and multiplayer.is_server()


func local_peer_id() -> int:
	return multiplayer.get_unique_id()


func local_player() -> PlayerInfo:
	return players.get(local_peer_id())


func get_player(peer_id: int) -> PlayerInfo:
	return players.get(peer_id)


## Joueurs triés par ordre d'arrivée (couleur), pour un affichage stable.
func get_players_sorted() -> Array[PlayerInfo]:
	var list: Array[PlayerInfo] = []
	list.assign(players.values())
	list.sort_custom(func(a: PlayerInfo, b: PlayerInfo) -> bool: return a.color_index < b.color_index)
	return list


func host_steam(config: LobbyConfig) -> Error:
	var peer := SteamMultiplayerPeer.new()
	var error := peer.create_host(0)
	if error != OK:
		return error
	_start_host(peer, config, Transport.STEAM)
	return OK


func join_steam(host_steam_id: int, password: String) -> Error:
	var peer := SteamMultiplayerPeer.new()
	var error := peer.create_client(host_steam_id, 0)
	if error != OK:
		return error
	_start_client(peer, password, Transport.STEAM)
	return OK


func host_enet(config: LobbyConfig, port: int = GameConfig.ENET_DEFAULT_PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_server(port, config.max_players)
	if error != OK:
		return error
	_start_host(peer, config, Transport.ENET)
	return OK


func join_enet(address: String, password: String, port: int = GameConfig.ENET_DEFAULT_PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(address, port)
	if error != OK:
		return error
	_start_client(peer, password, Transport.ENET)
	return OK


## Quitte la session. [param reason_key] est transmise via [signal session_ended].
func leave(reason_key: String = "") -> void:
	if transport == Transport.NONE:
		return
	_teardown()
	session_ended.emit(reason_key)


func _teardown() -> void:
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	transport = Transport.NONE
	_is_accepted = false
	_pending_password = ""
	_connect_timer = null
	accepting_players = true
	lobby_config = null
	players.clear()
	roster_changed.emit()


func set_local_ready(is_ready: bool) -> void:
	if multiplayer.is_server():
		_server_set_ready(SERVER_ID, is_ready)
	else:
		_rpc_request_ready.rpc_id(SERVER_ID, is_ready)


## Nom du joueur local : pseudo Steam si possible, sinon celui des paramètres.
func local_display_name() -> String:
	if transport == Transport.STEAM and SteamService.is_available:
		return SteamService.persona_name
	var custom_name: String = Settings.get_value(&"general", &"player_name")
	if not custom_name.strip_edges().is_empty():
		return custom_name.strip_edges().left(24)
	if SteamService.is_available:
		return SteamService.persona_name
	return "Player %d" % (randi() % 1000)


# --- Démarrage ---------------------------------------------------------------------------

func _start_host(peer: MultiplayerPeer, config: LobbyConfig, new_transport: Transport) -> void:
	multiplayer.multiplayer_peer = peer
	transport = new_transport
	lobby_config = config
	_is_accepted = true
	accepting_players = true
	var host := PlayerInfo.new()
	host.peer_id = SERVER_ID
	host.steam_id = SteamService.steam_id if new_transport == Transport.STEAM else 0
	host.display_name = local_display_name()
	host.color_index = 0
	host.character = _pick_character(Settings.get_value(&"general", &"character"), [])
	_apply_cosmetics(host, local_cosmetics())
	host.is_ready = true # L'hôte lance la partie : il est prêt par définition.
	_server_broadcast_roster([host.to_dict()])
	session_started.emit()


func _start_client(peer: MultiplayerPeer, password: String, new_transport: Transport) -> void:
	multiplayer.multiplayer_peer = peer
	transport = new_transport
	_is_accepted = false
	_pending_password = password
	_connect_timer = get_tree().create_timer(CONNECT_TIMEOUT)
	var timer := _connect_timer
	timer.timeout.connect(func() -> void:
		if _connect_timer == timer and not _is_accepted:
			_fail("ERR_CONNECTION_TIMEOUT"))


func _fail(reason_key: String) -> void:
	if transport == Transport.NONE:
		return
	_teardown()
	session_failed.emit(reason_key)


# --- Évènements bas niveau ---------------------------------------------------------------

func _on_peer_connected(_peer_id: int) -> void:
	# Rien à faire : le serveur attend le handshake du client.
	pass


func _on_peer_disconnected(peer_id: int) -> void:
	if not multiplayer.is_server() or not players.has(peer_id):
		return
	var roster := _roster_as_dicts().filter(func(d: Dictionary) -> bool: return d.peer_id != peer_id)
	_server_broadcast_roster(roster)


func _on_connected_to_server() -> void:
	var handshake := {
		"version": GameConfig.PROTOCOL_VERSION,
		"password": _pending_password,
		"display_name": local_display_name(),
		"steam_id": SteamService.steam_id if transport == Transport.STEAM else 0,
		"character": Settings.get_value(&"general", &"character"),
		"cosmetics": local_cosmetics(),
	}
	_pending_password = ""
	_rpc_handshake.rpc_id(SERVER_ID, handshake)


func _on_connection_failed() -> void:
	_fail("ERR_CONNECTION_FAILED")


func _on_server_disconnected() -> void:
	if _is_accepted:
		leave("ERR_HOST_LEFT")
	else:
		_fail("ERR_CONNECTION_FAILED")


# --- Handshake ---------------------------------------------------------------------------

@rpc("any_peer", "call_remote", "reliable")
func _rpc_handshake(data: Dictionary) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	var rejection := _validate_handshake(data)
	if not rejection.is_empty():
		_rpc_rejected.rpc_id(sender, rejection)
		# Laisse le temps au message de refus d'arriver avant de couper.
		get_tree().create_timer(1.0).timeout.connect(func() -> void:
			# Le client a pu se déconnecter de lui-même entre-temps.
			if is_host() and sender in multiplayer.get_peers():
				multiplayer.multiplayer_peer.disconnect_peer(sender))
		return
	var roster := _roster_as_dicts()
	# Salon plein à cause des bots : un bot cède sa place au joueur humain.
	if roster.size() >= lobby_config.max_players:
		var bot_index := roster.rfind_custom(func(d: Dictionary) -> bool: return d.is_bot)
		if bot_index != -1:
			roster.remove_at(bot_index)
	var info := PlayerInfo.new()
	info.peer_id = sender
	info.steam_id = int(data.get("steam_id", 0))
	info.display_name = String(data.get("display_name", "?")).strip_edges().left(24)
	info.color_index = _first_free_color(roster)
	info.character = _pick_character(int(data.get("character", -1)), roster)
	var cosmetics: Variant = data.get("cosmetics", {})
	if cosmetics is Dictionary:
		_apply_cosmetics(info, cosmetics)
	_rpc_accepted.rpc_id(sender, lobby_config.to_public_dict())
	roster.append(info.to_dict())
	_server_broadcast_roster(roster)


func _validate_handshake(data: Dictionary) -> String:
	if data.get("version", "") != GameConfig.PROTOCOL_VERSION:
		return "ERR_VERSION_MISMATCH"
	if not accepting_players:
		return "ERR_GAME_IN_PROGRESS"
	if human_count() >= lobby_config.max_players:
		return "ERR_LOBBY_FULL"
	if lobby_config.has_password and data.get("password", "") != lobby_config.password:
		return "ERR_WRONG_PASSWORD"
	return ""


@rpc("authority", "call_remote", "reliable")
func _rpc_rejected(reason_key: String) -> void:
	_fail(reason_key)


@rpc("authority", "call_remote", "reliable")
func _rpc_accepted(public_config: Dictionary) -> void:
	lobby_config = LobbyConfig.from_public_dict(public_config)
	_is_accepted = true
	_connect_timer = null
	session_started.emit()


# --- Liste des joueurs -------------------------------------------------------------------

func _roster_as_dicts() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for info in players.values():
		list.append(info.to_dict())
	return list


func _first_free_color(roster: Array) -> int:
	var used := roster.map(func(d: Dictionary) -> int: return d.color_index)
	for i in GameConfig.PLAYER_COLORS.size():
		if i not in used:
			return i
	return roster.size()


func _server_broadcast_roster(roster: Array) -> void:
	_rpc_sync_roster.rpc(roster)


## Seul point de modification de [member players], exécuté sur tous les pairs (serveur compris).
@rpc("authority", "call_local", "reliable")
func _rpc_sync_roster(roster: Array) -> void:
	var previous := players.duplicate()
	players.clear()
	for data: Dictionary in roster:
		var info := PlayerInfo.from_dict(data)
		players[info.peer_id] = info
	for peer_id in players:
		if not previous.has(peer_id):
			player_joined.emit(players[peer_id])
	for peer_id in previous:
		if not players.has(peer_id):
			player_left.emit(previous[peer_id])
	roster_changed.emit()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_ready(is_ready: bool) -> void:
	if multiplayer.is_server():
		_server_set_ready(multiplayer.get_remote_sender_id(), is_ready)


func _server_set_ready(peer_id: int, is_ready: bool) -> void:
	if not players.has(peer_id):
		return
	var roster := _roster_as_dicts()
	for data in roster:
		if data.peer_id == peer_id:
			data.is_ready = is_ready
	_server_broadcast_roster(roster)


## Change le héros du joueur local (retenu dans les paramètres pour les prochaines parties).
func set_local_character(character: int) -> void:
	character = posmod(character, GameConfig.CHARACTER_COUNT)
	Settings.set_value(&"general", &"character", character)
	Settings.save()
	if multiplayer.is_server():
		server_set_character(SERVER_ID, character)
	else:
		_rpc_request_character.rpc_id(SERVER_ID, character)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_character(character: int) -> void:
	if multiplayer.is_server():
		server_set_character(multiplayer.get_remote_sender_id(), character)


## (Serveur) Change le héros d'un joueur (ou d'un bot) ; seulement dans le salon.
func server_set_character(peer_id: int, character: int) -> void:
	if not multiplayer.is_server() or not accepting_players or not players.has(peer_id):
		return
	var roster := _roster_as_dicts()
	for data in roster:
		if data.peer_id == peer_id:
			data.character = posmod(character, GameConfig.CHARACTER_COUNT)
	_server_broadcast_roster(roster)


## Cosmétiques choisis (paramètres), ramenés à ce que le joueur local possède vraiment.
func local_cosmetics() -> Dictionary:
	return {
		"hat": Achievements.owned_or_default(Cosmetics.Kind.HAT, Settings.get_value(&"general", &"hat")),
		"trail": Achievements.owned_or_default(Cosmetics.Kind.TRAIL, Settings.get_value(&"general", &"trail")),
		"mount": Achievements.owned_or_default(Cosmetics.Kind.MOUNT, Settings.get_value(&"general", &"mount")),
	}


## Change un cosmétique du joueur local (retenu dans les paramètres). En salon, il est
## aussitôt envoyé à l'hôte ; ailleurs (menu principal), il servira à la prochaine session.
func set_local_cosmetic(kind: Cosmetics.Kind, index: int) -> void:
	var key: StringName = [&"hat", &"trail", &"mount"][kind]
	Settings.set_value(&"general", key, Cosmetics.clamp_index(kind, index))
	Settings.save()
	if not is_in_session():
		return
	if multiplayer.is_server():
		server_set_cosmetics(SERVER_ID, local_cosmetics())
	else:
		_rpc_request_cosmetics.rpc_id(SERVER_ID, local_cosmetics())


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_cosmetics(cosmetics: Dictionary) -> void:
	if multiplayer.is_server():
		server_set_cosmetics(multiplayer.get_remote_sender_id(), cosmetics)


## (Serveur) Change les cosmétiques d'un joueur ; seulement dans le salon.
func server_set_cosmetics(peer_id: int, cosmetics: Dictionary) -> void:
	if not multiplayer.is_server() or not accepting_players or not players.has(peer_id):
		return
	var roster := _roster_as_dicts()
	for data in roster:
		if data.peer_id == peer_id:
			for key: String in ["hat", "trail", "mount"]:
				data[key] = int(cosmetics.get(key, 0))
	_server_broadcast_roster(roster)


func _apply_cosmetics(info: PlayerInfo, cosmetics: Dictionary) -> void:
	info.hat = Cosmetics.clamp_index(Cosmetics.Kind.HAT, int(cosmetics.get("hat", 0)))
	info.trail = Cosmetics.clamp_index(Cosmetics.Kind.TRAIL, int(cosmetics.get("trail", 0)))
	info.mount = Cosmetics.clamp_index(Cosmetics.Kind.MOUNT, int(cosmetics.get("mount", 0)))


## Héros préféré s'il est valide, sinon le premier qu'aucun joueur n'a encore.
func _pick_character(preferred: int, roster: Array) -> int:
	if preferred >= 0 and preferred < GameConfig.CHARACTER_COUNT:
		return preferred
	var used := roster.map(func(d: Dictionary) -> int: return d.get("character", 0))
	for i in GameConfig.CHARACTER_COUNT:
		if i not in used:
			return i
	return roster.size() % GameConfig.CHARACTER_COUNT


## (Serveur) Après une partie, chaque client doit à nouveau se déclarer prêt.
func server_reset_ready() -> void:
	if not multiplayer.is_server():
		return
	var roster := _roster_as_dicts()
	for data in roster:
		data.is_ready = data.peer_id == SERVER_ID or data.is_bot
	_server_broadcast_roster(roster)


# --- Bots --------------------------------------------------------------------------------

const BOT_NAMES: PackedStringArray = ["Bip", "Boop", "Robo", "Zorg", "Pixel", "Gizmo", "Turbo", "Nova"]


func human_count() -> int:
	return players.values().filter(func(p: PlayerInfo) -> bool: return not p.is_bot).size()


func can_add_bot() -> bool:
	return is_host() and accepting_players and players.size() < lobby_config.max_players


## (Serveur) Ajoute un bot, simulé par l'hôte. Les bots ont un peer_id négatif.
func server_add_bot(difficulty: PlayerInfo.BotDifficulty = PlayerInfo.BotDifficulty.NORMAL) -> void:
	if not can_add_bot():
		return
	var roster := _roster_as_dicts()
	var bot := PlayerInfo.new()
	bot.peer_id = -1
	while players.has(bot.peer_id):
		bot.peer_id -= 1
	bot.is_bot = true
	bot.bot_difficulty = difficulty
	bot.is_ready = true
	bot.color_index = _first_free_color(roster)
	bot.character = _pick_character(-1, roster)
	# Les bots s'habillent au hasard (et montrent ainsi ce qui reste à débloquer).
	bot.hat = randi_range(1, Cosmetics.count(Cosmetics.Kind.HAT) - 1) if randf() < 0.7 else 0
	bot.trail = randi_range(1, Cosmetics.count(Cosmetics.Kind.TRAIL) - 1) if randf() < 0.4 else 0
	bot.mount = randi_range(0, Cosmetics.count(Cosmetics.Kind.MOUNT) - 1)
	var used_names := players.values().map(func(p: PlayerInfo) -> String: return p.display_name)
	var free_names := Array(BOT_NAMES).filter(func(n: String) -> bool: return n not in used_names)
	bot.display_name = free_names.pick_random() if not free_names.is_empty() else "Bot %d" % -bot.peer_id
	roster.append(bot.to_dict())
	_server_broadcast_roster(roster)


func server_remove_bot(peer_id: int) -> void:
	var info := get_player(peer_id)
	if not is_host() or not accepting_players or info == null or not info.is_bot:
		return
	_server_broadcast_roster(_roster_as_dicts().filter(func(d: Dictionary) -> bool: return d.peer_id != peer_id))


## Session « solo » : aucun réseau, l'hôte joue seul contre des bots.
func host_solo(config: LobbyConfig) -> Error:
	_start_host(OfflineMultiplayerPeer.new(), config, Transport.SOLO)
	return OK
