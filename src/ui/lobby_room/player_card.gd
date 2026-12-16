class_name PlayerCard
extends PanelContainer
## Carte d'un joueur dans le salon : avatar, pseudo, pastille de statut (hôte / prêt / bot).
## La carte prend la couleur du joueur. L'hôte peut retirer un bot avec le bouton dédié.

signal remove_bot_requested(peer_id: int)
signal character_change_requested(peer_id: int, step: int)

const HEIGHT: float = 96.0
const INK := Color("#1d1238")
const PANEL := Color("#2c1d63")

var _peer_id: int = 0
var _style := StyleBoxFlat.new()
var _avatar: PlayerAvatar
var _name_label: Label
var _status_label: Label
var _status_style := StyleBoxFlat.new()
var _remove_button: Button
var _portrait: HeroPortrait
var _hero_label: Label
var _hero_style := StyleBoxFlat.new()
var _previous_button: Button
var _next_button: Button


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(0, HEIGHT)
	_style.set_corner_radius_all(22)
	_style.corner_detail = 10
	_style.border_color = INK
	_style.set_border_width_all(4)
	_style.border_width_bottom = 9
	_style.content_margin_left = 14
	_style.content_margin_right = 16
	_style.content_margin_top = 10
	_style.content_margin_bottom = 10
	add_theme_stylebox_override(&"panel", _style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 16)
	add_child(row)
	_avatar = PlayerAvatar.new(66.0)
	_avatar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_avatar)
	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	texts.add_theme_constant_override(&"separation", 4)
	row.add_child(texts)
	_name_label = Label.new()
	_name_label.theme_type_variation = &"HeaderSmall"
	_name_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	texts.add_child(_name_label)
	# Pastille de statut.
	_status_label = Label.new()
	_status_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_status_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_status_label.add_theme_font_size_override(&"font_size", 20)
	_status_label.add_theme_constant_override(&"outline_size", 0)
	_status_style.set_corner_radius_all(999)
	_status_style.border_color = INK
	_status_style.set_border_width_all(3)
	_status_style.content_margin_left = 14
	_status_style.content_margin_right = 14
	_status_style.content_margin_top = 2
	_status_style.content_margin_bottom = 3
	_status_label.add_theme_stylebox_override(&"normal", _status_style)
	var chips := HBoxContainer.new()
	chips.add_theme_constant_override(&"separation", 8)
	texts.add_child(chips)
	chips.add_child(_status_label)
	# Pastille du héros choisi.
	_hero_label = Label.new()
	_hero_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_hero_label.add_theme_font_size_override(&"font_size", 20)
	_hero_label.add_theme_constant_override(&"outline_size", 0)
	_hero_label.add_theme_color_override(&"font_color", INK)
	_hero_style = _status_style.duplicate()
	_hero_label.add_theme_stylebox_override(&"normal", _hero_style)
	chips.add_child(_hero_label)
	# Portrait du héros entre deux flèches (joueur local, ou bots pour l'hôte).
	_previous_button = _make_arrow("<", -1)
	row.add_child(_previous_button)
	_portrait = HeroPortrait.new(Vector2(80, 80))
	_portrait.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_portrait)
	_next_button = _make_arrow(">", 1)
	row.add_child(_next_button)
	_remove_button = Button.new()
	_remove_button.text = "ROOM_REMOVE_BOT"
	_remove_button.theme_type_variation = &"ButtonRed"
	_remove_button.add_theme_font_size_override(&"font_size", 22)
	_remove_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_remove_button.pressed.connect(func() -> void: remove_bot_requested.emit(_peer_id))
	row.add_child(_remove_button)


func set_player(info: PlayerInfo, is_local: bool, can_remove: bool) -> void:
	_peer_id = info.peer_id
	_avatar.set_player(info)
	_portrait.set_player(info)
	_hero_label.text = tr(CharacterModel.hero_key(info.character))
	_hero_style.bg_color = info.color.lightened(0.35)
	var can_pick := is_local or (info.is_bot and can_remove)
	_previous_button.visible = can_pick
	_next_button.visible = can_pick
	# Teinte du joueur, assombrie pour garder le texte lisible.
	_style.bg_color = info.color.lerp(PANEL, 0.5)
	if is_local:
		_style.border_color = Color("#ffd23f")
	_name_label.text = info.display_name + (" " + tr(&"ROOM_YOU") if is_local else "")
	_remove_button.visible = info.is_bot and can_remove
	if info.is_bot:
		_set_status(tr(&"ROOM_STATUS_BOT") % tr(PlayerInfo.DIFFICULTY_KEYS[info.bot_difficulty]), Color("#1fb2e0"), Color.WHITE)
	elif info.is_host:
		_set_status(tr(&"ROOM_STATUS_HOST"), Color("#ffd23f"), INK)
	elif info.is_ready:
		_set_status(tr(&"ROOM_STATUS_READY"), Color("#2fc56b"), Color.WHITE)
	else:
		_set_status(tr(&"ROOM_STATUS_NOT_READY"), Color("#6d6690"), Color(1, 1, 1, 0.85))


## Rend le focus à une flèche après la reconstruction de la liste (manette / clavier).
func focus_arrow(step: int) -> void:
	var button := _next_button if step > 0 else _previous_button
	if button.visible:
		button.grab_focus()


func celebrate_hero() -> void:
	_portrait.celebrate()


func _make_arrow(text: String, step: int) -> Button:
	var button := Button.new()
	button.text = text
	button.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	button.custom_minimum_size = Vector2(44, 52)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_size_override(&"font_size", 26)
	button.tooltip_text = "ROOM_CHANGE_HERO"
	button.pressed.connect(func() -> void: character_change_requested.emit(_peer_id, step))
	return button


func _set_status(text: String, background: Color, font: Color) -> void:
	_status_label.text = text
	_status_style.bg_color = background
	_status_label.add_theme_color_override(&"font_color", font)
