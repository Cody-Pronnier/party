class_name EchoDial
extends Control
## Cadran de boucle du HUD de « Échos » : un anneau qui se remplit pendant la boucle, avec le
## nombre de secondes restantes au centre. Il vire à l'orange juste avant les nouveaux échos.

const TRACK_COLOR := Color(1, 1, 1, 0.12)
const FILL_COLOR := Color(0.31, 0.85, 1.0)
const WARN_COLOR := Color(1.0, 0.45, 0.3)
const THICKNESS: float = 10.0

var progress: float = 0.0:
	set(value):
		progress = value
		queue_redraw()
var warning: bool = false:
	set(value):
		warning = value
		queue_redraw()

var _label := Label.new()


func _ready() -> void:
	custom_minimum_size = Vector2(88, 88)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.theme_type_variation = &"HeaderMedium"
	_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	add_child(_label)


func set_seconds(value: int) -> void:
	_label.text = str(value)


func _draw() -> void:
	var center := size * 0.5
	var radius := minf(size.x, size.y) * 0.5 - THICKNESS * 0.5
	draw_circle(center, radius - THICKNESS * 0.5, Color(0, 0, 0, 0.25))
	draw_arc(center, radius, 0.0, TAU, 64, TRACK_COLOR, THICKNESS, true)
	if progress > 0.001:
		var color := WARN_COLOR if warning else FILL_COLOR
		draw_arc(center, radius, -PI * 0.5, -PI * 0.5 + TAU * progress, 64, color, THICKNESS, true)
