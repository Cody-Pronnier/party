class_name QuizGlyphView
extends Control
## Dessine un symbole [QuizGlyph] centré dans le contrôle.

const BACKGROUND := Color(0.97, 0.95, 0.9)

var glyph: PackedInt32Array = []:
	set(value):
		glyph = value
		queue_redraw()


func _draw() -> void:
	if glyph.is_empty():
		return
	var side := minf(size.x, size.y)
	var origin := (size - Vector2(side, side)) * 0.5
	var background := StyleBoxFlat.new()
	background.bg_color = BACKGROUND
	background.set_corner_radius_all(int(side * 0.14))
	background.anti_aliasing = true
	draw_style_box(background, Rect2(origin, Vector2(side, side)))
	var cell := side / 3.0
	var radius := cell * 0.36
	for k in QuizGlyph.ELEMENTS:
		var e := k * QuizGlyph.STRIDE
		var center := origin + Vector2(glyph[e + 1] % 3 + 0.5, glyph[e + 1] / 3 + 0.5) * cell
		_draw_shape(glyph[e], center, radius, QuizGlyph.PALETTE[glyph[e + 2]], glyph[e + 3])


func _draw_shape(kind: int, center: Vector2, radius: float, color: Color, rotation_index: int) -> void:
	var angle := rotation_index * PI * 0.5
	match kind:
		QuizGlyph.Kind.CIRCLE:
			draw_circle(center, radius, color)
		QuizGlyph.Kind.RING:
			draw_arc(center, radius * 0.75, 0.0, TAU, 40, color, radius * 0.5, true)
		QuizGlyph.Kind.SQUARE:
			_polygon([Vector2(-0.8, -0.8), Vector2(0.8, -0.8), Vector2(0.8, 0.8), Vector2(-0.8, 0.8)], center, radius, 0.0, color)
		QuizGlyph.Kind.TRIANGLE:
			_polygon([Vector2(0, -1), Vector2(0.95, 0.8), Vector2(-0.95, 0.8)], center, radius, angle, color)
		QuizGlyph.Kind.HALF_DISC:
			var points: Array[Vector2] = []
			for i in 17:
				var a := PI + PI * i / 16.0
				points.append(Vector2(cos(a), sin(a) + 0.45))
			_polygon(points, center, radius, angle, color)
		QuizGlyph.Kind.BAR:
			_polygon([Vector2(-1, -0.32), Vector2(1, -0.32), Vector2(1, 0.32), Vector2(-1, 0.32)], center, radius, angle, color)
		QuizGlyph.Kind.ELL:
			_polygon([Vector2(-0.9, -0.9), Vector2(-0.3, -0.9), Vector2(-0.3, 0.3), Vector2(0.9, 0.3),
					Vector2(0.9, 0.9), Vector2(-0.9, 0.9)], center, radius, angle, color)
		QuizGlyph.Kind.CROSS:
			var bar: Array[Vector2] = [Vector2(-1, -0.28), Vector2(1, -0.28), Vector2(1, 0.28), Vector2(-1, 0.28)]
			_polygon(bar, center, radius, rotation_index * PI * 0.25, color)
			_polygon(bar, center, radius, rotation_index * PI * 0.25 + PI * 0.5, color)


func _polygon(points: Array[Vector2], center: Vector2, radius: float, angle: float, color: Color) -> void:
	var transformed := PackedVector2Array()
	for p in points:
		transformed.append(center + p.rotated(angle) * radius)
	draw_colored_polygon(transformed, color)
