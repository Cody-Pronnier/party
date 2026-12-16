extends PaddleState
## Joueur éliminé : la palette ne bouge plus.


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	paddle.velocity = 0.0
	paddle.lunge = 0.0
	paddle.is_smashing = false
