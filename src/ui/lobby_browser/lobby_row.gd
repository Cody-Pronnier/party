class_name LobbyRow
extends PanelContainer
## Ligne de la liste des lobbies : nom, hôte, joueurs, cadenas, bouton « Rejoindre ».

signal join_pressed(lobby_id: int)

var join_button: Button


func _init(listing: LobbyListing) -> void:
	theme_type_variation = &"CardPanel"
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 24)
	add_child(row)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	var name_label := _label(listing.lobby_name, &"HeaderSmall")
	info.add_child(name_label)
	info.add_child(_label(TranslationServer.translate(&"BROWSER_HOSTED_BY") % listing.host_name, &"HintLabel"))

	if listing.has_password:
		row.add_child(_label(TranslationServer.translate(&"BROWSER_PASSWORD"), &"HintLabel"))
	if listing.in_game:
		row.add_child(_label(TranslationServer.translate(&"BROWSER_IN_GAME"), &"HintLabel"))
	elif not listing.version_ok:
		row.add_child(_label(TranslationServer.translate(&"BROWSER_BAD_VERSION"), &"HintLabel"))
	row.add_child(_label("%d / %d" % [listing.member_count, listing.max_members], &""))

	join_button = Button.new()
	join_button.text = "BROWSER_JOIN"
	join_button.disabled = not listing.is_joinable
	join_button.pressed.connect(func() -> void: join_pressed.emit(listing.lobby_id))
	row.add_child(join_button)


func _label(text: String, variation: StringName) -> Label:
	var label := Label.new()
	label.text = text
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if variation != &"":
		label.theme_type_variation = variation
	return label
