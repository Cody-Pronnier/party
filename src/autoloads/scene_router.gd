extends CanvasLayer
## Autoload « SceneRouter » : navigation entre les écrans (avec fondu) et
## réactions globales aux évènements de session (connexion, déconnexion, erreurs).
## C'est le seul endroit qui décide « quel écran afficher ».

const MAIN_MENU: String = "res://src/ui/main_menu/main_menu.tscn"
const LOBBY_ROOM: String = "res://src/ui/lobby_room/lobby_room.tscn"
const GAME: String = "res://src/ui/game/game.tscn"
const FADE_DURATION: float = 0.25

var _transitioning: bool = false
var _queued_path: String = ""

@onready var _fade: ColorRect = $Fade
@onready var _fps_label: Label = $FpsLabel


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Network.session_started.connect(_on_session_started)
	Network.session_failed.connect(_on_error)
	Network.session_ended.connect(_on_session_ended)
	LobbyService.join_failed.connect(_on_error)
	LobbyService.password_required.connect(_on_password_required)
	MatchManager.match_started.connect(go_to.bind(GAME))
	MatchManager.returned_to_lobby.connect(go_to.bind(LOBBY_ROOM))
	MatchManager.match_aborted.connect(func(reason_key: String) -> void:
		go_to(LOBBY_ROOM)
		Dialogs.show_message(reason_key))
	Dialogs.busy_cancelled.connect(_on_busy_cancelled)
	Settings.setting_changed.connect(_on_setting_changed)
	_fps_label.visible = Settings.get_value(&"general", &"show_fps")


func _process(_delta: float) -> void:
	if _fps_label.visible:
		_fps_label.text = "%d FPS" % Engine.get_frames_per_second()


func go_to(scene_path: String) -> void:
	if _transitioning:
		_queued_path = scene_path
		return
	_transitioning = true
	_fade.mouse_filter = Control.MOUSE_FILTER_STOP
	await create_tween().tween_property(_fade, ^"modulate:a", 1.0, FADE_DURATION).finished
	get_tree().change_scene_to_file(scene_path)
	await get_tree().process_frame
	await get_tree().process_frame
	await create_tween().tween_property(_fade, ^"modulate:a", 0.0, FADE_DURATION).finished
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_transitioning = false
	if not _queued_path.is_empty():
		var next := _queued_path
		_queued_path = ""
		if next != get_tree().current_scene.scene_file_path:
			go_to(next)


func _on_session_started() -> void:
	Dialogs.hide_busy()
	go_to(LOBBY_ROOM)


func _on_session_ended(reason_key: String) -> void:
	Dialogs.hide_busy()
	go_to(MAIN_MENU)
	if not reason_key.is_empty():
		Dialogs.show_message(reason_key)


func _on_error(reason_key: String) -> void:
	Dialogs.hide_busy()
	Dialogs.show_message(reason_key)


func _on_password_required(_lobby_id: int) -> void:
	Dialogs.hide_busy()
	var password: Variant = await Dialogs.ask_password()
	if password == null:
		LobbyService.cancel_join()
		return
	Dialogs.show_busy(&"BUSY_CONNECTING")
	LobbyService.submit_password(password)


func _on_busy_cancelled() -> void:
	Network.leave()
	LobbyService.cancel_join()


func _on_setting_changed(section: StringName, key: StringName, value: Variant) -> void:
	if section == &"general" and key == &"show_fps":
		_fps_label.visible = value
