class_name PlayerAvatar
extends Panel
## Avatar d'un joueur : image Steam si disponible, sinon initiale sur fond coloré.
## Pastille arrondie avec contour encre (l'image est découpée à la forme de la pastille).

const INK := Color("#1d1238")

var _peer_steam_id: int = 0
var _style := StyleBoxFlat.new()
var _initial: Label
var _texture: TextureRect


func _init(avatar_size: float = 72.0) -> void:
	custom_minimum_size = Vector2(avatar_size, avatar_size)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	_style.set_corner_radius_all(int(avatar_size * 0.3))
	_style.border_color = INK
	_style.set_border_width_all(4)
	_style.corner_detail = 10
	add_theme_stylebox_override(&"panel", _style)
	_initial = Label.new()
	_initial.set_anchors_preset(Control.PRESET_FULL_RECT)
	_initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_initial.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_initial.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_initial.add_theme_font_size_override(&"font_size", int(avatar_size * 0.55))
	_initial.add_theme_constant_override(&"outline_size", int(avatar_size * 0.12))
	add_child(_initial)
	_texture = TextureRect.new()
	_texture.set_anchors_preset(Control.PRESET_FULL_RECT)
	_texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_texture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	add_child(_texture)
	# Contour par-dessus l'image Steam.
	var ring := Panel.new()
	ring.set_anchors_preset(Control.PRESET_FULL_RECT)
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ring_style := _style.duplicate() as StyleBoxFlat
	ring_style.draw_center = false
	ring.add_theme_stylebox_override(&"panel", ring_style)
	add_child(ring)


func _ready() -> void:
	SteamService.avatar_loaded.connect(_on_avatar_loaded)


func set_player(info: PlayerInfo) -> void:
	_peer_steam_id = info.steam_id
	_style.bg_color = info.color
	_initial.text = info.display_name.left(1).to_upper()
	_texture.texture = SteamService.get_avatar(info.steam_id) if info.steam_id != 0 else null


func _on_avatar_loaded(steam_id: int, texture: Texture2D) -> void:
	if steam_id == _peer_steam_id and steam_id != 0:
		_texture.texture = texture
