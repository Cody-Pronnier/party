extends RiderState
## Tombé de l'arène : plus aucune simulation.


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	rider.velocity = Vector3.ZERO
	rider.is_dashing = false
