class_name BindingButton
extends Button
## Bouton affichant l'association d'une action pour un emplacement donné.

var action: StringName
var slot: InputBindings.Slot


func _init(p_action: StringName = &"", p_slot: InputBindings.Slot = InputBindings.Slot.PRIMARY) -> void:
	action = p_action
	slot = p_slot
	custom_minimum_size = Vector2(240, 0)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	clip_text = true


func refresh() -> void:
	text = InputBindings.code_to_display(InputBindings.get_binding(action, slot))


func show_listening() -> void:
	text = tr(&"INPUT_PRESS_KEY") if slot != InputBindings.Slot.GAMEPAD else tr(&"INPUT_PRESS_BUTTON")
