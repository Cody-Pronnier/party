class_name WardrobePanel
extends Control
## Garde-robe : choisir son chapeau, sa traînée et sa monture de joute ([Cosmetics]).
##
## Panneau plein écran construit en code, ouvert depuis le menu principal ou le salon
## ([method open_in]). Un aperçu 3D montre le héros du joueur : il tourne sur son socle
## (chapeaux), court en rond (traînées) ou chevauche sa monture (montures). Les objets
## verrouillés indiquent le succès Steam qui les débloque. Le choix est appliqué tout de
## suite ([method Network.set_local_cosmetic]) : retenu dans les paramètres, et envoyé à
## l'hôte si l'on est dans un salon.

signal closed

const INK := Color("#1d1238")
const TAB_KEYS: Array[StringName] = [&"WARDROBE_TAB_HATS", &"WARDROBE_TAB_TRAILS", &"WARDROBE_TAB_MOUNTS"]
const ITEM_SIZE := Vector2(282, 92)

var _kind: Cosmetics.Kind = Cosmetics.Kind.HAT
var _tabs: Array[Button] = []
var _grid: GridContainer
var _info_title: Label
var _info_text: Label
var _preview: WardrobePreview
var _close_button: Button


## Ouvre la garde-robe par-dessus [param parent] ; [param on_closed] est appelé à la fermeture.
static func open_in(parent: Node, on_closed: Callable = Callable()) -> WardrobePanel:
	var panel := WardrobePanel.new()
	parent.add_child(panel)
	if on_closed.is_valid():
		panel.closed.connect(on_closed)
	return panel


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.05, 0.02, 0.12, 0.7)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var card := PanelContainer.new()
	card.theme_type_variation = &"CardPanel"
	card.custom_minimum_size = Vector2(1460, 800)
	center.add_child(card)
	var main := VBoxContainer.new()
	main.add_theme_constant_override(&"separation", 16)
	card.add_child(main)

	# En-tête : titre et bouton de fermeture.
	var header := HBoxContainer.new()
	main.add_child(header)
	var title := Label.new()
	title.text = "WARDROBE_TITLE"
	title.theme_type_variation = &"HeaderLarge"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	_close_button = Button.new()
	_close_button.text = "WARDROBE_CLOSE"
	_close_button.theme_type_variation = &"ButtonRed"
	_close_button.pressed.connect(close)
	header.add_child(_close_button)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override(&"separation", 24)
	main.add_child(body)
	_preview = WardrobePreview.new()
	_preview.custom_minimum_size = Vector2(520, 660)
	body.add_child(_preview)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override(&"separation", 14)
	body.add_child(right)
	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override(&"separation", 10)
	right.add_child(tab_row)
	for index in TAB_KEYS.size():
		var tab := Button.new()
		tab.text = TAB_KEYS[index]
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.pressed.connect(_select_tab.bind(index))
		tab_row.add_child(tab)
		_tabs.append(tab)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.add_theme_constant_override(&"h_separation", 12)
	_grid.add_theme_constant_override(&"v_separation", 12)
	scroll.add_child(_grid)

	# Encadré d'information sur l'objet survolé.
	var info := PanelContainer.new()
	var info_style := StyleBoxFlat.new()
	info_style.bg_color = Color(0.1, 0.06, 0.22, 0.85)
	info_style.set_corner_radius_all(16)
	info_style.set_content_margin_all(14)
	info.add_theme_stylebox_override(&"panel", info_style)
	info.custom_minimum_size = Vector2(0, 104)
	right.add_child(info)
	var info_box := VBoxContainer.new()
	info.add_child(info_box)
	_info_title = Label.new()
	_info_title.theme_type_variation = &"HeaderSmall"
	_info_title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	info_box.add_child(_info_title)
	_info_text = Label.new()
	_info_text.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_info_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_text.add_theme_font_size_override(&"font_size", 19)
	info_box.add_child(_info_text)

	_select_tab(Cosmetics.Kind.HAT)
	card.pivot_offset = card.custom_minimum_size * 0.5
	card.scale = Vector2(0.9, 0.9)
	modulate.a = 0.0
	var tween := create_tween().set_parallel()
	tween.tween_property(self, ^"modulate:a", 1.0, 0.18)
	tween.tween_property(card, ^"scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		close()
	elif event.is_action_pressed(&"ui_page_up") or event.is_action_pressed(&"ui_page_down"):
		get_viewport().set_input_as_handled()
		var step := -1 if event.is_action_pressed(&"ui_page_up") else 1
		_select_tab(posmod(_kind + step, TAB_KEYS.size()))


func close() -> void:
	closed.emit()
	queue_free()


func _select_tab(index: int) -> void:
	_kind = index as Cosmetics.Kind
	for i in _tabs.size():
		_tabs[i].theme_type_variation = &"ButtonOrange" if i == index else &""
	_preview.show_kind(_kind)
	_rebuild_items()


func _current(kind: Cosmetics.Kind) -> int:
	var key: StringName = [&"hat", &"trail", &"mount"][kind]
	return Achievements.owned_or_default(kind, Settings.get_value(&"general", key))


func _rebuild_items(focus_index: int = -1) -> void:
	for child in _grid.get_children():
		_grid.remove_child(child)
		child.queue_free()
	var equipped := _current(_kind)
	var to_focus: Button
	for index in Cosmetics.count(_kind):
		var button := _make_item(index, index == equipped)
		_grid.add_child(button)
		if index == (focus_index if focus_index >= 0 else equipped):
			to_focus = button
	_show_info(equipped)
	if to_focus:
		to_focus.grab_focus.call_deferred()


func _make_item(index: int, is_equipped: bool) -> Button:
	var owned := Achievements.owns(_kind, index)
	var button := Button.new()
	button.custom_minimum_size = ITEM_SIZE
	button.theme_type_variation = &"ButtonGreen" if is_equipped else &""
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_theme_constant_override(&"separation", 0)
	button.add_child(box)
	var name_label := Label.new()
	name_label.text = Cosmetics.name_key(_kind, index)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.add_theme_font_size_override(&"font_size", 22)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(name_label)
	var state := Label.new()
	state.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	state.add_theme_font_size_override(&"font_size", 15)
	state.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if is_equipped:
		state.text = "WARDROBE_EQUIPPED"
	elif not owned:
		state.text = "WARDROBE_LOCKED"
		state.add_theme_color_override(&"font_color", Color(1.0, 0.75, 0.4))
		name_label.modulate = Color(1.0, 1.0, 1.0, 0.55)
	box.add_child(state)
	if not owned:
		button.self_modulate = Color(0.6, 0.6, 0.7)
	button.pressed.connect(_on_item_pressed.bind(index))
	button.focus_entered.connect(_on_item_hovered.bind(index))
	button.mouse_entered.connect(_on_item_hovered.bind(index))
	button.mouse_exited.connect(func() -> void: _on_item_hovered(_current(_kind)))
	return button


func _on_item_hovered(index: int) -> void:
	_show_info(index)
	# Essayage : l'aperçu montre aussi les objets verrouillés.
	_preview.try_on(_kind, index)


func _on_item_pressed(index: int) -> void:
	if not Achievements.owns(_kind, index):
		_show_info(index)
		var tween := create_tween()
		_info_text.pivot_offset = _info_text.size * 0.5
		tween.tween_property(_info_text, ^"rotation", 0.03, 0.05)
		tween.tween_property(_info_text, ^"rotation", -0.03, 0.08)
		tween.tween_property(_info_text, ^"rotation", 0.0, 0.05)
		return
	Network.set_local_cosmetic(_kind, index)
	_preview.refresh()
	_rebuild_items(index)


func _show_info(index: int) -> void:
	_info_title.text = tr(Cosmetics.name_key(_kind, index))
	var achievement := Cosmetics.unlock_of(_kind, index)
	if achievement == &"":
		_info_text.text = tr(&"WARDROBE_FREE")
		_info_text.modulate = Color(1.0, 1.0, 1.0, 0.8)
	elif achievement in Achievements.SECRET and not Achievements.is_unlocked(achievement):
		_info_text.text = tr(&"WARDROBE_SECRET")
		_info_text.modulate = Color(0.85, 0.7, 1.0)
	elif Achievements.is_unlocked(achievement):
		_info_text.text = tr(&"WARDROBE_UNLOCKED_BY") % tr(String(achievement) + "_NAME")
		_info_text.modulate = Color("#7dff9a")
	else:
		_info_text.text = tr(&"WARDROBE_HOW_TO") % [tr(String(achievement) + "_NAME"), tr(String(achievement) + "_DESC")]
		_info_text.modulate = Color(1.0, 0.78, 0.45)
