extends RiderState
## Bond en avant : le premier cavalier percuté est violemment projeté.

var _time_left: float = 0.0
var _direction: Vector3


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	_time_left = rider.dash_duration
	var wish := rider.get_move_input()
	_direction = wish.normalized() if wish.length_squared() > 0.1 else rider.get_facing()
	_direction.y = 0.0
	_direction = _direction.normalized()
	rider.face_instantly(_direction)
	rider.is_dashing = true


func exit() -> void:
	rider.is_dashing = false
	rider.dash_cooldown_left = rider.dash_cooldown


func physics_update(delta: float) -> void:
	_time_left -= delta
	rider.velocity.x = _direction.x * rider.dash_speed
	rider.velocity.z = _direction.z * rider.dash_speed
	rider.apply_gravity(delta)
	var hits := rider.move_and_get_hits()
	if not hits.is_empty():
		var target := hits[0]
		var push := (_direction * 0.6 + rider.direction_to_rider(target) * 0.4).normalized()
		target.receive_hit(push, rider.hit_force)
		# Léger recul de l'attaquant.
		rider.velocity = -_direction * 2.0
		request_transition(SumoRider.STATE_MOVE)
		return
	if _time_left <= 0.0:
		rider.velocity.x *= 0.3
		rider.velocity.z *= 0.3
		request_transition(SumoRider.STATE_MOVE)
