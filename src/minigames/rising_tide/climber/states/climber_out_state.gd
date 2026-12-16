extends ClimberState
## Englouti par l'eau : spectateur.


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	climber.controls_enabled = false
	climber.velocity = Vector2.ZERO
	climber.is_out = true
