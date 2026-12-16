extends Node
## Autoload « LobbyService » : lobbies Steam (création, recherche, invitations).
##
## Le lobby Steam sert à la découverte et aux invitations. Le jeu lui-même passe par la
## session P2P de [code]Network[/code] : une fois le lobby rejoint, on se connecte à son
## propriétaire (l'hôte) et c'est lui qui valide le mot de passe.

signal lobby_list_received(lobbies: Array[LobbyListing])
signal password_required(lobby_id: int)
signal join_failed(reason_key: String)

const KEY_GAME := "game"
const KEY_VERSION := "version"
const KEY_NAME := "name"
const KEY_HOST_NAME := "host_name"
const KEY_HAS_PASSWORD := "has_password"
const KEY_STATUS := "status"
const STATUS_LOBBY := "lobby"
const STATUS_PLAYING := "playing"

## Lobby Steam courant (0 = aucun).
var current_lobby_id: int = 0

var _pending_config: LobbyConfig
var _pending_password: String = ""
var _password_supplied: bool = false


func _ready() -> void:
	Network.session_ended.connect(func(_reason: String) -> void: leave_lobby())
	Network.session_failed.connect(func(_reason: String) -> void: leave_lobby())
	MatchManager.match_started.connect(func() -> void: _set_status(STATUS_PLAYING))
	MatchManager.match_ended.connect(func(_winner: int) -> void: _set_status(STATUS_LOBBY))
	MatchManager.match_aborted.connect(func(_reason: String) -> void: _set_status(STATUS_LOBBY))
	if not SteamService.is_available:
		return
	Steam.lobby_created.connect(_on_lobby_created)
	Steam.lobby_joined.connect(_on_lobby_joined)
	Steam.lobby_match_list.connect(_on_lobby_match_list)
	Steam.join_requested.connect(_on_join_requested)
	_check_command_line.call_deferred()


func is_available() -> bool:
	return SteamService.is_available


# --- Création ----------------------------------------------------------------------------

func create_lobby(config: LobbyConfig) -> void:
	if not is_available():
		join_failed.emit("ERR_STEAM_UNAVAILABLE")
		return
	_pending_config = config
	Steam.createLobby(_to_steam_lobby_type(config.visibility), config.max_players)


func _on_lobby_created(result: int, lobby_id: int) -> void:
	if result != Steam.RESULT_OK or _pending_config == null:
		join_failed.emit("ERR_LOBBY_CREATE_FAILED")
		return
	current_lobby_id = lobby_id
	var config := _pending_config
	_pending_config = null
	Steam.setLobbyJoinable(lobby_id, true)
	Steam.setLobbyData(lobby_id, KEY_GAME, GameConfig.LOBBY_GAME_KEY)
	Steam.setLobbyData(lobby_id, KEY_VERSION, GameConfig.PROTOCOL_VERSION)
	Steam.setLobbyData(lobby_id, KEY_NAME, config.lobby_name)
	Steam.setLobbyData(lobby_id, KEY_HOST_NAME, SteamService.persona_name)
	Steam.setLobbyData(lobby_id, KEY_HAS_PASSWORD, "1" if config.has_password else "0")
	Steam.setLobbyData(lobby_id, KEY_STATUS, STATUS_LOBBY)
	var error := Network.host_steam(config)
	if error != OK:
		push_error("Impossible de démarrer l'hôte Steam : %s" % error_string(error))
		leave_lobby()
		join_failed.emit("ERR_LOBBY_CREATE_FAILED")


# --- Recherche ---------------------------------------------------------------------------

func request_lobby_list() -> void:
	if not is_available():
		lobby_list_received.emit([] as Array[LobbyListing])
		return
	Steam.addRequestLobbyListDistanceFilter(Steam.LOBBY_DISTANCE_FILTER_WORLDWIDE)
	Steam.addRequestLobbyListStringFilter(KEY_GAME, GameConfig.LOBBY_GAME_KEY, Steam.LOBBY_COMPARISON_EQUAL)
	Steam.addRequestLobbyListResultCountFilter(50)
	Steam.requestLobbyList()


func _on_lobby_match_list(lobby_ids: Array) -> void:
	var listings: Array[LobbyListing] = []
	for lobby_id: int in lobby_ids:
		var listing := LobbyListing.new()
		listing.lobby_id = lobby_id
		listing.lobby_name = Steam.getLobbyData(lobby_id, KEY_NAME)
		listing.host_name = Steam.getLobbyData(lobby_id, KEY_HOST_NAME)
		listing.member_count = Steam.getNumLobbyMembers(lobby_id)
		listing.max_members = Steam.getLobbyMemberLimit(lobby_id)
		listing.has_password = Steam.getLobbyData(lobby_id, KEY_HAS_PASSWORD) == "1"
		listing.in_game = Steam.getLobbyData(lobby_id, KEY_STATUS) == STATUS_PLAYING
		listing.version_ok = Steam.getLobbyData(lobby_id, KEY_VERSION) == GameConfig.PROTOCOL_VERSION
		listings.append(listing)
	lobby_list_received.emit(listings)


# --- Rejoindre ---------------------------------------------------------------------------

## Rejoint un lobby. Si un mot de passe est nécessaire et non fourni,
## [signal password_required] est émis : répondez avec [method submit_password].
func join_lobby(lobby_id: int, password: Variant = null) -> void:
	if not is_available():
		join_failed.emit("ERR_STEAM_UNAVAILABLE")
		return
	if Network.transport != Network.Transport.NONE:
		Network.leave()
	_password_supplied = password != null
	_pending_password = password if password != null else ""
	Steam.joinLobby(lobby_id)


func submit_password(password: String) -> void:
	if current_lobby_id == 0:
		return
	_password_supplied = true
	_pending_password = password
	_connect_to_owner()


func cancel_join() -> void:
	leave_lobby()


func _on_lobby_joined(lobby_id: int, _permissions: int, _locked: bool, response: int) -> void:
	if response != Steam.CHAT_ROOM_ENTER_RESPONSE_SUCCESS:
		join_failed.emit(_join_response_to_key(response))
		return
	current_lobby_id = lobby_id
	# L'hôte reçoit aussi ce signal pour son propre lobby : rien de plus à faire.
	if Steam.getLobbyOwner(lobby_id) == SteamService.steam_id:
		return
	if Steam.getLobbyData(lobby_id, KEY_HAS_PASSWORD) == "1" and not _password_supplied:
		password_required.emit(lobby_id)
		return
	_connect_to_owner()


func _connect_to_owner() -> void:
	var owner_id := Steam.getLobbyOwner(current_lobby_id)
	var error := Network.join_steam(owner_id, _pending_password)
	_pending_password = ""
	if error != OK:
		leave_lobby()
		join_failed.emit("ERR_CONNECTION_FAILED")


## Invitation acceptée depuis l'overlay Steam (ou la liste d'amis).
func _on_join_requested(lobby_id: int, _friend_id: int) -> void:
	join_lobby(lobby_id)


## Lancement du jeu via une invitation alors qu'il était fermé : "+connect_lobby <id>".
func _check_command_line() -> void:
	var args := OS.get_cmdline_args()
	var index := args.find("+connect_lobby")
	if index != -1 and index + 1 < args.size() and args[index + 1].is_valid_int():
		join_lobby(args[index + 1].to_int())


# --- Divers ------------------------------------------------------------------------------

func leave_lobby() -> void:
	if current_lobby_id != 0 and is_available():
		Steam.leaveLobby(current_lobby_id)
	current_lobby_id = 0
	_password_supplied = false
	_pending_password = ""


func can_invite() -> bool:
	return is_available() and current_lobby_id != 0


func open_invite_overlay() -> void:
	if can_invite():
		SteamService.open_invite_overlay(current_lobby_id)


func _set_status(status: String) -> void:
	if current_lobby_id == 0 or not Network.is_host() or not is_available():
		return
	Steam.setLobbyData(current_lobby_id, KEY_STATUS, status)
	Steam.setLobbyJoinable(current_lobby_id, status == STATUS_LOBBY)


func _to_steam_lobby_type(visibility: LobbyConfig.Visibility) -> int:
	match visibility:
		LobbyConfig.Visibility.FRIENDS_ONLY:
			return Steam.LOBBY_TYPE_FRIENDS_ONLY
		LobbyConfig.Visibility.PRIVATE:
			return Steam.LOBBY_TYPE_PRIVATE
	return Steam.LOBBY_TYPE_PUBLIC


func _join_response_to_key(response: int) -> String:
	match response:
		2:
			return "ERR_LOBBY_NOT_FOUND"
		4:
			return "ERR_LOBBY_FULL"
		3, 6, 8, 9, 10, 11:
			return "ERR_LOBBY_ACCESS_DENIED"
	return "ERR_CONNECTION_FAILED"
