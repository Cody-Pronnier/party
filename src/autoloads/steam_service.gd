extends Node
## Autoload « SteamService » : initialisation de Steam, identité du joueur local et avatars.
##
## Si Steam n'est pas disponible (client fermé, pas de compte…), [member is_available]
## reste à false et le jeu reste jouable en ENet (tests en local).

signal avatar_loaded(steam_id: int, texture: Texture2D)
signal persona_changed(steam_id: int)

var is_available: bool = false
var steam_id: int = 0
var persona_name: String = ""

var _avatar_cache: Dictionary[int, Texture2D] = {}
var _pending_avatars: Dictionary[int, bool] = {}


func _init() -> void:
	# Doit être défini AVANT l'initialisation de l'API Steam.
	OS.set_environment("SteamAppId", str(GameConfig.STEAM_APP_ID))
	OS.set_environment("SteamGameId", str(GameConfig.STEAM_APP_ID))


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not Engine.has_singleton("Steam"):
		push_warning("GodotSteam introuvable : fonctionnalités Steam désactivées.")
		return
	var result: Dictionary = Steam.steamInitEx()
	if result.get("status", -1) != Steam.STEAM_API_INIT_RESULT_OK:
		push_warning("Steam non initialisé : %s" % result.get("verbal", "erreur inconnue"))
		return
	is_available = true
	steam_id = Steam.getSteamID()
	persona_name = Steam.getPersonaName()
	Steam.avatar_loaded.connect(_on_avatar_loaded)
	Steam.persona_state_change.connect(_on_persona_state_change)
	print("Steam OK : %s (%d)" % [persona_name, steam_id])


func _process(_delta: float) -> void:
	if is_available:
		Steam.run_callbacks()


func get_player_name(id: int) -> String:
	if not is_available or id == 0:
		return ""
	return Steam.getFriendPersonaName(id)


## Retourne l'avatar en cache, ou null en lançant son chargement
## (le résultat arrivera via [signal avatar_loaded]).
func get_avatar(id: int) -> Texture2D:
	if _avatar_cache.has(id):
		return _avatar_cache[id]
	if is_available and id != 0 and not _pending_avatars.has(id):
		_pending_avatars[id] = true
		Steam.getPlayerAvatar(Steam.AVATAR_MEDIUM, id)
	return null


func open_invite_overlay(lobby_id: int) -> void:
	if is_available:
		Steam.activateGameOverlayInviteDialog(lobby_id)


func _on_avatar_loaded(id: int, size: int, data: Variant) -> void:
	_pending_avatars.erase(id)
	var bytes := PackedByteArray(data)
	if bytes.size() != size * size * 4:
		return
	var image := Image.create_from_data(size, size, false, Image.FORMAT_RGBA8, bytes)
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	_avatar_cache[id] = texture
	avatar_loaded.emit(id, texture)


func _on_persona_state_change(id: int, _flags: int) -> void:
	persona_changed.emit(id)
