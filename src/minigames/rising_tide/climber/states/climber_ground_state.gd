extends ClimberState
## Debout sur une plateforme (ou sur le sol). Suit la plateforme si elle bouge.

var _last_platform_x: float = 0.0


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	climber.grounded = true
	climber.velocity.y = 0.0
	if climber.tower and climber.tower.is_built():
		_last_platform_x = climber.tower.platform_x(climber.platform_index, climber.time())


func physics_update(delta: float) -> void:
	var index := climber.platform_index
	# Entraîné par une plateforme mobile.
	var platform_x := climber.tower.platform_x(index, climber.time())
	climber.position.x += platform_x - _last_platform_x
	_last_platform_x = platform_x
	climber.move_horizontal(delta, climber.ground_acceleration)
	climber.position.y = climber.tower.py[index]
	if climber.consume_jump():
		climber.start_jump()
	elif index > 0 and climber.wants_drop():
		# Se laisse tomber à travers la plateforme.
		climber.drop_until = climber.time() + climber.drop_time
		request_transition(TideClimber.STATE_AIR)
	elif not climber.is_over(index):
		climber.coyote_left = climber.coyote_time
		request_transition(TideClimber.STATE_AIR)
