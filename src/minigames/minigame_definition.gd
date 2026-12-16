class_name MinigameDefinition
extends Resource
## Fiche descriptive d'un mini-jeu : textes (clés de traduction) et scène à charger.

@export var id: StringName
@export var title_key: String
@export_multiline var description_key: String
## Rappel des commandes affiché pendant l'introduction.
@export var controls_key: String
@export_file("*.tscn") var scene_path: String
@export_range(1, 8) var min_players: int = 2
@export var icon: Texture2D
