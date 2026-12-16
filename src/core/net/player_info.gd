class_name PlayerInfo
extends RefCounted
## Données d'un joueur de la session (humain ou bot). Répliquées par le serveur via
## [method to_dict] / [method from_dict] (seuls des types simples transitent sur le réseau).
##
## Les bots ont un [member peer_id] NÉGATIF : ils n'existent que dans la liste des joueurs
## et sont simulés par le serveur. Ils sont toujours prêts.

enum BotDifficulty { EASY, NORMAL, HARD }

const DIFFICULTY_KEYS: Array[String] = ["BOT_EASY", "BOT_NORMAL", "BOT_HARD"]

var peer_id: int = 0
## 0 si le joueur n'est pas connecté via Steam (ENet, solo, bot).
var steam_id: int = 0
var display_name: String = ""
var color_index: int = 0
## Héros choisi (indice dans [constant CharacterModel.MODELS]).
var character: int = 0
## Cosmétiques (indices dans [Cosmetics]) : chapeau, traînée, monture de la joute.
var hat: int = 0
var trail: int = 0
var mount: int = 0
var is_ready: bool = false
var is_bot: bool = false
var bot_difficulty: BotDifficulty = BotDifficulty.NORMAL


var color: Color:
	get:
		return GameConfig.player_color(color_index)


var is_host: bool:
	get:
		return peer_id == 1


func to_dict() -> Dictionary:
	return {
		"peer_id": peer_id,
		"steam_id": steam_id,
		"display_name": display_name,
		"color_index": color_index,
		"character": character,
		"hat": hat,
		"trail": trail,
		"mount": mount,
		"is_ready": is_ready,
		"is_bot": is_bot,
		"bot_difficulty": bot_difficulty,
	}


static func from_dict(data: Dictionary) -> PlayerInfo:
	var info := PlayerInfo.new()
	info.peer_id = data.get("peer_id", 0)
	info.steam_id = data.get("steam_id", 0)
	info.display_name = data.get("display_name", "?")
	info.color_index = data.get("color_index", 0)
	info.character = data.get("character", 0)
	info.hat = Cosmetics.clamp_index(Cosmetics.Kind.HAT, data.get("hat", 0))
	info.trail = Cosmetics.clamp_index(Cosmetics.Kind.TRAIL, data.get("trail", 0))
	info.mount = Cosmetics.clamp_index(Cosmetics.Kind.MOUNT, data.get("mount", 0))
	info.is_ready = data.get("is_ready", false)
	info.is_bot = data.get("is_bot", false)
	info.bot_difficulty = data.get("bot_difficulty", BotDifficulty.NORMAL)
	return info
