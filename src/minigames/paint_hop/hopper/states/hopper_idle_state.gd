extends HopperState
## Posé sur une case : bondit dès qu'une direction est demandée.


func physics_update(_delta: float) -> void:
	if hopper.stun_left > 0.0:
		request_transition(PaintHopper.STATE_STUNNED)
		return
	var direction := hopper.wanted_direction()
	if direction != Vector2i.ZERO:
		hopper.try_hop(direction)
