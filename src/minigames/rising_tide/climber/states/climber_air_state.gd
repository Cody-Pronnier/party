extends ClimberState
## En l'air : gravité, contrôle réduit, atterrissage sur les plateformes traversées en descendant.


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	climber.grounded = false


func physics_update(delta: float) -> void:
	if climber.coyote_left > 0.0 and climber.consume_jump():
		climber.start_jump()
		return
	climber.move_horizontal(delta, climber.air_acceleration)
	var gravity := climber.gravity
	if climber.velocity.y > 0.0 and not climber.jump_held():
		gravity *= climber.short_jump_gravity
	climber.velocity.y = maxf(climber.velocity.y - gravity * delta, -climber.max_fall_speed)
	var old_y := climber.position.y
	var new_y := old_y + climber.velocity.y * delta
	climber.position.y = new_y
	if climber.velocity.y > 0.0:
		return
	# Plateformes franchies pendant cette image (de la plus haute à la plus basse).
	var tower := climber.tower
	var dropping := climber.time() < climber.drop_until
	var index := mini(tower.first_at_or_above(old_y + 0.001), tower.count()) - 1
	while index >= 0 and tower.py[index] >= new_y - 0.001:
		if not (dropping and index == climber.platform_index) and climber.is_over(index):
			climber.platform_index = index
			climber.position.y = tower.py[index]
			request_transition(TideClimber.STATE_GROUND)
			return
		index -= 1
