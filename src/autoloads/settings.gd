extends Node
## Autoload « Settings » : lecture, application et sauvegarde des paramètres utilisateur.
##
## Les valeurs sont rangées par section / clé dans un [ConfigFile] (user://settings.cfg).
## Toute modification passe par [method set_value], qui applique immédiatement le
## changement et émet [signal setting_changed]. Appelez [method save] pour persister.

signal setting_changed(section: StringName, key: StringName, value: Variant)

enum WindowMode { WINDOWED, BORDERLESS_FULLSCREEN, EXCLUSIVE_FULLSCREEN }
enum VSync { DISABLED, ENABLED, ADAPTIVE }

const SAVE_PATH: String = "user://settings.cfg"
const BINDINGS_SECTION: String = "bindings"

const SUPPORTED_LOCALES: PackedStringArray = ["en", "fr", "es", "de"]
const FPS_LIMITS: Array[int] = [30, 60, 120, 144, 165, 240, 0] # 0 = illimité
const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900), Vector2i(1920, 1080),
	Vector2i(2560, 1440), Vector2i(3840, 2160),
]

const DEFAULTS: Dictionary = {
	&"general": {
		&"language": "auto",
		&"player_name": "",
		&"character": -1, # Héros préféré (-1 : le premier libre).
		&"hat": 0, # Cosmétiques choisis dans la garde-robe (voir Cosmetics).
		&"trail": 0,
		&"mount": 0,
		&"show_fps": false,
	},
	&"video": {
		&"window_mode": WindowMode.WINDOWED,
		&"resolution": Vector2i(1280, 720),
		&"vsync": VSync.ENABLED,
		&"max_fps": 0,
		&"render_scale": 1.0,
		&"msaa": Viewport.MSAA_2X,
	},
	&"audio": {
		&"master": 1.0,
		&"music": 0.8,
		&"sfx": 0.8,
	},
	&"controls": {
		&"vibration": true,
	},
}

const AUDIO_BUSES: Dictionary = { &"master": &"Master", &"music": &"Music", &"sfx": &"SFX" }

var _config := ConfigFile.new()


func _ready() -> void:
	_ensure_audio_buses()
	load_settings()


func load_settings() -> void:
	var error := _config.load(SAVE_PATH)
	if error != OK and error != ERR_FILE_NOT_FOUND:
		push_warning("Impossible de lire %s (%s), paramètres par défaut utilisés." % [SAVE_PATH, error_string(error)])
	var saved_bindings := {}
	if _config.has_section(BINDINGS_SECTION):
		for action in _config.get_section_keys(BINDINGS_SECTION):
			saved_bindings[action] = _config.get_value(BINDINGS_SECTION, action)
	InputBindings.load_bindings(saved_bindings)
	apply_all()


func save() -> void:
	var bindings := InputBindings.serialize()
	for action in bindings:
		_config.set_value(BINDINGS_SECTION, action, bindings[action])
	var error := _config.save(SAVE_PATH)
	if error != OK:
		push_error("Impossible de sauvegarder les paramètres : %s" % error_string(error))


func get_value(section: StringName, key: StringName) -> Variant:
	var default_value: Variant = DEFAULTS.get(section, {}).get(key)
	return _config.get_value(section, key, default_value)


func set_value(section: StringName, key: StringName, value: Variant) -> void:
	_config.set_value(section, key, value)
	_apply(section, key, value)
	setting_changed.emit(section, key, value)


func reset_section(section: StringName) -> void:
	for key in DEFAULTS[section]:
		set_value(section, key, DEFAULTS[section][key])
	if section == &"controls":
		InputBindings.reset_to_defaults()


func apply_all() -> void:
	for section in DEFAULTS:
		for key in DEFAULTS[section]:
			_apply(section, key, get_value(section, key))


# --- Application des valeurs -------------------------------------------------------------

func _apply(section: StringName, key: StringName, value: Variant) -> void:
	match [section, key]:
		[&"general", &"language"]:
			TranslationServer.set_locale(_resolve_locale(value))
		[&"video", &"window_mode"]:
			_apply_window_mode(value)
		[&"video", &"resolution"]:
			_apply_resolution(value)
		[&"video", &"vsync"]:
			DisplayServer.window_set_vsync_mode(_to_vsync_mode(value))
		[&"video", &"max_fps"]:
			Engine.max_fps = value
		[&"video", &"render_scale"]:
			get_viewport().scaling_3d_scale = value
		[&"video", &"msaa"]:
			get_viewport().msaa_3d = value
		[&"audio", _]:
			_apply_volume(AUDIO_BUSES[key], value)


func _resolve_locale(language: String) -> String:
	if language != "auto":
		return language
	var system_language := OS.get_locale_language()
	return system_language if system_language in SUPPORTED_LOCALES else "en"


func _apply_window_mode(mode: WindowMode) -> void:
	# Pas de fenêtre réelle en mode headless (serveur, tests automatisés).
	if DisplayServer.get_name() == "headless":
		return
	match mode:
		WindowMode.WINDOWED:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			_apply_resolution(get_value(&"video", &"resolution"))
		WindowMode.BORDERLESS_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		WindowMode.EXCLUSIVE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)


## La résolution ne s'applique qu'en fenêtré : en plein écran, la fenêtre prend la taille
## de l'écran et la qualité 3D se règle via [code]render_scale[/code].
func _apply_resolution(resolution: Vector2i) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
		return
	var screen := DisplayServer.window_get_current_screen()
	var screen_size := DisplayServer.screen_get_usable_rect(screen).size
	var size := resolution.min(screen_size)
	DisplayServer.window_set_size(size)
	DisplayServer.window_set_position(DisplayServer.screen_get_usable_rect(screen).position + (screen_size - size) / 2)


func _to_vsync_mode(vsync: VSync) -> DisplayServer.VSyncMode:
	match vsync:
		VSync.ENABLED:
			return DisplayServer.VSYNC_ENABLED
		VSync.ADAPTIVE:
			return DisplayServer.VSYNC_ADAPTIVE
	return DisplayServer.VSYNC_DISABLED


func _apply_volume(bus_name: StringName, linear: float) -> void:
	var bus := AudioServer.get_bus_index(bus_name)
	if bus == -1:
		return
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(linear, 0.0001)))
	AudioServer.set_bus_mute(bus, linear <= 0.001)


## Crée les bus Music et SFX s'ils n'existent pas, pour ne pas dépendre d'un fichier de layout.
func _ensure_audio_buses() -> void:
	for bus_name: StringName in [&"Music", &"SFX"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			AudioServer.add_bus()
			var index := AudioServer.bus_count - 1
			AudioServer.set_bus_name(index, bus_name)
			AudioServer.set_bus_send(index, &"Master")


## Résolutions proposées : uniquement celles qui tiennent sur l'écran courant.
func available_resolutions() -> Array[Vector2i]:
	var screen_size := DisplayServer.screen_get_size(DisplayServer.window_get_current_screen())
	var result: Array[Vector2i] = RESOLUTIONS.filter(func(r: Vector2i) -> bool: return r.x <= screen_size.x and r.y <= screen_size.y)
	if result.is_empty():
		result.append(RESOLUTIONS[0])
	return result


## Vibration de toutes les manettes connectées, si l'option est activée.
func vibrate(weak: float, strong: float, duration: float) -> void:
	if not get_value(&"controls", &"vibration"):
		return
	for device in Input.get_connected_joypads():
		Input.start_joy_vibration(device, weak, strong, duration)
