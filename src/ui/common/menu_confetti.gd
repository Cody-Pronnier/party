class_name MenuConfetti
extends Control
## Confettis décoratifs qui flottent lentement derrière les menus (cercles, étoiles, gribouillis).

const COLORS: Array[Color] = [
	Color("#ffd23f"), Color("#ff8a2b"), Color("#2fc56b"), Color("#1fb2e0"), Color("#ff4fa3"), Color("#ffffff"),
]
const INK := Color("#1d1238")

@export var count: int = 26

var _pieces: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rng.randomize()
	for i in count:
		_pieces.append(_new_piece(true))


func _process(delta: float) -> void:
	var area := size
	for piece in _pieces:
		piece.position += piece.velocity * delta
		piece.rotation += piece.spin * delta
		piece.position.x += sin(Time.get_ticks_msec() * 0.001 * piece.sway + piece.phase) * 12.0 * delta
		if piece.position.y < -60.0:
			piece.merge(_new_piece(false), true)
			piece.position = Vector2(_rng.randf() * area.x, area.y + 60.0)
	queue_redraw()


func _new_piece(anywhere: bool) -> Dictionary:
	var area := size if size != Vector2.ZERO else Vector2(1920, 1080)
	return {
		"position": Vector2(_rng.randf() * area.x, _rng.randf() * area.y if anywhere else area.y + 60.0),
		"velocity": Vector2(_rng.randf_range(-8.0, 8.0), -_rng.randf_range(18.0, 45.0)),
		"rotation": _rng.randf() * TAU,
		"spin": _rng.randf_range(-1.2, 1.2),
		"sway": _rng.randf_range(0.5, 1.5),
		"phase": _rng.randf() * TAU,
		"size": _rng.randf_range(10.0, 26.0),
		"kind": _rng.randi_range(0, 2),
		"color": COLORS[_rng.randi_range(0, COLORS.size() - 1)],
	}


func _draw() -> void:
	for piece in _pieces:
		draw_set_transform(piece.position, piece.rotation)
		var s: float = piece.size
		var color: Color = piece.color
		match piece.kind:
			0:
				draw_circle(Vector2.ZERO, s * 0.5 + 3.0, INK)
				draw_circle(Vector2.ZERO, s * 0.5, color)
			1:
				var star := _star(s * 0.75, s * 0.33)
				draw_colored_polygon(_star(s * 0.75 + 4.0, s * 0.33 + 3.0), INK)
				draw_colored_polygon(star, color)
			_:
				var points := PackedVector2Array()
				for i in 7:
					points.append(Vector2((i - 3) * s * 0.3, sin(i * 1.6) * s * 0.25))
				draw_polyline(points, INK, 9.0, true)
				draw_polyline(points, color, 4.5, true)
	draw_set_transform(Vector2.ZERO)


static func _star(outer: float, inner: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in 10:
		var radius := outer if i % 2 == 0 else inner
		var angle := -PI * 0.5 + i * PI / 5.0
		points.append(Vector2(cos(angle), sin(angle)) * radius)
	return points
