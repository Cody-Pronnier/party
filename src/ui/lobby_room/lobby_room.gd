extends Control
## Salon d'attente : liste des joueurs, bots, invitation d'amis, « prêt » et lancement par l'hôte.

@onready var _lobby_name: Label = %LobbyNameLabel
@onready var _info_chips: HBoxContainer = %InfoChips
@onready var _minigame_chips: HFlowContainer = %MinigameChips
@onready var _player_list: GridContainer = %PlayerList
@onready var _hint: Label = %HintLabel
@onready var _bot_controls: Control = %BotControls
@onready var _bot_difficulty: OptionButton = %BotDifficultyOption
@onready var _minigame_option: OptionButton = %MinigameOption
@onready var _add_bot_button: Button = %AddBotButton
@onready var _leave_button: Button = %LeaveButton
@onready var _settings_button: Button = %SettingsButton
@onready var _wardrobe_button: Button = %WardrobeButton
@onready var _invite_button: Button = %InviteButton
@onready var _ready_button: Button = %ReadyButton
@onready var _start_button: Button = %StartButton
@onready var _settings_menu: SettingsMenu = $SettingsMenu

var _known_peers: Dictionary[int, bool] = {}
var _start_pulse: Tween
## Héros affiché par joueur, pour animer le portrait quand il change.
var _known_heroes: Dictionary[int, int] = {}
## Flèche de héros à refocaliser après la reconstruction : [peer_id, sens].
var _pending_hero_focus: Array = []


func _ready() -> void:
	for key in PlayerInfo.DIFFICULTY_KEYS:
		_bot_difficulty.add_item(key)
	_bot_difficulty.select(PlayerInfo.BotDifficulty.NORMAL)
	# Mini-jeu : vote des joueurs (index 0), tirage au sort (1) ou mini-jeu imposé à chaque manche.
	_minigame_option.add_item("ROOM_MINIGAME_VOTE")
	_minigame_option.add_item("ROOM_MINIGAME_RANDOM")
	for definition in MatchManager.catalog.minigames:
		_minigame_option.add_item(definition.title_key)
	_minigame_option.item_selected.connect(func(index: int) -> void:
		MatchManager.vote_enabled = index == 0
		MatchManager.forced_minigame_id = &"" if index < 2 \
				else MatchManager.catalog.minigames[index - 2].id)
	_build_minigame_chips()
	Network.roster_changed.connect(_refresh)
	_leave_button.pressed.connect(Network.leave)
	_settings_button.pressed.connect(_settings_menu.open)
	_wardrobe_button.pressed.connect(func() -> void: WardrobePanel.open_in(self, _wardrobe_button.grab_focus))
	_invite_button.pressed.connect(LobbyService.open_invite_overlay)
	_ready_button.toggled.connect(Network.set_local_ready)
	_start_button.pressed.connect(MatchManager.server_start_match)
	_add_bot_button.pressed.connect(func() -> void:
		Network.server_add_bot(_bot_difficulty.selected as PlayerInfo.BotDifficulty))
	_refresh()
	(_start_button if Network.is_host() else _ready_button).grab_focus.call_deferred()
	UiJuice.attach(self)


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_refresh()


func _refresh() -> void:
	var config := Network.lobby_config
	if config == null:
		return # Session terminée : SceneRouter s'occupe du retour au menu.
	var is_host := Network.is_host()

	_lobby_name.text = config.lobby_name
	var info_parts: PackedStringArray = [
		tr(&"ROOM_PLAYER_COUNT") % [Network.players.size(), config.max_players],
		tr(&"ROOM_WINS_TARGET") % config.wins_to_win,
	]
	if config.has_password:
		info_parts.append(tr(&"BROWSER_PASSWORD"))
	match Network.transport:
		Network.Transport.ENET:
			info_parts.append(tr(&"ROOM_LOCAL_SESSION"))
		Network.Transport.SOLO:
			info_parts.append(tr(&"ROOM_SOLO_SESSION"))
	_set_chips(info_parts)

	for child in _player_list.get_children():
		child.queue_free()
	var shown: Dictionary[int, bool] = {}
	var heroes: Dictionary[int, int] = {}
	for info in Network.get_players_sorted():
		var card := PlayerCard.new()
		_player_list.add_child(card)
		card.set_player(info, info.peer_id == Network.local_peer_id(), is_host)
		card.remove_bot_requested.connect(Network.server_remove_bot)
		card.character_change_requested.connect(_on_character_change_requested)
		if _known_heroes.has(info.peer_id) and _known_heroes[info.peer_id] != info.character:
			card.celebrate_hero()
		heroes[info.peer_id] = info.character
		if not _pending_hero_focus.is_empty() and _pending_hero_focus[0] == info.peer_id:
			card.focus_arrow.call_deferred(_pending_hero_focus[1])
		shown[info.peer_id] = true
		# Un nouveau venu arrive en rebondissant.
		if not _known_peers.has(info.peer_id) and not _known_peers.is_empty():
			UiJuice.cascade([card])
	_known_peers = shown
	_known_heroes = heroes
	_pending_hero_focus = []
	# Places encore libres.
	for i in maxi(config.max_players - Network.players.size(), 0):
		_player_list.add_child(_make_empty_slot())

	_invite_button.visible = LobbyService.can_invite()
	_bot_controls.visible = is_host
	_minigame_option.visible = is_host
	var forced_index := MatchManager.catalog.minigames.find(
			MatchManager.catalog.get_definition(MatchManager.forced_minigame_id))
	if forced_index >= 0:
		_minigame_option.select(forced_index + 2)
	else:
		_minigame_option.select(0 if MatchManager.vote_enabled else 1)
	_add_bot_button.disabled = not Network.can_add_bot()
	_ready_button.visible = not is_host
	_start_button.visible = is_host
	var local := Network.local_player()
	if local:
		_ready_button.set_pressed_no_signal(local.is_ready)
		_ready_button.text = "ROOM_NOT_READY_BUTTON" if local.is_ready else "ROOM_READY_BUTTON"
	_start_button.disabled = not MatchManager.can_start_match()
	_set_start_pulse(is_host and not _start_button.disabled)
	_hint.text = _compute_hint(is_host)


func _on_character_change_requested(peer_id: int, step: int) -> void:
	var info := Network.get_player(peer_id)
	if info == null:
		return
	_pending_hero_focus = [peer_id, step]
	if peer_id == Network.local_peer_id():
		Network.set_local_character(info.character + step)
	else:
		Network.server_set_character(peer_id, info.character + step)


func _compute_hint(is_host: bool) -> String:
	if Network.players.size() < GameConfig.MIN_PLAYERS:
		if is_host:
			return tr(&"ROOM_HINT_NEED_PLAYERS_OR_BOTS") % GameConfig.MIN_PLAYERS
		return tr(&"ROOM_HINT_NEED_PLAYERS") % GameConfig.MIN_PLAYERS
	if is_host:
		return tr(&"ROOM_HINT_CAN_START") if MatchManager.can_start_match() else tr(&"ROOM_HINT_WAIT_READY")
	return tr(&"ROOM_HINT_WAIT_HOST")


# --- Habillage ----------------------------------------------------------------------------

func _set_chips(parts: PackedStringArray) -> void:
	for child in _info_chips.get_children():
		child.queue_free()
	for part in parts:
		var chip := Label.new()
		chip.theme_type_variation = &"ChipLabel"
		chip.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		chip.text = part
		_info_chips.add_child(chip)


func _make_empty_slot() -> Control:
	var slot := PanelContainer.new()
	slot.theme_type_variation = &"EmptySlot"
	slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot.custom_minimum_size = Vector2(0, PlayerCard.HEIGHT)
	var label := Label.new()
	label.text = "ROOM_EMPTY_SLOT"
	label.theme_type_variation = &"HintLabel"
	label.modulate.a = 0.6
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	slot.add_child(label)
	return slot


## Le bouton « Lancer la partie » bat comme un cœur quand tout le monde est prêt.
func _set_start_pulse(active: bool) -> void:
	if active == (_start_pulse != null):
		return
	if _start_pulse:
		_start_pulse.kill()
		_start_pulse = null
		_start_button.self_modulate = Color.WHITE
		return
	_start_pulse = create_tween().set_loops()
	_start_pulse.tween_property(_start_button, ^"self_modulate", Color(1.25, 1.25, 1.25), 0.45).set_trans(Tween.TRANS_SINE)
	_start_pulse.tween_property(_start_button, ^"self_modulate", Color.WHITE, 0.45).set_trans(Tween.TRANS_SINE)


## Une pastille colorée par mini-jeu du catalogue.
func _build_minigame_chips() -> void:
	for i in MatchManager.catalog.minigames.size():
		var definition := MatchManager.catalog.minigames[i]
		var chip := Label.new()
		chip.text = definition.title_key
		chip.add_theme_font_size_override(&"font_size", 19)
		chip.add_theme_constant_override(&"outline_size", 6)
		var box := StyleBoxFlat.new()
		box.bg_color = GameConfig.PLAYER_COLORS[i % GameConfig.PLAYER_COLORS.size()].lerp(Color("#2c1d63"), 0.25)
		box.border_color = Color("#1d1238")
		box.set_border_width_all(3)
		box.border_width_bottom = 6
		box.set_corner_radius_all(999)
		box.content_margin_left = 12
		box.content_margin_right = 12
		box.content_margin_top = 4
		box.content_margin_bottom = 6
		chip.add_theme_stylebox_override(&"normal", box)
		_minigame_chips.add_child(chip)
