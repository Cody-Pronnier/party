extends CarState
## En course sur le rail.


func physics_update(delta: float) -> void:
	if car.drive(delta):
		request_transition(SlotCar.STATE_OFF)
