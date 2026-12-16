extends State
## Affichage du vainqueur de la manche, puis manche suivante ou fin de partie.

const DURATION: float = 4.5
## Délai entre la disparition des joueurs et le déchargement du mini-jeu,
## pour que les messages de « despawn » arrivent avant la suppression de la scène.
const DESPAWN_DELAY: float = 0.3

var _epoch: int = 0


func enter(_previous_state: StringName, data: Dictionary) -> void:
	_epoch += 1
	var epoch := _epoch
	var winner: int = data.get("winner", Minigame.DRAW)
	if is_instance_valid(MatchManager.current_minigame):
		MatchManager.current_minigame.stop()
	MatchManager.round_history.append({ "winner": winner,
		"minigame": MatchManager.current_definition.id if MatchManager.current_definition else &"" })
	MatchManager.set_scores_from(data.get("scores", {}))
	MatchManager.round_finished.emit(winner)

	if not multiplayer.is_server():
		return
	await get_tree().create_timer(DURATION).timeout
	if epoch != _epoch:
		return
	if is_instance_valid(MatchManager.current_minigame):
		MatchManager.current_minigame.server_despawn()
	await get_tree().create_timer(DESPAWN_DELAY).timeout
	if epoch != _epoch:
		return
	if MatchManager.scores.get(winner, 0) >= MatchManager.wins_to_win:
		MatchManager.server_change_state(MatchManager.STATE_MATCH_END, { "winner": winner })
	else:
		MatchManager.server_next_round()


func exit() -> void:
	_epoch += 1
	MatchManager.unload_minigame()
