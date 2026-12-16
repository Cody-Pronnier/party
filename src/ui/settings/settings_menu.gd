class_name SettingsMenu
extends MenuPanel
## Menu des paramètres. Chaque contrôle écrit directement dans l'autoload Settings,
## qui applique le changement immédiatement ; la sauvegarde a lieu à la fermeture.

const LANGUAGES: Array[String] = ["auto", "en", "fr", "es", "de"]
const LANGUAGE_LABELS: Array[String] = ["LANGUAGE_AUTO", "English", "Français", "Español", "Deutsch"]
const TAB_TITLES: Array[StringName] = [&"SETTINGS_TAB_GENERAL", &"SETTINGS_TAB_VIDEO", &"SETTINGS_TAB_AUDIO", &"SETTINGS_TAB_CONTROLS"]
const TAB_SECTIONS: Array[StringName] = [&"general", &"video", &"audio", &"controls"]
const MSAA_VALUES: Array[int] = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_8X]

var _resolutions: Array[Vector2i] = []
var _listening_button: BindingButton
var _binding_buttons: Array[BindingButton] = []
var _action_labels: Dictionary[StringName, Label] = {}

@onready var _tabs: TabContainer = %Tabs
@onready var _language: OptionButton = %LanguageOption
@onready var _player_name: LineEdit = %PlayerNameEdit
@onready var _show_fps: CheckButton = %ShowFpsCheck
@onready var _window_mode: OptionButton = %WindowModeOption
@onready var _resolution: OptionButton = %ResolutionOption
@onready var _vsync: OptionButton = %VSyncOption
@onready var _max_fps: OptionButton = %MaxFpsOption
@onready var _render_scale: HSlider = %RenderScaleSlider
@onready var _render_scale_value: Label = %RenderScaleValue
@onready var _msaa: OptionButton = %MsaaOption
@onready var _volume_sliders: Dictionary[StringName, HSlider] = {
	&"master": %MasterSlider, &"music": %MusicSlider, &"sfx": %SfxSlider,
}
@onready var _bindings_grid: GridContainer = %BindingsGrid
@onready var _vibration: CheckButton = %VibrationCheck
@onready var _reset_button: Button = %ResetButton
@onready var _close_button: Button = %CloseButton


func _ready() -> void:
	_build_options()
	_build_bindings()
	_load_values()
	_connect_signals()
	_update_tab_titles()


func _on_open() -> void:
	_load_values()


func _on_close() -> void:
	_stop_listening()
	Settings.save()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_update_tab_titles()
		_refresh_bindings()


# --- Construction ------------------------------------------------------------------------

func _build_options() -> void:
	for label in LANGUAGE_LABELS:
		_language.add_item(label)
	for key in ["WINDOW_MODE_WINDOWED", "WINDOW_MODE_BORDERLESS", "WINDOW_MODE_FULLSCREEN"]:
		_window_mode.add_item(key)
	_resolutions = Settings.available_resolutions()
	for resolution in _resolutions:
		_resolution.add_item("%d × %d" % [resolution.x, resolution.y])
	for key in ["VSYNC_DISABLED", "VSYNC_ENABLED", "VSYNC_ADAPTIVE"]:
		_vsync.add_item(key)
	for limit in Settings.FPS_LIMITS:
		_max_fps.add_item(str(limit) if limit > 0 else "FPS_UNLIMITED")
	for key in ["MSAA_DISABLED", "MSAA_2X", "MSAA_4X", "MSAA_8X"]:
		_msaa.add_item(key)


func _build_bindings() -> void:
	for header in ["SETTINGS_ACTION", "SETTINGS_PRIMARY", "SETTINGS_SECONDARY", "SETTINGS_GAMEPAD"]:
		var label := Label.new()
		label.text = header
		label.theme_type_variation = &"HintLabel"
		_bindings_grid.add_child(label)
	for action in InputBindings.ACTIONS:
		var label := Label.new()
		label.text = "ACTION_" + String(action).to_upper()
		label.custom_minimum_size.x = 260
		_bindings_grid.add_child(label)
		_action_labels[action] = label
		for slot in InputBindings.SLOT_COUNT:
			var button := BindingButton.new(action, slot as InputBindings.Slot)
			button.pressed.connect(_start_listening.bind(button))
			_bindings_grid.add_child(button)
			_binding_buttons.append(button)
	InputBindings.get_instance().bindings_changed.connect(_refresh_bindings)
	_refresh_bindings()


func _connect_signals() -> void:
	_language.item_selected.connect(func(i: int) -> void: Settings.set_value(&"general", &"language", LANGUAGES[i]))
	_player_name.text_changed.connect(func(t: String) -> void: Settings.set_value(&"general", &"player_name", t.strip_edges()))
	_show_fps.toggled.connect(func(on: bool) -> void: Settings.set_value(&"general", &"show_fps", on))
	_window_mode.item_selected.connect(func(i: int) -> void:
		Settings.set_value(&"video", &"window_mode", i)
		_resolution.disabled = i != Settings.WindowMode.WINDOWED)
	_resolution.item_selected.connect(func(i: int) -> void: Settings.set_value(&"video", &"resolution", _resolutions[i]))
	_vsync.item_selected.connect(func(i: int) -> void: Settings.set_value(&"video", &"vsync", i))
	_max_fps.item_selected.connect(func(i: int) -> void: Settings.set_value(&"video", &"max_fps", Settings.FPS_LIMITS[i]))
	_render_scale.value_changed.connect(func(v: float) -> void:
		Settings.set_value(&"video", &"render_scale", v)
		_render_scale_value.text = "%d %%" % roundi(v * 100.0))
	_msaa.item_selected.connect(func(i: int) -> void: Settings.set_value(&"video", &"msaa", MSAA_VALUES[i]))
	for key in _volume_sliders:
		_volume_sliders[key].value_changed.connect(func(v: float) -> void: Settings.set_value(&"audio", key, v))
	_vibration.toggled.connect(func(on: bool) -> void: Settings.set_value(&"controls", &"vibration", on))
	_reset_button.pressed.connect(_reset_current_tab)
	_close_button.pressed.connect(close)


func _load_values() -> void:
	_language.select(maxi(LANGUAGES.find(Settings.get_value(&"general", &"language")), 0))
	_player_name.text = Settings.get_value(&"general", &"player_name")
	_show_fps.set_pressed_no_signal(Settings.get_value(&"general", &"show_fps"))
	var window_mode: int = Settings.get_value(&"video", &"window_mode")
	_window_mode.select(window_mode)
	_resolution.disabled = window_mode != Settings.WindowMode.WINDOWED
	_resolution.select(maxi(_resolutions.find(Settings.get_value(&"video", &"resolution")), 0))
	_vsync.select(Settings.get_value(&"video", &"vsync"))
	_max_fps.select(maxi(Settings.FPS_LIMITS.find(Settings.get_value(&"video", &"max_fps")), 0))
	_render_scale.set_value_no_signal(Settings.get_value(&"video", &"render_scale"))
	_render_scale_value.text = "%d %%" % roundi(_render_scale.value * 100.0)
	_msaa.select(maxi(MSAA_VALUES.find(Settings.get_value(&"video", &"msaa")), 0))
	for key in _volume_sliders:
		_volume_sliders[key].set_value_no_signal(Settings.get_value(&"audio", key))
	_vibration.set_pressed_no_signal(Settings.get_value(&"controls", &"vibration"))
	_refresh_bindings()


func _update_tab_titles() -> void:
	for i in TAB_TITLES.size():
		_tabs.set_tab_title(i, tr(TAB_TITLES[i]))


func _reset_current_tab() -> void:
	Settings.reset_section(TAB_SECTIONS[_tabs.current_tab])
	_load_values()


# --- Remappage ---------------------------------------------------------------------------

func _refresh_bindings() -> void:
	for button in _binding_buttons:
		if button != _listening_button:
			button.refresh()


func _start_listening(button: BindingButton) -> void:
	_stop_listening()
	# On attend une frame : l'appui qui a déclenché le bouton ne doit pas être capturé.
	await get_tree().process_frame
	_listening_button = button
	button.show_listening()


func _stop_listening() -> void:
	var button := _listening_button
	_listening_button = null
	if button:
		button.refresh()


func _input(event: InputEvent) -> void:
	if _listening_button == null or not visible:
		return
	if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE \
			and _listening_button.slot != InputBindings.Slot.GAMEPAD:
		get_viewport().set_input_as_handled()
		_stop_listening()
		return
	var code := InputBindings.event_to_code(event, _listening_button.slot)
	if code.is_empty():
		# On bloque tout de même les évènements clavier/manette pour ne pas naviguer dans l'UI.
		if event is InputEventKey or event is InputEventJoypadButton:
			get_viewport().set_input_as_handled()
		return
	get_viewport().set_input_as_handled()
	var button := _listening_button
	_listening_button = null
	InputBindings.set_binding(button.action, button.slot, code)
	button.refresh()
	button.grab_focus()


## LB / RB pour changer d'onglet à la manette.
func _unhandled_input(event: InputEvent) -> void:
	if visible and event is InputEventJoypadButton and event.pressed:
		if event.button_index == JOY_BUTTON_LEFT_SHOULDER:
			_tabs.current_tab = posmod(_tabs.current_tab - 1, _tabs.get_tab_count())
			get_viewport().set_input_as_handled()
			return
		if event.button_index == JOY_BUTTON_RIGHT_SHOULDER:
			_tabs.current_tab = posmod(_tabs.current_tab + 1, _tabs.get_tab_count())
			get_viewport().set_input_as_handled()
			return
	super(event)
