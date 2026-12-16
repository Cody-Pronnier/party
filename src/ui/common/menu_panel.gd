class_name MenuPanel
extends Control
## Base des panneaux superposés (paramètres, création de salon, pause…).
## Gère l'ouverture/fermeture, la touche « retour » (Échap / bouton B) et le focus,
## indispensable pour naviguer à la manette.

signal opened
signal closed

## Contrôle qui reçoit le focus à l'ouverture.
@export var default_focus: Control
@export var close_on_cancel: bool = true

var _previous_focus: Control


func open() -> void:
	_previous_focus = get_viewport().gui_get_focus_owner()
	show()
	_on_open()
	opened.emit()
	focus_default()


func close() -> void:
	if not visible:
		return
	hide()
	_on_close()
	closed.emit()
	if is_instance_valid(_previous_focus) and _previous_focus.is_visible_in_tree():
		_previous_focus.grab_focus()


func focus_default() -> void:
	if default_focus:
		default_focus.grab_focus.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if visible and close_on_cancel and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		close()


func _on_open() -> void:
	pass


func _on_close() -> void:
	pass
