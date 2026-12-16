class_name CreateLobbyPanel
extends MenuPanel
## Formulaire de création de salon. Émet [signal confirmed] avec la configuration choisie.

signal confirmed(config: LobbyConfig, use_lan: bool)

const VISIBILITY_KEYS: Array[String] = ["VISIBILITY_PUBLIC", "VISIBILITY_FRIENDS", "VISIBILITY_PRIVATE"]

var _use_lan: bool = false

@onready var _title: Label = %TitleLabel
@onready var _name_edit: LineEdit = %NameEdit
@onready var _password_edit: LineEdit = %PasswordEdit
@onready var _max_players: SpinBox = %MaxPlayersSpin
@onready var _visibility: OptionButton = %VisibilityOption
@onready var _visibility_label: Label = %VisibilityLabel
@onready var _wins: OptionButton = %WinsOption
@onready var _cancel_button: Button = %CancelButton
@onready var _create_button: Button = %CreateButton


func _ready() -> void:
	_max_players.min_value = GameConfig.MIN_PLAYERS
	_max_players.max_value = GameConfig.MAX_PLAYERS
	_max_players.value = 4
	for key in VISIBILITY_KEYS:
		_visibility.add_item(key)
	for target in GameConfig.WIN_TARGETS:
		_wins.add_item(str(target))
	_wins.select(GameConfig.WIN_TARGETS.find(GameConfig.DEFAULT_WIN_TARGET))
	_cancel_button.pressed.connect(close)
	_create_button.pressed.connect(_on_create_pressed)
	_name_edit.text_submitted.connect(func(_t: String) -> void: _on_create_pressed())


## [param use_lan] : création d'une session ENet locale (tests) au lieu d'un lobby Steam.
func open_for(use_lan: bool) -> void:
	_use_lan = use_lan
	_title.text = "CREATE_TITLE_LAN" if use_lan else "CREATE_TITLE"
	# La visibilité n'a de sens que pour un lobby Steam.
	_visibility.visible = not use_lan
	_visibility_label.visible = not use_lan
	if _name_edit.text.is_empty():
		_name_edit.text = tr(&"CREATE_DEFAULT_NAME") % Network.local_display_name()
	open()


func _on_create_pressed() -> void:
	var config := LobbyConfig.new()
	config.lobby_name = _name_edit.text.strip_edges().left(32)
	if config.lobby_name.is_empty():
		config.lobby_name = tr(&"CREATE_DEFAULT_NAME") % Network.local_display_name()
	config.password = _password_edit.text
	config.max_players = int(_max_players.value)
	config.visibility = _visibility.selected as LobbyConfig.Visibility
	config.wins_to_win = GameConfig.WIN_TARGETS[_wins.selected]
	close()
	confirmed.emit(config, _use_lan)
