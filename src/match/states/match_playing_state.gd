extends State
## Compte à rebours puis manche en cours. Le serveur attend que le mini-jeu désigne un vainqueur.

const COUNTDOWN_FROM: int = 3

var _epoch: int = 0


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	_epoch += 1
	var epoch := _epoch
	var minigame: Minigame = MatchManager.current_minigame
	if multiplayer.is_server():
		minigame.finished.connect(_server_on_minigame_finished, CONNECT_ONE_SHOT)

	for value in range(COUNTDOWN_FROM, 0, -1):
		MatchManager.countdown_tick.emit(value)
		await get_tree().create_timer(1.0).timeout
		if epoch != _epoch:
			return
	MatchManager.countdown_tick.emit(0)
	minigame.begin()
	MatchManager.minigame_began.emit()


func exit() -> void:
	_epoch += 1
	var minigame: Minigame = MatchManager.current_minigame
	if is_instance_valid(minigame) and minigame.finished.is_connected(_server_on_minigame_finished):
		minigame.finished.disconnect(_server_on_minigame_finished)


func _server_on_minigame_finished(winner_peer_id: int) -> void:
	var new_scores: Dictionary = MatchManager.scores.duplicate()
	if new_scores.has(winner_peer_id):
		new_scores[winner_peer_id] += 1
	MatchManager.server_change_state(MatchManager.STATE_ROUND_RESULT, {
		"winner": winner_peer_id,
		"scores": new_scores,
	})
