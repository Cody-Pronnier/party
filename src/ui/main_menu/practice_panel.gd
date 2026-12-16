class_name PracticePanel
extends MenuPanel
## Mode test : choix d'un mini-jeu précis, du nombre de bots et de leur difficulté.
## Émet [signal confirmed] ; le menu principal lance alors une partie solo sur ce mini-jeu.

signal confirmed(minigame_id: StringName, bot_count: int, difficulty: PlayerInfo.BotDifficulty)

var _ids: Array[StringName] = []

@onready var _minigame: OptionButton = %MinigameOption
@onready var _bots: SpinBox = %BotsSpin
@onready var _difficulty: OptionButton = %DifficultyOption
@onready var _cancel_button: Button = %CancelButton
@onready var _start_button: Button = %StartButton


func _ready() -> void:
	for definition in MatchManager.catalog.minigames:
		_ids.append(definition.id)
		_minigame.add_item(definition.title_key)
	_bots.min_value = GameConfig.MIN_PLAYERS - 1
	_bots.max_value = GameConfig.MAX_PLAYERS - 1
	_bots.value = 3
	for key in PlayerInfo.DIFFICULTY_KEYS:
		_difficulty.add_item(key)
	_difficulty.select(PlayerInfo.BotDifficulty.NORMAL)
	_cancel_button.pressed.connect(close)
	_start_button.pressed.connect(_on_start_pressed)


func _on_start_pressed() -> void:
	if _ids.is_empty():
		return
	close()
	confirmed.emit(_ids[_minigame.selected], int(_bots.value), _difficulty.selected as PlayerInfo.BotDifficulty)
