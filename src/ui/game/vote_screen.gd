class_name VoteScreen
extends Control
## Écran de vote du prochain mini-jeu : une carte par proposition, les avatars des joueurs
## qui ont voté pour elle, et un compte à rebours. ←/→ (ou la souris) pour choisir,
## Espace / A (ou un clic) pour voter ; on peut changer d'avis tant que le vote est ouvert.
## À la clôture, la carte gagnante est mise en avant (roulette entre les ex æquo).

const BACKGROUND_SHADER: Shader = preload("res://src/ui/common/menu_background.gdshader")
const CARD_COLORS: Array[Color] = [Color("#ff8a3d"), Color("#3dbbff"), Color("#c45cff"), Color("#44d17a")]
const CARD_WIDTH: float = 430.0
const AVATAR_SIZE: float = 46.0

var _round_label: Label
var _cards_row: HBoxContainer
var _cards: Array[PanelContainer] = []
var _voter_rows: Array[HFlowContainer] = []
var _count_labels: Array[Label] = []
var _mine_labels: Array[Label] = []
var _timer_bar: ProgressBar
var _timer_label: Label
var _hint: Label
var _selected: int = 0
var _revealing: bool = false
var _total_time: float = 1.0
var _tick_sound: AudioStreamPlayer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var background := ColorRect.new()
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var material := ShaderMaterial.new()
	material.shader = BACKGROUND_SHADER
	material.set_shader_parameter(&"center", Vector2(0.5, 0.42))
	background.material = material
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)

	var layout := VBoxContainer.new()
	layout.set_anchors_preset(Control.PRESET_FULL_RECT)
	layout.offset_top = 132.0
	layout.offset_bottom = -36.0
	layout.add_theme_constant_override(&"separation", 18)
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(layout)

	_round_label = Label.new()
	_round_label.theme_type_variation = &"HintLabel"
	_round_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_round_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layout.add_child(_round_label)
	var title := Label.new()
	title.text = "GAME_VOTE_TITLE"
	title.theme_type_variation = &"RibbonLabel"
	title.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	layout.add_child(title)

	_cards_row = HBoxContainer.new()
	_cards_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_cards_row.size_flags_vertical = Control.SIZE_EXPAND | Control.SIZE_SHRINK_CENTER
	_cards_row.add_theme_constant_override(&"separation", 28)
	_cards_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(_cards_row)

	var timer_row := HBoxContainer.new()
	timer_row.alignment = BoxContainer.ALIGNMENT_CENTER
	timer_row.add_theme_constant_override(&"separation", 14)
	timer_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(timer_row)
	_timer_bar = ProgressBar.new()
	_timer_bar.custom_minimum_size = Vector2(520, 22)
	_timer_bar.show_percentage = false
	_timer_bar.max_value = 1.0
	_timer_bar.step = 0.0
	_timer_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("#ffd23f")
	fill.set_corner_radius_all(11)
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.11, 0.07, 0.24, 0.85)
	back.border_color = Color("#1d1238")
	back.set_border_width_all(3)
	back.set_corner_radius_all(11)
	_timer_bar.add_theme_stylebox_override(&"fill", fill)
	_timer_bar.add_theme_stylebox_override(&"background", back)
	timer_row.add_child(_timer_bar)
	_timer_label = Label.new()
	_timer_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_timer_label.theme_type_variation = &"HeaderSmall"
	_timer_label.custom_minimum_size = Vector2(48, 0)
	timer_row.add_child(_timer_label)

	_hint = Label.new()
	_hint.text = "GAME_VOTE_HINT"
	_hint.theme_type_variation = &"BubbleLabel"
	_hint.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	layout.add_child(_hint)

	_tick_sound = AudioStreamPlayer.new()
	_tick_sound.stream = preload("res://assets/audio/sfx/jump.ogg")
	_tick_sound.bus = &"SFX"
	add_child(_tick_sound)

	MatchManager.votes_changed.connect(_refresh_votes)
	MatchManager.vote_closed.connect(_on_vote_closed)
	hide()


## Ouvre l'écran pour les propositions [param candidates].
func open(candidates: Array[MinigameDefinition], total_time: float) -> void:
	_revealing = false
	_total_time = maxf(total_time, 0.1)
	_round_label.text = tr(&"GAME_ROUND") % (MatchManager.round_number + 1)
	for card in _cards:
		card.queue_free()
	_cards.clear()
	_voter_rows.clear()
	_count_labels.clear()
	_mine_labels.clear()
	for i in candidates.size():
		var card := _make_card(i, candidates[i])
		_cards_row.add_child(card)
		_cards.append(card)
	_selected = clampi(_selected, 0, maxi(candidates.size() - 1, 0))
	_hint.show()
	_timer_bar.get_parent().show()
	show()
	_refresh_votes()
	UiJuice.cascade(_cards, 0.12)
	await get_tree().process_frame
	_update_highlight()


func close() -> void:
	hide()


func _process(_delta: float) -> void:
	if not visible:
		return
	var remaining := maxf(MatchManager.vote_deadline_msec - Time.get_ticks_msec(), 0) / 1000.0
	_timer_bar.value = remaining / _total_time if not _revealing else 0.0
	_timer_label.text = str(ceili(remaining)) if not _revealing else ""


func _unhandled_input(event: InputEvent) -> void:
	if not visible or _revealing or _cards.is_empty():
		return
	if event.is_action_pressed(&"move_left") or event.is_action_pressed(&"ui_left"):
		_select(_selected - 1)
	elif event.is_action_pressed(&"move_right") or event.is_action_pressed(&"ui_right"):
		_select(_selected + 1)
	elif event.is_action_pressed(&"action_primary") or event.is_action_pressed(&"ui_accept"):
		MatchManager.cast_vote(_selected)
	else:
		return
	get_viewport().set_input_as_handled()


func _select(index: int) -> void:
	var clamped := wrapi(index, 0, _cards.size())
	if clamped == _selected:
		return
	_selected = clamped
	_tick_sound.pitch_scale = 1.6
	_tick_sound.volume_db = -10.0
	_tick_sound.play()
	_update_highlight()


func _make_card(index: int, definition: MinigameDefinition) -> PanelContainer:
	var accent := CARD_COLORS[index % CARD_COLORS.size()]
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(CARD_WIDTH, 0)
	card.size_flags_vertical = Control.SIZE_FILL
	card.add_theme_stylebox_override(&"panel", _card_style(accent, false))
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.mouse_entered.connect(func() -> void:
		if not _revealing:
			_select(index))
	card.gui_input.connect(func(event: InputEvent) -> void:
		var click := event as InputEventMouseButton
		if click and click.pressed and click.button_index == MOUSE_BUTTON_LEFT and not _revealing:
			_select(index)
			MatchManager.cast_vote(index))
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 10)
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(box)

	var top := HBoxContainer.new()
	top.add_theme_constant_override(&"separation", 12)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(top)
	var badge := Label.new()
	badge.text = str(index + 1)
	badge.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.custom_minimum_size = Vector2(52, 52)
	badge.add_theme_font_size_override(&"font_size", 30)
	var badge_box := StyleBoxFlat.new()
	badge_box.bg_color = accent
	badge_box.border_color = Color("#1d1238")
	badge_box.set_border_width_all(4)
	badge_box.set_corner_radius_all(26)
	badge.add_theme_stylebox_override(&"normal", badge_box)
	top.add_child(badge)
	var title := Label.new()
	title.text = definition.title_key
	title.theme_type_variation = &"HeaderSmall"
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_color_override(&"font_color", accent.lightened(0.45))
	top.add_child(title)

	var description := Label.new()
	description.text = definition.description_key
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.custom_minimum_size = Vector2(CARD_WIDTH - 48.0, 0)
	description.add_theme_font_size_override(&"font_size", 17)
	description.modulate = Color(1.0, 1.0, 1.0, 0.88)
	box.add_child(description)

	var push_down := Control.new()
	push_down.size_flags_vertical = Control.SIZE_EXPAND_FILL
	push_down.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(push_down)
	var separator := ColorRect.new()
	separator.custom_minimum_size = Vector2(0, 3)
	separator.color = accent.darkened(0.2)
	separator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(separator)

	var votes_row := HBoxContainer.new()
	votes_row.add_theme_constant_override(&"separation", 10)
	votes_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(votes_row)
	var voters := HFlowContainer.new()
	voters.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	voters.custom_minimum_size = Vector2(0, AVATAR_SIZE)
	voters.add_theme_constant_override(&"h_separation", 6)
	voters.add_theme_constant_override(&"v_separation", 6)
	voters.mouse_filter = Control.MOUSE_FILTER_IGNORE
	votes_row.add_child(voters)
	var count := Label.new()
	count.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	count.theme_type_variation = &"HeaderSmall"
	count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	votes_row.add_child(count)
	var mine := Label.new()
	mine.text = "GAME_VOTE_MINE"
	mine.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mine.add_theme_font_size_override(&"font_size", 18)
	mine.add_theme_color_override(&"font_color", Color("#ffd23f"))
	mine.modulate.a = 0.0
	box.add_child(mine)

	_voter_rows.append(voters)
	_count_labels.append(count)
	_mine_labels.append(mine)
	return card


func _card_style(accent: Color, highlighted: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = accent.darkened(0.62).lerp(Color("#2c1d63"), 0.35)
	style.border_color = Color.WHITE if highlighted else accent.darkened(0.15)
	style.set_border_width_all(6 if highlighted else 4)
	style.border_width_bottom = 12 if highlighted else 10
	style.set_corner_radius_all(26)
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 20
	style.content_margin_bottom = 20
	if highlighted:
		style.shadow_color = Color(accent, 0.55)
		style.shadow_size = 18
	return style


func _update_highlight() -> void:
	for i in _cards.size():
		var on := i == _selected
		var accent := CARD_COLORS[i % CARD_COLORS.size()]
		_cards[i].add_theme_stylebox_override(&"panel", _card_style(accent, on))
		_cards[i].pivot_offset = _cards[i].size * 0.5
		create_tween().tween_property(_cards[i], ^"scale", Vector2.ONE * (1.05 if on else 1.0), 0.15) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _refresh_votes() -> void:
	if _cards.is_empty():
		return
	var my_id := multiplayer.get_unique_id()
	for i in _cards.size():
		for child in _voter_rows[i].get_children():
			child.queue_free()
		var count := 0
		for info in Network.get_players_sorted():
			if MatchManager.votes.get(info.peer_id, -1) == i:
				var avatar := PlayerAvatar.new(AVATAR_SIZE)
				avatar.set_player(info)
				_voter_rows[i].add_child(avatar)
				count += 1
		_count_labels[i].text = "×%d" % count if count > 0 else ""
		var mine: bool = MatchManager.votes.get(my_id, -1) == i
		create_tween().tween_property(_mine_labels[i], ^"modulate:a", 1.0 if mine else 0.0, 0.15)
	_tick_sound.pitch_scale = 1.1
	_tick_sound.volume_db = -6.0
	_tick_sound.play()


## Clôture : roulette entre les ex æquo (s'il y en a), puis mise en avant du gagnant.
func _on_vote_closed(winner_index: int, tied: Array) -> void:
	if not visible or winner_index >= _cards.size():
		return
	_revealing = true
	_hint.hide()
	_timer_bar.get_parent().hide()
	if tied.size() > 1:
		# La surbrillance tourne entre les ex æquo en ralentissant, puis s'arrête sur le gagnant.
		var steps := 9 + (tied.find(winner_index) - (9 % tied.size()) + tied.size()) % tied.size()
		var delay := 0.08
		for step in steps + 1:
			_selected = tied[step % tied.size()]
			_update_highlight()
			_tick_sound.pitch_scale = 1.3 + 0.03 * step
			_tick_sound.volume_db = -8.0
			_tick_sound.play()
			await get_tree().create_timer(delay).timeout
			delay *= 1.16
			if not visible:
				return
	_selected = winner_index
	_update_highlight()
	for i in _cards.size():
		if i != winner_index:
			create_tween().tween_property(_cards[i], ^"modulate", Color(0.6, 0.6, 0.7, 0.45), 0.25)
	var card := _cards[winner_index]
	var pop := create_tween()
	pop.tween_property(card, ^"scale", Vector2.ONE * 1.16, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pop.tween_property(card, ^"scale", Vector2.ONE * 1.1, 0.25)
	_tick_sound.pitch_scale = 1.9
	_tick_sound.volume_db = 0.0
	_tick_sound.play()
