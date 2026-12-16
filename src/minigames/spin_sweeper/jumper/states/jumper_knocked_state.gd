extends JumperState
## Éjecté dans l'eau. Revient sur la plateforme (invulnérable un court instant) s'il reste des vies.

var _time: float = 0.0


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	_time = 0.0
	jumper.height = 0.0
	jumper.vertical_speed = 0.0
	jumper.planar_velocity = Vector3.ZERO
	jumper.ducking = false
	jumper.is_knocked = true


func exit() -> void:
	if jumper.lives > 0:
		jumper.respawn()
	jumper.is_knocked = false
	jumper.invulnerable = jumper.invulnerable_time


func physics_update(delta: float) -> void:
	_time += delta
	if _time >= jumper.knock_duration:
		request_transition(SweepJumper.STATE_STAND if jumper.lives > 0 else SweepJumper.STATE_OUT)
