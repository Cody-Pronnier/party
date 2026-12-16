class_name LobbyListing
extends RefCounted
## Résumé d'un lobby Steam trouvé lors d'une recherche.

var lobby_id: int
var lobby_name: String
var host_name: String
var member_count: int
var max_members: int
var has_password: bool
var in_game: bool
var version_ok: bool


var is_joinable: bool:
	get:
		return version_ok and not in_game and member_count < max_members
