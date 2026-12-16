class_name TideGauge
extends Control
## Jauge verticale du HUD : hauteur de chaque grimpeur et niveau de l'eau.

const BAR_WIDTH: float = 34.0
const WATER_COLOR: Color = Color(0.2, 0.6, 1.0, 0.9)

var _water: float = 0.0
var _top: float = 30.0
## Entrées : { "y": float, "color": Color, "local": bool, "out": bool }
var _entries: Array[Dictionary] = []
var _background := StyleBoxFlat.new()


func _ready() -> void:
	_background.bg_color = Color(0.1, 0.1, 0.18, 0.85)
	_background.set_corner_radius_all(18)
	_background.border_color = Color(1, 1, 1, 0.25)
	_background.set_border_width_all(3)
	_background.shadow_color = Color(0, 0, 0, 0.3)
	_background.shadow_size = 6


func set_data(entries: Array[Dictionary], water: float) -> void:
	_entries = entries
	_water = water
	var highest := water
	for entry in entries:
		highest = maxf(highest, entry.y)
	_top = maxf(highest + 8.0, 30.0)
	queue_redraw()


func _height_to_pixel(meters: float, bar: Rect2) -> float:
	var ratio := clampf(meters / _top, 0.0, 1.0)
	return bar.end.y - ratio * bar.size.y


func _draw() -> void:
	var bar := Rect2(Vector2((size.x - BAR_WIDTH) * 0.5, 0.0), Vector2(BAR_WIDTH, size.y))
	draw_style_box(_background, bar)
	var inner := bar.grow(-6.0)
	# Eau.
	var water_y := _height_to_pixel(_water, inner)
	if water_y < inner.end.y:
		var fill := StyleBoxFlat.new()
		fill.bg_color = WATER_COLOR
		fill.set_corner_radius_all(12)
		draw_style_box(fill, Rect2(inner.position.x, water_y, inner.size.x, inner.end.y - water_y))
	# Grimpeurs (le joueur local par-dessus les autres).
	var ordered := _entries.duplicate()
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return not a.local and b.local)
	for entry: Dictionary in ordered:
		if entry.out:
			continue
		var center := Vector2(bar.get_center().x, _height_to_pixel(entry.y, inner))
		var radius := 13.0 if entry.local else 9.0
		draw_circle(center, radius + 3.0, Color(1, 1, 1) if entry.local else Color(0.1, 0.1, 0.18))
		draw_circle(center, radius, entry.color)
