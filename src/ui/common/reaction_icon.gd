class_name ReactionIcon
extends Control
## Icône de réaction dessinée en code (pas d'emoji : la police du jeu n'en a pas) :
## bulle blanche avec une pointe vers le haut, et dedans un visage qui rit, un visage en colère,
## un visage qui pleure, ou un cœur « GG ».

const OUTLINE := Color(0.12, 0.08, 0.2)
const FACE := Color(1.0, 0.82, 0.25)
const ANGRY_FACE := Color(1.0, 0.45, 0.32)
const MOUTH := Color(0.55, 0.12, 0.2)
const TEAR := Color(0.35, 0.7, 1.0)
const HEART := Color(1.0, 0.32, 0.5)

var reaction: int = 0
var with_bubble: bool = true
var accent: Color = Color.WHITE ## Couleur du liseré de la bulle (couleur du joueur).


func _init(p_reaction: int = 0, icon_size: float = 84.0) -> void:
	reaction = p_reaction
	custom_minimum_size = Vector2.ONE * icon_size
	size = custom_minimum_size
	pivot_offset = size * 0.5
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var s := minf(size.x, size.y)
	var c := size * 0.5
	var r := s * 0.3
	if with_bubble:
		var bubble_r := s * 0.46
		var tail := PackedVector2Array([c + Vector2(-s * 0.12, -bubble_r * 0.8), c + Vector2(0, -s * 0.5),
			c + Vector2(s * 0.12, -bubble_r * 0.8)])
		draw_colored_polygon(_grow(tail, c, 4.0), OUTLINE)
		draw_circle(c, bubble_r + 4.0, OUTLINE)
		draw_circle(c, bubble_r + 1.5, accent)
		draw_colored_polygon(tail, Color.WHITE)
		draw_circle(c, bubble_r - 2.5, Color.WHITE)
		c.y += s * 0.02
	else:
		r = s * 0.42
	match reaction:
		Reactions.Reaction.LAUGH:
			_face(c, r, FACE)
			_laugh(c, r)
		Reactions.Reaction.ANGRY:
			_face(c, r, ANGRY_FACE)
			_angry(c, r)
		Reactions.Reaction.CRY:
			_face(c, r, FACE)
			_cry(c, r)
		_:
			_gg(c, r)


func _face(c: Vector2, r: float, color: Color) -> void:
	draw_circle(c, r + 3.0, OUTLINE)
	draw_circle(c, r, color)
	draw_circle(c + Vector2(-r * 0.35, -r * 0.4), r * 0.22, color.lightened(0.35))


func _laugh(c: Vector2, r: float) -> void:
	var w := maxf(2.5, r * 0.13)
	for side in [-1.0, 1.0]:
		draw_arc(c + Vector2(side * r * 0.38, -r * 0.12), r * 0.17, PI * 1.1, PI * 1.9, 10, OUTLINE, w, true)
		# Larmes de rire.
		draw_circle(c + Vector2(side * r * 0.86, r * 0.05), r * 0.13, TEAR)
	var mouth := PackedVector2Array()
	for i in 13:
		var a := PI * i / 12.0
		mouth.append(c + Vector2(cos(a) * r * 0.58, r * 0.12 + sin(a) * r * 0.55))
	draw_colored_polygon(mouth, MOUTH)
	draw_polyline(mouth + PackedVector2Array([mouth[0]]), OUTLINE, w * 0.8, true)
	draw_circle(c + Vector2(0, r * 0.52), r * 0.18, Color(1.0, 0.45, 0.5))


func _angry(c: Vector2, r: float) -> void:
	var w := maxf(3.0, r * 0.15)
	for side in [-1.0, 1.0]:
		draw_line(c + Vector2(side * r * 0.62, -r * 0.42), c + Vector2(side * r * 0.12, -r * 0.18), OUTLINE, w, true)
		draw_circle(c + Vector2(side * r * 0.36, r * 0.02), r * 0.11, OUTLINE)
	draw_arc(c + Vector2(0, r * 0.72), r * 0.38, PI * 1.2, PI * 1.8, 10, OUTLINE, w, true)
	# Petite veine qui palpite.
	var vein := c + Vector2(r * 0.85, -r * 0.85)
	for i in 4:
		var a := PI * 0.5 * i
		draw_arc(vein + Vector2(cos(a), sin(a)) * r * 0.2, r * 0.13, a + PI * 0.75, a + PI * 1.25, 6, Color(0.85, 0.1, 0.15), w * 0.7, true)


func _cry(c: Vector2, r: float) -> void:
	var w := maxf(2.5, r * 0.13)
	for side in [-1.0, 1.0]:
		var eye := c + Vector2(side * r * 0.38, -r * 0.08)
		draw_arc(eye, r * 0.16, PI * 0.1, PI * 0.9, 8, OUTLINE, w, true)
		# Ruisseau de larmes sous chaque œil.
		draw_rect(Rect2(eye + Vector2(-r * 0.1, r * 0.1), Vector2(r * 0.2, r * 0.75)), TEAR)
		draw_circle(eye + Vector2(0, r * 0.85), r * 0.12, TEAR)
	var wobble := PackedVector2Array()
	for i in 9:
		var x := -r * 0.35 + r * 0.7 * i / 8.0
		wobble.append(c + Vector2(x, r * 0.52 + sin(i * PI * 0.5) * r * 0.06))
	draw_polyline(wobble, OUTLINE, w, true)


func _gg(c: Vector2, r: float) -> void:
	var heart := PackedVector2Array()
	for i in 40:
		var t := TAU * i / 40.0
		var x := 16.0 * pow(sin(t), 3)
		var y := -(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))
		heart.append(c + Vector2(x, y + 2.0) * r / 15.0)
	draw_colored_polygon(_grow(heart, c, 3.0), OUTLINE)
	draw_colored_polygon(heart, HEART)
	draw_circle(c + Vector2(-r * 0.5, -r * 0.45), r * 0.18, HEART.lightened(0.45))
	var font := get_theme_font(&"font", &"Label")
	var font_size := int(r * 0.95)
	var text_size := font.get_string_size("GG", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var at := c + Vector2(-text_size.x * 0.5, font.get_ascent(font_size) * 0.38)
	draw_string_outline(font, at, "GG", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, int(r * 0.2), OUTLINE)
	draw_string(font, at, "GG", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)


## Agrandit un polygone autour de [param c] (contour épais sous la forme pleine).
func _grow(points: PackedVector2Array, c: Vector2, amount: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	for p in points:
		result.append(p + (p - c).normalized() * amount)
	return result
