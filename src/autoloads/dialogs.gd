extends CanvasLayer
## Autoload « Dialogs » : boîtes de dialogue globales, utilisables depuis n'importe quel écran.
##  - [method show_message] : message d'information / d'erreur (clé de traduction ou texte) ;
##  - [method ask_password] : saisie d'un mot de passe, à attendre avec [code]await[/code] ;
##  - [method show_busy]    : écran d'attente annulable (connexion en cours…).

signal busy_cancelled
signal _password_answered(password: Variant)

var _message_queue: Array[String] = []

@onready var _message_root: Control = $Message
@onready var _message_label: Label = %MessageLabel
@onready var _message_ok: Button = %MessageOkButton
@onready var _password_root: Control = $Password
@onready var _password_edit: LineEdit = %PasswordEdit
@onready var _password_ok: Button = %PasswordOkButton
@onready var _password_cancel: Button = %PasswordCancelButton
@onready var _busy_root: Control = $Busy
@onready var _busy_label: Label = %BusyLabel
@onready var _busy_cancel: Button = %BusyCancelButton


func _ready() -> void:
	UiJuice.attach(self)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_message_ok.pressed.connect(_next_message)
	_password_ok.pressed.connect(_answer_password.bind(true))
	_password_cancel.pressed.connect(_answer_password.bind(false))
	_password_edit.text_submitted.connect(func(_text: String) -> void: _answer_password(true))
	_busy_cancel.pressed.connect(func() -> void:
		hide_busy()
		busy_cancelled.emit())
	for root in [_message_root, _password_root, _busy_root]:
		root.hide()


func show_message(text_or_key: String) -> void:
	_message_queue.append(text_or_key)
	if not _message_root.visible:
		_next_message()


func ask_password() -> Variant:
	_password_edit.clear()
	_password_root.show()
	_password_edit.grab_focus.call_deferred()
	return await _password_answered


func show_busy(text_key: StringName) -> void:
	_busy_label.text = text_key
	_busy_root.show()
	_busy_cancel.grab_focus.call_deferred()


func hide_busy() -> void:
	_busy_root.hide()


func _next_message() -> void:
	if _message_queue.is_empty():
		_message_root.hide()
		return
	_message_label.text = _message_queue.pop_front()
	_message_root.show()
	_message_ok.grab_focus.call_deferred()


func _answer_password(confirmed: bool) -> void:
	_password_root.hide()
	_password_answered.emit(_password_edit.text if confirmed else null)


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_cancel"):
		return
	if _password_root.visible:
		_answer_password(false)
	elif _message_root.visible:
		_next_message()
	else:
		return
	get_viewport().set_input_as_handled()
