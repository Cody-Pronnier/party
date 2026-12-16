extends Control
## Menu principal : création / recherche de salon, paramètres, et outils de test en local.

const LOCALHOST: String = "127.0.0.1"
const SOLO_DEFAULT_BOTS: int = 3

@onready var _create_button: Button = %CreateButton
@onready var _browse_button: Button = %BrowseButton
@onready var _solo_button: Button = %SoloButton
@onready var _practice_button: Button = %PracticeButton
@onready var _settings_button: Button = %SettingsButton
@onready var _wardrobe_button: Button = %WardrobeButton
@onready var _quit_button: Button = %QuitButton
@onready var _steam_status: Label = %SteamStatusLabel
@onready var _local_test: Control = %LocalTestBox
@onready var _address_edit: LineEdit = %AddressEdit
@onready var _local_password_edit: LineEdit = %LocalPasswordEdit
@onready var _host_local_button: Button = %HostLocalButton
@onready var _join_local_button: Button = %JoinLocalButton
@onready var _create_panel: CreateLobbyPanel = $CreateLobbyPanel
@onready var _practice_panel: PracticePanel = $PracticePanel
@onready var _browser: LobbyBrowser = $LobbyBrowser
@onready var _settings_menu: SettingsMenu = $SettingsMenu
@onready var _title_label: Label = %Title
@onready var _subtitle: Label = %Subtitle
@onready var _buttons: Container = %Buttons

var _title: BouncyTitle
var _hero: MenuHero
var _click_confetti: ClickConfetti


func _ready() -> void:
	var steam_ok := LobbyService.is_available()
	_create_button.disabled = not steam_ok
	_browse_button.disabled = not steam_ok
	_update_steam_status()
	# Outils de test : visibles uniquement dans les builds de développement.
	_local_test.visible = OS.is_debug_build()

	_create_button.pressed.connect(_create_panel.open_for.bind(false))
	_browse_button.pressed.connect(_browser.open)
	_solo_button.pressed.connect(_on_solo_pressed)
	_practice_button.pressed.connect(_practice_panel.open)
	_practice_panel.confirmed.connect(_on_practice_confirmed)
	_settings_button.pressed.connect(_settings_menu.open)
	_wardrobe_button.pressed.connect(func() -> void: WardrobePanel.open_in(self, _on_wardrobe_closed))
	_quit_button.pressed.connect(get_tree().quit)
	_host_local_button.pressed.connect(_create_panel.open_for.bind(true))
	_join_local_button.pressed.connect(_on_join_local_pressed)
	_create_panel.confirmed.connect(_on_create_confirmed)
	_browser.join_requested.connect(_on_join_requested)

	_build_toys()
	(_create_button if steam_ok else _solo_button).grab_focus.call_deferred()
	_animate_intro.call_deferred()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_update_steam_status()


func _update_steam_status() -> void:
	if SteamService.is_available:
		_steam_status.text = tr(&"STEAM_CONNECTED_AS") % SteamService.persona_name
	else:
		_steam_status.text = tr(&"STEAM_UNAVAILABLE")


func _on_create_confirmed(config: LobbyConfig, use_lan: bool) -> void:
	if use_lan:
		var error := Network.host_enet(config)
		if error != OK:
			Dialogs.show_message(tr(&"ERR_HOST_FAILED") + " (%s)" % error_string(error))
		return
	Dialogs.show_busy(&"BUSY_CREATING_LOBBY")
	LobbyService.create_lobby(config)


func _on_join_requested(lobby_id: int) -> void:
	Dialogs.show_busy(&"BUSY_CONNECTING")
	LobbyService.join_lobby(lobby_id)


func _on_join_local_pressed() -> void:
	var address := _address_edit.text.strip_edges()
	if address.is_empty():
		address = LOCALHOST
	var error := Network.join_enet(address, _local_password_edit.text)
	if error != OK:
		Dialogs.show_message(tr(&"ERR_CONNECTION_FAILED") + " (%s)" % error_string(error))
		return
	Dialogs.show_busy(&"BUSY_CONNECTING")


## Partie solo contre des bots : aucune connexion réseau, fonctionne sans Steam.
func _on_solo_pressed() -> void:
	var config := LobbyConfig.new()
	config.lobby_name = tr(&"SOLO_LOBBY_NAME")
	config.max_players = GameConfig.MAX_PLAYERS
	Network.host_solo(config)
	for i in SOLO_DEFAULT_BOTS:
		Network.server_add_bot(PlayerInfo.BotDifficulty.NORMAL)


## Mode test : partie solo contre des bots, toujours sur le même mini-jeu, lancée directement.
func _on_practice_confirmed(minigame_id: StringName, bot_count: int, difficulty: PlayerInfo.BotDifficulty) -> void:
	var config := LobbyConfig.new()
	config.lobby_name = tr(&"PRACTICE_LOBBY_NAME")
	config.max_players = GameConfig.MAX_PLAYERS
	Network.host_solo(config)
	for i in bot_count:
		Network.server_add_bot(difficulty)
	MatchManager.forced_minigame_id = minigame_id
	# Laisse le temps au salon de s'afficher (le menu principal est alors libéré).
	get_tree().create_timer(0.8).timeout.connect(MatchManager.server_start_match)


# --- Le menu qui s'amuse : titre à tapoter, héros, confettis ---------------------------------

func _build_toys() -> void:
	# Le titre devient une rangée de lettres qui réagissent.
	_title = BouncyTitle.new()
	var box := _title_label.get_parent()
	box.add_child(_title)
	box.move_child(_title, _title_label.get_index())
	_title_label.queue_free()
	# Confettis au-dessus du menu, mais sous les panneaux (création, garde-robe…).
	_click_confetti = ClickConfetti.new()
	add_child(_click_confetti)
	move_child(_click_confetti, $Center.get_index() + 1)
	_hero = MenuHero.new()
	add_child(_hero)
	move_child(_hero, $Center.get_index() + 1)
	_hero.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_hero.offset_left = -MenuHero.VIEW_SIZE.x - 70.0
	_hero.offset_right = -70.0
	_hero.offset_top = -MenuHero.VIEW_SIZE.y * 0.5 - 20.0
	_hero.offset_bottom = MenuHero.VIEW_SIZE.y * 0.5 + 50.0
	_title.letter_clicked.connect(func(at: Vector2) -> void: _click_confetti.burst(at, 0.7))
	_title.secret_found.connect(_party_mode)


func _input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	if not _click_confetti or not _is_empty_spot(get_viewport().gui_get_hovered_control()):
		return
	_click_confetti.click_burst(click.position)
	Achievements.add_progress("menu_confetti", 1, Achievements.CONFETTI_BURSTS, Achievements.CONFETTI)


## Clic « dans le vide » du menu (pas sur un bouton, un champ, le héros ou un panneau ouvert) ?
func _is_empty_spot(control: Control) -> bool:
	if control == null or control == self:
		return true
	var center: Control = $Center
	if control != center and not center.is_ancestor_of(control):
		return false
	return control is Container or control.get_class() == "Control"


## Combinaison secrète du titre : pluie de confettis, vague, et le héros fait la fête.
func _party_mode() -> void:
	_click_confetti.shower()
	_title.wave(60.0, 0.09)
	_hero.celebrate()


func _on_wardrobe_closed() -> void:
	_hero.refresh()
	_wardrobe_button.grab_focus()


# --- Animations ----------------------------------------------------------------------------

func _animate_intro() -> void:
	UiJuice.attach(self)
	var cascade: Array = [_subtitle]
	cascade.append_array(_buttons.get_children())
	UiJuice.cascade(cascade)
	# Le titre tombe en rebondissant, puis se dandine en boucle.
	_title.pivot_offset = _title.size * 0.5
	_title.scale = Vector2(1.6, 1.6)
	_title.modulate.a = 0.0
	var drop := create_tween().set_parallel()
	drop.tween_property(_title, ^"scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	drop.tween_property(_title, ^"modulate:a", 1.0, 0.15)
	await drop.finished
	var wobble := create_tween().set_loops()
	wobble.tween_property(_title, ^"rotation", deg_to_rad(-2.5), 1.4).set_trans(Tween.TRANS_SINE)
	wobble.parallel().tween_property(_title, ^"scale", Vector2(1.04, 1.04), 1.4).set_trans(Tween.TRANS_SINE)
	wobble.tween_property(_title, ^"rotation", deg_to_rad(2.5), 1.4).set_trans(Tween.TRANS_SINE)
	wobble.parallel().tween_property(_title, ^"scale", Vector2.ONE, 1.4).set_trans(Tween.TRANS_SINE)
