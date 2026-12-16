extends HopperState
## En plein bond d'une case à la voisine ; peint la case d'arrivée à l'atterrissage.

var _from: Vector3
var _to: Vector3


func enter(_previous_state: StringName, _data: Dictionary) -> void:
	_from = PaintBoard.cell_to_world(hopper.cell)
	_to = PaintBoard.cell_to_world(hopper.target_cell)


func physics_update(delta: float) -> void:
	hopper.hop_progress += delta / hopper.hop_time
	var t := minf(hopper.hop_progress, 1.0)
	var at := _from.lerp(_to, t)
	at.y = sin(t * PI) * hopper.hop_height
	hopper.position = at
	if hopper.hop_progress >= 1.0:
		hopper.cell = hopper.target_cell
		hopper.position = _to
		request_transition(PaintHopper.STATE_IDLE)
		hopper.game.server_landed(hopper)
