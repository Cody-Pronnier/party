class_name FreezePhaseState
extends State
## Base des phases de la statue (serveur uniquement). Les règles propres à chaque phase
## vivent ici : le mini-jeu se contente de leur transmettre les actions des joueurs.

var race: FreezeRace:
	get:
		return owner as FreezeRace

var duration: float = 0.0
var time: float = 0.0


func time_left() -> float:
	return maxf(duration - time, 0.0)


## Un joueur a appuyé sur une touche d'avancée.
func on_runner_action(_runner: FreezeRunner, _action: StringName) -> void:
	pass


## Un joueur a tapé une touche de combinaison ([param letter] au clavier, [param pad] à la manette).
func on_combo_input(_runner: FreezeRunner, _letter: String, _pad: int) -> void:
	pass
