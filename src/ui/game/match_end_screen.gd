class_name MatchEndScreen
extends Control
## Interface de fin de partie, superposée au podium 3D : bandeau du gagnant, distinctions
## humoristiques, boutons « Revanche » / « Retour au salon » (hôte) et compte à rebours avant
## le retour automatique au salon.

const AWARD_COLORS: Array[Color] = [
	Color(1.0, 0.78, 0.22), Color(0.95, 0.35, 0.6), Color(0.3, 0.75, 0.98), Color(0.45, 0.85, 0.45),
]

var _ribbon: Label
var _awards_row: HBoxContainer
var _buttons: HBoxContainer
var _rematch: Button
var _back: Button
var _waiting: Label
var _countdown: Label
var _remaining: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var layout := VBoxContainer.new()
	layout.set_anchors_preset(Control.PRESET_FULL_RECT)
	layout.offset_top = 128.0
	layout.offset_bottom = -32.0
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_theme_constant_override(&"separation", 14)
	add_child(layout)

	_ribbon = Label.new()
	_ribbon.theme_type_variation = &"RibbonLabel"
	_ribbon.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_ribbon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_ribbon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layout.add_child(_ribbon)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(spacer)

	_awards_row = HBoxContainer.new()
	_awards_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_awards_row.add_theme_constant_override(&"separation", 16)
	_awards_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(_awards_row)

	_buttons = HBoxContainer.new()
	_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_buttons.add_theme_constant_override(&"separation", 24)
	layout.add_child(_buttons)
	_rematch = Button.new()
	_rematch.text = "GAME_REMATCH"
	_rematch.theme_type_variation = &"ButtonGreen"
	_rematch.custom_minimum_size = Vector2(300, 0)
	_rematch.pressed.connect(_on_rematch_pressed)
	_buttons.add_child(_rematch)
	_back = Button.new()
	_back.text = "GAME_BACK_TO_LOBBY"
	_back.theme_type_variation = &"ButtonCyan"
	_back.custom_minimum_size = Vector2(300, 0)
	_back.pressed.connect(_on_back_pressed)
	_buttons.add_child(_back)
	_waiting = Label.new()
	_waiting.text = "GAME_WAITING_HOST"
	_waiting.theme_type_variation = &"HintLabel"
	_waiting.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layout.add_child(_waiting)

	_countdown = Label.new()
	_countdown.theme_type_variation = &"HintLabel"
	_countdown.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_countdown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown.add_theme_font_size_override(&"font_size", 18)
	_countdown.modulate = Color(1.0, 1.0, 1.0, 0.7)
	layout.add_child(_countdown)
	UiJuice.attach(self)
	hide()


func _process(delta: float) -> void:
	if not visible:
		return
	_remaining = maxf(0.0, _remaining - delta)
	_countdown.text = tr(&"GAME_AUTO_RETURN") % ceili(_remaining)


## Affiche l'écran ; [param awards] vient de [method MatchAwards.compute].
func open(winner: PlayerInfo, awards: Array[Dictionary]) -> void:
	_ribbon.text = tr(&"GAME_MATCH_WINNER") % (winner.display_name if winner else "?")
	_remaining = MatchManager.MATCH_END_DURATION
	for child in _awards_row.get_children():
		child.queue_free()
	var cards: Array = []
	for i in awards.size():
		var card := _award_card(awards[i], AWARD_COLORS[i % AWARD_COLORS.size()])
		if card:
			_awards_row.add_child(card)
			cards.append(card)
	var is_host := Network.is_host()
	_buttons.visible = is_host
	_waiting.visible = not is_host
	_rematch.disabled = false
	_back.disabled = false
	_awards_row.modulate.a = 0.0
	_buttons.modulate.a = 0.0
	show()
	# Bandeau qui tombe, puis distinctions et boutons une fois le gagnant révélé.
	_ribbon.pivot_offset = _ribbon.size * 0.5
	_ribbon.scale = Vector2.ZERO
	var tween := create_tween()
	tween.tween_interval(2.6)
	tween.tween_property(_ribbon, ^"scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_interval(0.4)
	tween.tween_callback(func() -> void:
		_awards_row.modulate.a = 1.0
		UiJuice.cascade(cards, 0.15))
	tween.tween_interval(0.3 + cards.size() * 0.15)
	tween.tween_property(_buttons, ^"modulate:a", 1.0, 0.3)
	tween.tween_callback(func() -> void:
		if is_host:
			_rematch.grab_focus())


func _award_card(award: Dictionary, accent: Color) -> Control:
	var info := Network.get_player(award.peer_id)
	if info == null:
		return null
	var card := PanelContainer.new()
	card.theme_type_variation = &"CardPanel"
	card.custom_minimum_size = Vector2(300, 0)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 12)
	card.add_child(row)
	var avatar := PlayerAvatar.new(64.0)
	avatar.set_player(info)
	avatar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(avatar)
	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.add_theme_constant_override(&"separation", 2)
	row.add_child(texts)
	var title := Label.new()
	title.text = award.title
	title.theme_type_variation = &"HeaderSmall"
	title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	title.add_theme_color_override(&"font_color", accent)
	texts.add_child(title)
	var name_label := Label.new()
	name_label.text = info.display_name
	name_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	name_label.add_theme_font_size_override(&"font_size", 18)
	name_label.add_theme_color_override(&"font_color", info.color.lightened(0.35))
	texts.add_child(name_label)
	var text := Label.new()
	text.text = award.text
	text.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size = Vector2(200, 0)
	text.add_theme_font_size_override(&"font_size", 16)
	text.modulate = Color(1.0, 1.0, 1.0, 0.8)
	texts.add_child(text)
	return card


func _on_rematch_pressed() -> void:
	_rematch.disabled = true
	_back.disabled = true
	MatchManager.server_rematch()


func _on_back_pressed() -> void:
	_rematch.disabled = true
	_back.disabled = true
	MatchManager.server_return_to_lobby()
