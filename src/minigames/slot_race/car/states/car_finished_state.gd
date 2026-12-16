extends CarState
## Ligne d'arrivée franchie : la voiture termine son élan en roue libre.


func physics_update(delta: float) -> void:
	car.speed = move_toward(car.speed, 0.0, car.brake_force * 0.4 * delta)
	car.distance += car.speed * delta
