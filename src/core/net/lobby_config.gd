class_name LobbyConfig
extends RefCounted
## Paramètres d'un salon, choisis par l'hôte à la création.

enum Visibility { PUBLIC, FRIENDS_ONLY, PRIVATE }

var lobby_name: String = ""
## Jamais transmis aux clients (voir [method to_public_dict]).
var password: String = ""
var max_players: int = 4
var visibility: Visibility = Visibility.PUBLIC
var wins_to_win: int = GameConfig.DEFAULT_WIN_TARGET


var has_password: bool:
	get:
		return not password.is_empty()


## Version envoyée aux clients : le mot de passe est retiré, seul un booléen subsiste.
func to_public_dict() -> Dictionary:
	return {
		"lobby_name": lobby_name,
		"has_password": has_password,
		"max_players": max_players,
		"visibility": visibility,
		"wins_to_win": wins_to_win,
	}


static func from_public_dict(data: Dictionary) -> LobbyConfig:
	var config := LobbyConfig.new()
	config.lobby_name = data.get("lobby_name", "")
	config.max_players = data.get("max_players", 4)
	config.visibility = data.get("visibility", Visibility.PUBLIC)
	config.wins_to_win = data.get("wins_to_win", GameConfig.DEFAULT_WIN_TARGET)
	# Valeur factice : le client sait seulement qu'un mot de passe existe.
	config.password = "*" if data.get("has_password", false) else ""
	return config
