extends State
## Fin de partie : podium. L'hôte ramène tout le monde au salon (ou automatiquement).

var _epoch: int = 0


func enter(_previous_state: StringName, data: Dictionary) -> void:
	_epoch += 1
	var epoch := _epoch
	MatchManager.match_ended.emit(data.get("winner", Minigame.DRAW))
	if multiplayer.is_server():
		await get_tree().create_timer(MatchManager.MATCH_END_DURATION).timeout
		if epoch == _epoch:
			MatchManager.server_return_to_lobby()


func exit() -> void:
	_epoch += 1
