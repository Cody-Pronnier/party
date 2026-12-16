extends RiderState
## Déplacement libre sur la glace : l'élan se conserve longtemps (faible accélération,
## faible freinage). Les collisions « douces » poussent légèrement les autres cavaliers.


func physics_update(delta: float) -> void:
	var wish := rider.get_move_input()
	var horizontal := Vector3(rider.velocity.x, 0.0, rider.velocity.z)
	var rate := rider.acceleration if wish.length_squared() > 0.01 else rider.friction
	horizontal = horizontal.move_toward(wish * rider.move_speed, rate * delta)
	rider.velocity.x = horizontal.x
	rider.velocity.z = horizontal.z
	rider.turn_towards(wish, delta)
	rider.apply_gravity(delta)
	for other in rider.move_and_get_hits():
		if other.state_machine.current_state_name == SumoRider.STATE_MOVE:
			other.velocity += rider.direction_to_rider(other) * rider.bump_force
