class_name PauseMenu
extends MenuPanel
## Menu pause (le jeu continue : c'est du multijoueur). Bloque les commandes du joueur local.

signal settings_requested

@onready var _resume_button: Button = %ResumeButton
@onready var _settings_button: Button = %PauseSettingsButton
@onready var _leave_button: Button = %LeaveGameButton


func _ready() -> void:
	UiJuice.attach(self)
	_resume_button.pressed.connect(close)
	_settings_button.pressed.connect(settings_requested.emit)
	_leave_button.pressed.connect(Network.leave)
	_leave_button.text = "PAUSE_END_SESSION" if Network.is_host() else "PAUSE_LEAVE"


func _on_open() -> void:
	PlayerInput.blocked = true


func _on_close() -> void:
	PlayerInput.blocked = false
