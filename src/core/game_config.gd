class_name GameConfig
extends RefCounted
## Constantes globales du jeu. Aucune logique ici : uniquement des valeurs partagées.

## App ID Steam. 480 = « Spacewar », l'App ID de test fourni par Valve.
## À remplacer par le vôtre une fois la page Steamworks créée.
const STEAM_APP_ID: int = 480

## Clé écrite dans les données de lobby Steam pour ne lister que NOS lobbies
## (indispensable avec l'App ID 480 partagé par des milliers de projets).
const LOBBY_GAME_KEY: String = "party_minigames"

## Les clients avec une version différente de l'hôte sont refusés.
const PROTOCOL_VERSION: String = "2"

const MIN_PLAYERS: int = 2
const MAX_PLAYERS: int = 8
## Nombre de héros jouables (voir [constant CharacterModel.MODELS]).
const CHARACTER_COUNT: int = 6
const WIN_TARGETS: Array[int] = [2, 3, 5]
const DEFAULT_WIN_TARGET: int = 3
## Vote du prochain mini-jeu : nombre de propositions et durée maximale (s).
const VOTE_CHOICES: int = 3
const VOTE_DURATION: float = 12.0

## Port utilisé par le transport ENet (tests en local / LAN, sans Steam).
const ENET_DEFAULT_PORT: int = 24680

const PLAYER_COLORS: Array[Color] = [
	Color("#e6484f"), # rouge
	Color("#3d8bfd"), # bleu
	Color("#3fc06b"), # vert
	Color("#f5c518"), # jaune
	Color("#a65ee8"), # violet
	Color("#ff8a2b"), # orange
	Color("#2ccfd1"), # cyan
	Color("#f06bc4"), # rose
]


static func player_color(color_index: int) -> Color:
	return PLAYER_COLORS[posmod(color_index, PLAYER_COLORS.size())]
