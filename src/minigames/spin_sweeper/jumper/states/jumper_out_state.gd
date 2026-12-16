extends JumperState
## Plus de vies : spectateur.


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	jumper.is_out = true
