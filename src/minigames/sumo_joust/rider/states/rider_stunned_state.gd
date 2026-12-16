extends RiderState
## Projeté après un coup : plus de contrôle, la vitesse diminue progressivement.
## Un cavalier projeté à grande vitesse peut à son tour pousser ceux qu'il percute.

const CHAIN_MIN_SPEED: float = 8.0
const CHAIN_TRANSFER: float = 0.6

var _time_left: float = 0.0


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	_time_left = rider.stun_duration


func physics_update(delta: float) -> void:
	_time_left -= delta
	var horizontal := Vector3(rider.velocity.x, 0.0, rider.velocity.z)
	if rider.is_on_floor():
		horizontal = horizontal.move_toward(Vector3.ZERO, rider.knockback_friction * delta * horizontal.length())
	rider.velocity.x = horizontal.x
	rider.velocity.z = horizontal.z
	rider.apply_gravity(delta)
	var speed := horizontal.length()
	for other in rider.move_and_get_hits():
		if speed > CHAIN_MIN_SPEED and other.state_machine.current_state_name != SumoRider.STATE_STUNNED:
			other.receive_hit(rider.direction_to_rider(other), speed * CHAIN_TRANSFER)
	if _time_left <= 0.0 and rider.is_on_floor():
		request_transition(SumoRider.STATE_MOVE)
