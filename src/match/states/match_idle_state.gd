extends State
## Aucune partie en cours : on s'assure que plus aucun mini-jeu n'est chargé.


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	MatchManager.unload_minigame()
	MatchManager.current_definition = null
