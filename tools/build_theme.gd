extends SceneTree
## Génère le thème « arcade cartoon » de l'interface (res://src/ui/theme/main_theme.tres)
## (icônes dessinées par le script et intégrées au thème).
##
## Le thème est la source utilisée par le jeu ; ce script sert à le régénérer après avoir
## modifié la palette ou les styles ci-dessous :
##   godot --headless --path . -s tools/build_theme.gd

const THEME_PATH: String = "res://src/ui/theme/main_theme.tres"
const FONT_PATH: String = "res://assets/fonts/lilita_one_regular.ttf"

# --- Palette -------------------------------------------------------------------------------
const INK := Color("#1d1238")
const VIOLET := Color("#6c4cf5")
const ORANGE := Color("#ff8a2b")
const GREEN := Color("#2fc56b")
const CYAN := Color("#1fb2e0")
const PINK := Color("#ff4fa3")
const RED := Color("#ef4747")
const YELLOW := Color("#ffd23f")
const PANEL := Color("#2c1d63")
const CARD := Color("#3e2b8a")
const CREAM := Color("#fff4dc")
const LAVENDER := Color("#d4c8ff")

const BUTTON_COLORS: Dictionary = {
	&"ButtonOrange": ORANGE,
	&"ButtonGreen": GREEN,
	&"ButtonCyan": CYAN,
	&"ButtonPink": PINK,
	&"ButtonRed": RED,
}

var theme := Theme.new()


func _initialize() -> void:
	_build_fonts()
	_build_labels()
	_build_buttons()
	_build_panels()
	_build_inputs()
	_build_tabs_and_popups()
	_build_sliders_and_scrollbars()
	_build_toggles()
	var error := ResourceSaver.save(theme, THEME_PATH)
	print("Thème enregistré : ", THEME_PATH, " (", error_string(error), ")")
	quit()


# --- Polices et textes ---------------------------------------------------------------------

func _build_fonts() -> void:
	var fallback := SystemFont.new()
	fallback.font_names = PackedStringArray(["Segoe UI", "Segoe UI Symbol", "Noto Sans", "DejaVu Sans", "Arial"])
	var main := FontVariation.new()
	main.base_font = load(FONT_PATH)
	main.fallbacks = [fallback]
	theme.default_font = main
	theme.default_font_size = 26


func _build_labels() -> void:
	theme.set_color(&"font_color", &"Label", Color.WHITE)
	theme.set_color(&"font_outline_color", &"Label", INK)
	_label_variation(&"Huge", 180, 22, Vector2(0, 12))
	_label_variation(&"HeaderLarge", 72, 16, Vector2(0, 7))
	_label_variation(&"HeaderMedium", 42, 12, Vector2(0, 5))
	_label_variation(&"HeaderSmall", 32, 9, Vector2(0, 4))
	_label_variation(&"HintLabel", 22, 6, Vector2.ZERO)
	theme.set_color(&"font_color", &"HintLabel", LAVENDER)
	# Titre du menu : jaune, gros contour et ombre rose décalée.
	_label_variation(&"TitleLabel", 150, 30, Vector2(0, 14))
	theme.set_color(&"font_color", &"TitleLabel", YELLOW)
	theme.set_color(&"font_shadow_color", &"TitleLabel", PINK)
	# Ruban (titres de panneaux) et bulle (messages d'aide).
	theme.set_type_variation(&"RibbonLabel", &"Label")
	theme.set_stylebox(&"normal", &"RibbonLabel", _box(ORANGE, 16, 4, 8, Vector4(26, 6, 26, 8)))
	theme.set_constant(&"outline_size", &"RibbonLabel", 9)
	theme.set_font_size(&"font_size", &"RibbonLabel", 32)
	theme.set_type_variation(&"BubbleLabel", &"Label")
	theme.set_stylebox(&"normal", &"BubbleLabel", _box(CREAM, 22, 4, 8, Vector4(28, 10, 28, 12)))
	theme.set_color(&"font_color", &"BubbleLabel", INK)
	theme.set_constant(&"outline_size", &"BubbleLabel", 0)
	theme.set_type_variation(&"ChipLabel", &"Label")
	theme.set_stylebox(&"normal", &"ChipLabel", _box(Color(INK, 0.55), 999, 0, 0, Vector4(20, 6, 20, 6)))
	theme.set_color(&"font_color", &"ChipLabel", LAVENDER)
	theme.set_font_size(&"font_size", &"ChipLabel", 24)
	theme.set_constant(&"outline_size", &"ChipLabel", 0)


func _label_variation(type_name: StringName, size: int, outline: int, shadow: Vector2) -> void:
	theme.set_type_variation(type_name, &"Label")
	theme.set_font_size(&"font_size", type_name, size)
	theme.set_constant(&"outline_size", type_name, outline)
	theme.set_color(&"font_outline_color", type_name, INK)
	if shadow != Vector2.ZERO:
		theme.set_color(&"font_shadow_color", type_name, INK)
		theme.set_constant(&"shadow_offset_x", type_name, int(shadow.x))
		theme.set_constant(&"shadow_offset_y", type_name, int(shadow.y))
		theme.set_constant(&"shadow_outline_size", type_name, outline)


# --- Boutons -------------------------------------------------------------------------------

## Bouton « en relief » : contour encre et socle épais en bas ; enfoncé, le socle s'écrase.
func _button_styles(type_name: StringName, color: Color) -> void:
	theme.set_stylebox(&"normal", type_name, _box(color, 22, 4, 11, Vector4(30, 12, 30, 12)))
	theme.set_stylebox(&"hover", type_name, _box(color.lightened(0.18), 22, 4, 11, Vector4(30, 12, 30, 12)))
	var pressed := _box(color.darkened(0.12), 22, 4, 5, Vector4(30, 18, 30, 12))
	theme.set_stylebox(&"pressed", type_name, pressed)
	theme.set_stylebox(&"hover_pressed", type_name, pressed)


func _build_buttons() -> void:
	for type_name: StringName in [&"Button", &"OptionButton", &"MenuButton"]:
		_button_styles(type_name, VIOLET)
		theme.set_stylebox(&"disabled", type_name, _box(Color("#5a5378"), 22, 4, 11, Vector4(30, 12, 30, 12)))
		theme.set_stylebox(&"focus", type_name, _focus_box())
		theme.set_constant(&"outline_size", type_name, 8)
		theme.set_color(&"font_outline_color", type_name, INK)
		for color_name: StringName in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color", &"font_hover_pressed_color"]:
			theme.set_color(color_name, type_name, Color.WHITE)
		theme.set_color(&"font_disabled_color", type_name, Color(1, 1, 1, 0.45))
	theme.set_icon(&"arrow", &"OptionButton", _save_icon("arrow", _arrow_image(26, 18, Color.WHITE)))
	theme.set_constant(&"arrow_margin", &"OptionButton", 14)
	for type_name: StringName in BUTTON_COLORS:
		theme.set_type_variation(type_name, &"Button")
		_button_styles(type_name, BUTTON_COLORS[type_name])
	# Gros bouton (lancer la partie).
	theme.set_type_variation(&"ButtonBig", &"Button")
	_button_styles(&"ButtonBig", GREEN)
	theme.set_font_size(&"font_size", &"ButtonBig", 36)


# --- Panneaux ------------------------------------------------------------------------------

func _build_panels() -> void:
	var panel := _box(PANEL, 30, 5, 14, Vector4(34, 30, 34, 30))
	panel.shadow_color = Color(0, 0, 0, 0.3)
	panel.shadow_size = 18
	panel.shadow_offset = Vector2(0, 10)
	theme.set_stylebox(&"panel", &"PanelContainer", panel)
	theme.set_stylebox(&"panel", &"Panel", panel)
	theme.set_type_variation(&"CardPanel", &"PanelContainer")
	theme.set_stylebox(&"panel", &"CardPanel", _box(CARD, 22, 4, 8, Vector4(16, 12, 16, 12)))
	theme.set_type_variation(&"EmptySlot", &"PanelContainer")
	var empty := _box(Color(1, 1, 1, 0.05), 22, 4, 4, Vector4(16, 12, 16, 12))
	empty.border_color = Color(1, 1, 1, 0.16)
	theme.set_stylebox(&"panel", &"EmptySlot", empty)
	var tooltip := _box(CREAM, 14, 3, 5, Vector4(14, 8, 14, 8))
	theme.set_stylebox(&"panel", &"TooltipPanel", tooltip)
	theme.set_color(&"font_color", &"TooltipLabel", INK)


# --- Champs --------------------------------------------------------------------------------

func _build_inputs() -> void:
	var field := _box(CREAM, 16, 4, 7, Vector4(18, 10, 18, 10))
	theme.set_stylebox(&"normal", &"LineEdit", field)
	theme.set_stylebox(&"read_only", &"LineEdit", _box(CREAM.darkened(0.2), 16, 4, 7, Vector4(18, 10, 18, 10)))
	theme.set_stylebox(&"focus", &"LineEdit", _focus_box())
	theme.set_color(&"font_color", &"LineEdit", INK)
	theme.set_color(&"font_placeholder_color", &"LineEdit", Color(INK, 0.45))
	theme.set_color(&"caret_color", &"LineEdit", INK)
	theme.set_color(&"selection_color", &"LineEdit", Color(YELLOW, 0.7))
	theme.set_color(&"font_selected_color", &"LineEdit", INK)
	theme.set_color(&"clear_button_color", &"LineEdit", INK)
	theme.set_icon(&"updown", &"SpinBox", _save_icon("updown", _updown_image(24, 34, Color.WHITE)))


# --- Onglets et listes déroulantes ---------------------------------------------------------

func _build_tabs_and_popups() -> void:
	var selected := _box(ORANGE, 0, 4, 0, Vector4(24, 10, 24, 10))
	_top_corners(selected, 18)
	var unselected := _box(VIOLET, 0, 4, 0, Vector4(24, 10, 24, 10))
	_top_corners(unselected, 18)
	var hovered := unselected.duplicate() as StyleBoxFlat
	hovered.bg_color = VIOLET.lightened(0.18)
	theme.set_stylebox(&"tab_selected", &"TabContainer", selected)
	theme.set_stylebox(&"tab_unselected", &"TabContainer", unselected)
	theme.set_stylebox(&"tab_hovered", &"TabContainer", hovered)
	theme.set_stylebox(&"tab_focus", &"TabContainer", _focus_box())
	var tab_panel := _box(CARD, 20, 4, 8, Vector4(24, 20, 24, 20))
	tab_panel.corner_radius_top_left = 0
	theme.set_stylebox(&"panel", &"TabContainer", tab_panel)
	theme.set_constant(&"outline_size", &"TabContainer", 7)
	theme.set_constant(&"side_margin", &"TabContainer", 0)
	theme.set_color(&"font_outline_color", &"TabContainer", INK)
	theme.set_color(&"font_selected_color", &"TabContainer", Color.WHITE)
	theme.set_color(&"font_unselected_color", &"TabContainer", Color(1, 1, 1, 0.75))
	theme.set_color(&"font_hovered_color", &"TabContainer", Color.WHITE)

	theme.set_stylebox(&"panel", &"PopupMenu", _box(PANEL, 16, 4, 6, Vector4(8, 8, 8, 8)))
	theme.set_stylebox(&"hover", &"PopupMenu", _box(ORANGE, 12, 0, 0, Vector4(12, 4, 12, 4)))
	theme.set_constant(&"outline_size", &"PopupMenu", 6)
	theme.set_constant(&"v_separation", &"PopupMenu", 10)
	theme.set_color(&"font_outline_color", &"PopupMenu", INK)
	theme.set_color(&"font_color", &"PopupMenu", Color.WHITE)
	theme.set_color(&"font_hover_color", &"PopupMenu", Color.WHITE)
	theme.set_font_size(&"font_size", &"PopupMenu", 26)
	var dot := _save_icon("radio_on", _knob_image(22, YELLOW))
	theme.set_icon(&"radio_checked", &"PopupMenu", dot)
	theme.set_icon(&"checked", &"PopupMenu", dot)
	var empty_dot := _save_icon("radio_off", _ring_image(22))
	theme.set_icon(&"radio_unchecked", &"PopupMenu", empty_dot)
	theme.set_icon(&"unchecked", &"PopupMenu", empty_dot)


# --- Curseurs et barres de défilement ------------------------------------------------------

func _build_sliders_and_scrollbars() -> void:
	theme.set_stylebox(&"slider", &"HSlider", _box(INK, 10, 0, 0, Vector4(0, 9, 0, 9)))
	var area := _box(ORANGE, 10, 0, 0, Vector4(0, 9, 0, 9))
	theme.set_stylebox(&"grabber_area", &"HSlider", area)
	var area_hi := _box(ORANGE.lightened(0.15), 10, 0, 0, Vector4(0, 9, 0, 9))
	theme.set_stylebox(&"grabber_area_highlight", &"HSlider", area_hi)
	theme.set_icon(&"grabber", &"HSlider", _save_icon("grabber", _knob_image(40, YELLOW)))
	theme.set_icon(&"grabber_highlight", &"HSlider", _save_icon("grabber_hi", _knob_image(40, YELLOW.lightened(0.35))))
	for type_name: StringName in [&"VScrollBar", &"HScrollBar"]:
		theme.set_stylebox(&"scroll", type_name, _box(Color(INK, 0.6), 10, 0, 0, Vector4(5, 5, 5, 5)))
		theme.set_stylebox(&"grabber", type_name, _box(VIOLET.lightened(0.15), 10, 0, 0, Vector4(5, 5, 5, 5)))
		theme.set_stylebox(&"grabber_highlight", type_name, _box(YELLOW, 10, 0, 0, Vector4(5, 5, 5, 5)))
		theme.set_stylebox(&"grabber_pressed", type_name, _box(ORANGE, 10, 0, 0, Vector4(5, 5, 5, 5)))


func _build_toggles() -> void:
	var empty := StyleBoxEmpty.new()
	for type_name: StringName in [&"CheckButton", &"CheckBox"]:
		for style: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled"]:
			theme.set_stylebox(style, type_name, empty)
		theme.set_stylebox(&"focus", type_name, _focus_box())
		theme.set_constant(&"outline_size", type_name, 6)
		theme.set_color(&"font_outline_color", type_name, INK)
		for color_name: StringName in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color", &"font_hover_pressed_color"]:
			theme.set_color(color_name, type_name, Color.WHITE)
	var on := _save_icon("toggle_on", _toggle_image(true))
	var off := _save_icon("toggle_off", _toggle_image(false))
	theme.set_icon(&"checked", &"CheckButton", on)
	theme.set_icon(&"unchecked", &"CheckButton", off)
	theme.set_icon(&"checked_disabled", &"CheckButton", on)
	theme.set_icon(&"unchecked_disabled", &"CheckButton", off)
	theme.set_icon(&"checked_mirrored", &"CheckButton", on)
	theme.set_icon(&"unchecked_mirrored", &"CheckButton", off)


# --- Fabrique de styles --------------------------------------------------------------------

## Boîte arrondie avec contour encre ([param border]) et socle plus épais en bas ([param base]).
func _box(color: Color, radius: int, border: int, base: int, margins: Vector4) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(radius)
	box.corner_detail = 10
	if border > 0:
		box.border_color = INK
		box.set_border_width_all(border)
		box.border_width_bottom = maxi(base, border)
	box.content_margin_left = margins.x
	box.content_margin_top = margins.y
	box.content_margin_right = margins.z
	box.content_margin_bottom = margins.w
	box.anti_aliasing_size = 1.2
	return box


func _focus_box() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.draw_center = false
	box.border_color = YELLOW
	box.set_border_width_all(5)
	box.set_corner_radius_all(26)
	box.set_expand_margin_all(6)
	return box


func _top_corners(box: StyleBoxFlat, radius: int) -> void:
	box.corner_radius_top_left = radius
	box.corner_radius_top_right = radius
	box.corner_radius_bottom_left = 0
	box.corner_radius_bottom_right = 0
	box.border_width_bottom = 0


# --- Icônes (dessinées pixel par pixel, avec anticrénelage) --------------------------------

func _save_icon(_icon_name: String, image: Image) -> Texture2D:
	return ImageTexture.create_from_image(image)


## Mélange une forme définie par sa distance signée (négative à l'intérieur).
func _paint(image: Image, sdf: Callable, color: Color) -> void:
	for y in image.get_height():
		for x in image.get_width():
			var d: float = sdf.call(Vector2(x + 0.5, y + 0.5))
			var coverage := clampf(0.5 - d, 0.0, 1.0)
			if coverage <= 0.0:
				continue
			var under := image.get_pixel(x, y)
			var over := Color(color, color.a * coverage)
			var alpha := over.a + under.a * (1.0 - over.a)
			if alpha <= 0.0:
				continue
			var rgb := (Color(over.r, over.g, over.b) * over.a + Color(under.r, under.g, under.b) * under.a * (1.0 - over.a)) / alpha
			image.set_pixel(x, y, Color(rgb.r, rgb.g, rgb.b, alpha))


static func _rounded_rect(p: Vector2, center: Vector2, half: Vector2, radius: float) -> float:
	var q := (p - center).abs() - half + Vector2(radius, radius)
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - radius


func _blank(width: int, height: int) -> Image:
	var image := Image.create_empty(width, height, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	return image


func _toggle_image(on: bool) -> Image:
	var width := 92
	var height := 50
	var image := _blank(width, height)
	var center := Vector2(width, height) * 0.5
	var half := Vector2(width * 0.5 - 1.0, height * 0.5 - 1.0)
	_paint(image, func(p: Vector2) -> float: return _rounded_rect(p, center, half, half.y), INK)
	var fill := GREEN if on else Color("#6d6690")
	_paint(image, func(p: Vector2) -> float: return _rounded_rect(p, center, half - Vector2(4, 4), half.y - 4.0), fill)
	var knob_center := Vector2(width - height * 0.5 if on else height * 0.5, height * 0.5)
	_paint(image, func(p: Vector2) -> float: return p.distance_to(knob_center) - (height * 0.5 - 7.0), INK)
	_paint(image, func(p: Vector2) -> float: return p.distance_to(knob_center) - (height * 0.5 - 10.0), Color.WHITE)
	return image


func _knob_image(size: int, color: Color) -> Image:
	var image := _blank(size, size)
	var center := Vector2(size, size) * 0.5
	_paint(image, func(p: Vector2) -> float: return p.distance_to(center) - (size * 0.5 - 1.0), INK)
	_paint(image, func(p: Vector2) -> float: return p.distance_to(center) - (size * 0.5 - 5.0), color)
	return image


func _ring_image(size: int) -> Image:
	var image := _blank(size, size)
	var center := Vector2(size, size) * 0.5
	_paint(image, func(p: Vector2) -> float: return absf(p.distance_to(center) - (size * 0.5 - 4.0)) - 2.0, Color(1, 1, 1, 0.6))
	return image


## Triangle pointe en bas, aux coins arrondis.
func _arrow_image(width: int, height: int, color: Color) -> Image:
	var image := _blank(width, height)
	var a := Vector2(3, 3)
	var b := Vector2(width - 3, 3)
	var c := Vector2(width * 0.5, height - 3)
	_paint(image, func(p: Vector2) -> float: return _triangle(p, a, b, c) - 1.5, color)
	return image


func _updown_image(width: int, height: int, color: Color) -> Image:
	var image := _blank(width, height)
	var mid := height * 0.5
	var up := [Vector2(width * 0.5, 2), Vector2(width - 3, mid - 3), Vector2(3, mid - 3)]
	var down := [Vector2(3, mid + 3), Vector2(width - 3, mid + 3), Vector2(width * 0.5, height - 2)]
	_paint(image, func(p: Vector2) -> float: return _triangle(p, up[0], up[1], up[2]) - 1.0, color)
	_paint(image, func(p: Vector2) -> float: return _triangle(p, down[0], down[1], down[2]) - 1.0, color)
	return image


## Distance signée à un triangle (Inigo Quilez).
static func _triangle(p: Vector2, p0: Vector2, p1: Vector2, p2: Vector2) -> float:
	var e0 := p1 - p0
	var e1 := p2 - p1
	var e2 := p0 - p2
	var v0 := p - p0
	var v1 := p - p1
	var v2 := p - p2
	var pq0 := v0 - e0 * clampf(v0.dot(e0) / e0.dot(e0), 0.0, 1.0)
	var pq1 := v1 - e1 * clampf(v1.dot(e1) / e1.dot(e1), 0.0, 1.0)
	var pq2 := v2 - e2 * clampf(v2.dot(e2) / e2.dot(e2), 0.0, 1.0)
	var s := signf(e0.x * e2.y - e0.y * e2.x)
	var d0 := Vector2(pq0.dot(pq0), s * (v0.x * e0.y - v0.y * e0.x))
	var d1 := Vector2(pq1.dot(pq1), s * (v1.x * e1.y - v1.y * e1.x))
	var d2 := Vector2(pq2.dot(pq2), s * (v2.x * e2.y - v2.y * e2.x))
	var d := Vector2(minf(minf(d0.x, d1.x), d2.x), minf(minf(d0.y, d1.y), d2.y))
	return -sqrt(d.x) * signf(d.y)
