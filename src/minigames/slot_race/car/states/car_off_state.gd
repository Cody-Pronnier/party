extends CarState
## Sortie de rail : la voiture vole hors de la piste, puis est reposée arrêtée sur son rail.

var _time_left: float = 0.0


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	_time_left = car.off_duration
	car.is_off = true


func exit() -> void:
	car.speed = 0.0
	car.slip = 0.0
	car.is_off = false


func physics_update(delta: float) -> void:
	_time_left -= delta
	if _time_left <= 0.0:
		request_transition(SlotCar.STATE_RACING)
