extends HopperState
## Sonné par une éclaboussure : immobile un instant.


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	hopper.stunned = true


func exit() -> void:
	hopper.stunned = false


func physics_update(_delta: float) -> void:
	if hopper.stun_left <= 0.0:
		request_transition(PaintHopper.STATE_IDLE)
