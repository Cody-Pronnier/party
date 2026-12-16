extends PaddleState
## Coup de boutoir : la palette avance brièvement vers le centre. Une bille touchée
## pendant ce coup repart beaucoup plus vite.

var _time: float = 0.0


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	_time = 0.0
	paddle.is_smashing = true


func exit() -> void:
	paddle.is_smashing = false
	paddle.lunge = 0.0
	paddle.smash_cooldown_left = paddle.smash_cooldown


func physics_update(delta: float) -> void:
	_time += delta
	var t := clampf(_time / paddle.smash_duration, 0.0, 1.0)
	# Aller-retour rapide (demi-sinusoïde).
	paddle.lunge = sin(t * PI) * paddle.smash_reach
	paddle.slide(delta, 0.5)
	if t >= 1.0:
		request_transition(GuardPaddle.STATE_MOVE)
