class_name InputBindings
extends RefCounted
## Gestion des actions de jeu et de leur remappage.
##
## Chaque action possède 3 « emplacements » : deux pour clavier/souris et un pour la manette.
## Une association est stockée sous forme de code texte, facile à sauvegarder :
##   "key:<physical_keycode>"   "mouse:<button_index>"
##   "joy_button:<button_index>"   "joy_axis:<axis>:<-1|1>"
## Les touches clavier utilisent le keycode PHYSIQUE : WASD devient automatiquement ZQSD en AZERTY.

signal bindings_changed

enum Slot { PRIMARY, SECONDARY, GAMEPAD }

const SLOT_COUNT: int = 3

## Ordre d'affichage dans le menu des paramètres.
const ACTIONS: Array[StringName] = [
	&"move_up", &"move_down", &"move_left", &"move_right",
	&"action_primary", &"action_secondary", &"pause",
	&"emote_1", &"emote_2", &"emote_3", &"emote_4",
]

const JOY_DEADZONE: float = 0.25

## Instance unique (utile pour le signal). Utilisez [method get_instance].
static var _instance: InputBindings
static var _bindings: Dictionary[StringName, PackedStringArray] = {}


static func get_instance() -> InputBindings:
	if _instance == null:
		_instance = InputBindings.new()
	return _instance


static func default_bindings() -> Dictionary[StringName, PackedStringArray]:
	return {
		&"move_up": PackedStringArray([_key(KEY_W), _key(KEY_UP), "joy_axis:%d:-1" % JOY_AXIS_LEFT_Y]),
		&"move_down": PackedStringArray([_key(KEY_S), _key(KEY_DOWN), "joy_axis:%d:1" % JOY_AXIS_LEFT_Y]),
		&"move_left": PackedStringArray([_key(KEY_A), _key(KEY_LEFT), "joy_axis:%d:-1" % JOY_AXIS_LEFT_X]),
		&"move_right": PackedStringArray([_key(KEY_D), _key(KEY_RIGHT), "joy_axis:%d:1" % JOY_AXIS_LEFT_X]),
		&"action_primary": PackedStringArray([_key(KEY_SPACE), "mouse:%d" % MOUSE_BUTTON_LEFT, "joy_button:%d" % JOY_BUTTON_A]),
		&"action_secondary": PackedStringArray([_key(KEY_SHIFT), "mouse:%d" % MOUSE_BUTTON_RIGHT, "joy_button:%d" % JOY_BUTTON_B]),
		&"pause": PackedStringArray([_key(KEY_ESCAPE), _key(KEY_P), "joy_button:%d" % JOY_BUTTON_START]),
		&"emote_1": PackedStringArray([_key(KEY_1), _key(KEY_KP_1), "joy_button:%d" % JOY_BUTTON_DPAD_UP]),
		&"emote_2": PackedStringArray([_key(KEY_2), _key(KEY_KP_2), "joy_button:%d" % JOY_BUTTON_DPAD_RIGHT]),
		&"emote_3": PackedStringArray([_key(KEY_3), _key(KEY_KP_3), "joy_button:%d" % JOY_BUTTON_DPAD_DOWN]),
		&"emote_4": PackedStringArray([_key(KEY_4), _key(KEY_KP_4), "joy_button:%d" % JOY_BUTTON_DPAD_LEFT]),
	}


static func _key(physical_keycode: Key) -> String:
	return "key:%d" % physical_keycode


## Applique les associations par défaut puis celles sauvegardées (si fournies).
static func load_bindings(saved: Dictionary) -> void:
	_bindings = default_bindings()
	for action in saved:
		var action_name := StringName(action)
		var codes: Variant = saved[action]
		if _bindings.has(action_name) and codes is PackedStringArray and codes.size() == SLOT_COUNT:
			_bindings[action_name] = codes
	_apply_all()


static func reset_to_defaults() -> void:
	_bindings = default_bindings()
	_apply_all()


static func serialize() -> Dictionary:
	var result := {}
	for action in _bindings:
		result[String(action)] = _bindings[action]
	return result


static func get_binding(action: StringName, slot: Slot) -> String:
	if not _bindings.has(action):
		return ""
	return _bindings[action][slot]


## Associe [param code] à l'action. Si le code est déjà utilisé par une autre action,
## celle-ci perd son association (pas de doublons). Retourne l'action dépossédée, ou &"".
static func set_binding(action: StringName, slot: Slot, code: String) -> StringName:
	var displaced: StringName = &""
	if not code.is_empty():
		for other in _bindings:
			var codes := _bindings[other]
			for i in SLOT_COUNT:
				if codes[i] == code and not (other == action and i == slot):
					codes[i] = ""
					_bindings[other] = codes
					displaced = other
					_apply_action(other)
	var action_codes := _bindings[action]
	action_codes[slot] = code
	_bindings[action] = action_codes
	_apply_action(action)
	get_instance().bindings_changed.emit()
	return displaced


static func is_slot_for_gamepad(slot: Slot) -> bool:
	return slot == Slot.GAMEPAD


## Convertit un évènement capturé en code, ou "" s'il n'est pas utilisable pour ce type d'emplacement.
static func event_to_code(event: InputEvent, slot: Slot) -> String:
	if is_slot_for_gamepad(slot):
		if event is InputEventJoypadButton and event.pressed:
			return "joy_button:%d" % event.button_index
		if event is InputEventJoypadMotion and absf(event.axis_value) > 0.6:
			return "joy_axis:%d:%d" % [event.axis, signi(roundi(event.axis_value))]
	else:
		if event is InputEventKey and event.pressed and not event.echo:
			var keycode: Key = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
			return _key(keycode)
		if event is InputEventMouseButton and event.pressed:
			return "mouse:%d" % event.button_index
	return ""


static func code_to_event(code: String) -> InputEvent:
	var parts := code.split(":")
	match parts[0]:
		"key":
			var key_event := InputEventKey.new()
			key_event.physical_keycode = int(parts[1]) as Key
			return key_event
		"mouse":
			var mouse_event := InputEventMouseButton.new()
			mouse_event.button_index = int(parts[1]) as MouseButton
			return mouse_event
		"joy_button":
			var button_event := InputEventJoypadButton.new()
			button_event.button_index = int(parts[1]) as JoyButton
			button_event.device = -1
			return button_event
		"joy_axis":
			var axis_event := InputEventJoypadMotion.new()
			axis_event.axis = int(parts[1]) as JoyAxis
			axis_event.axis_value = float(parts[2])
			axis_event.device = -1
			return axis_event
	return null


## Nom lisible (et traduit) d'un code, adapté à la disposition du clavier.
static func code_to_display(code: String) -> String:
	if code.is_empty():
		return TranslationServer.translate(&"INPUT_UNBOUND")
	var parts := code.split(":")
	match parts[0]:
		"key":
			var physical := int(parts[1]) as Key
			var label := KEY_NONE
			if DisplayServer.get_name() != "headless":
				label = DisplayServer.keyboard_get_label_from_physical(physical)
			return OS.get_keycode_string(label if label != KEY_NONE else physical)
		"mouse":
			return TranslationServer.translate(&"INPUT_MOUSE_BUTTON") % int(parts[1])
		"joy_button":
			return _joy_button_name(int(parts[1]))
		"joy_axis":
			return _joy_axis_name(int(parts[1]), int(parts[2]))
	return code


static func _joy_button_name(index: int) -> String:
	const NAMES := {
		JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
		JOY_BUTTON_BACK: "Select", JOY_BUTTON_GUIDE: "Home", JOY_BUTTON_START: "Start",
		JOY_BUTTON_LEFT_STICK: "L3", JOY_BUTTON_RIGHT_STICK: "R3",
		JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
		JOY_BUTTON_DPAD_UP: "D-Pad ↑", JOY_BUTTON_DPAD_DOWN: "D-Pad ↓",
		JOY_BUTTON_DPAD_LEFT: "D-Pad ←", JOY_BUTTON_DPAD_RIGHT: "D-Pad →",
	}
	return NAMES.get(index, "Button %d" % index)


static func _joy_axis_name(axis: int, direction: int) -> String:
	match axis:
		JOY_AXIS_LEFT_X:
			return "L-Stick ←" if direction < 0 else "L-Stick →"
		JOY_AXIS_LEFT_Y:
			return "L-Stick ↑" if direction < 0 else "L-Stick ↓"
		JOY_AXIS_RIGHT_X:
			return "R-Stick ←" if direction < 0 else "R-Stick →"
		JOY_AXIS_RIGHT_Y:
			return "R-Stick ↑" if direction < 0 else "R-Stick ↓"
		JOY_AXIS_TRIGGER_LEFT:
			return "LT"
		JOY_AXIS_TRIGGER_RIGHT:
			return "RT"
	return "Axis %d" % axis


static func _apply_all() -> void:
	for action in _bindings:
		_apply_action(action)
	get_instance().bindings_changed.emit()


static func _apply_action(action: StringName) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, JOY_DEADZONE)
	InputMap.action_erase_events(action)
	for code in _bindings[action]:
		if code.is_empty():
			continue
		var event := code_to_event(code)
		if event:
			InputMap.action_add_event(action, event)
