class_name FreezeRace
extends Minigame
## Mini-jeu « Un, deux, trois… soleil ! ».
##
## Pendant que la statue compte (dos tourné), on avance en alternant le plus vite possible
## les deux touches d'action. Quand elle se retourne : plus un geste ! Chacun doit en plus
## taper sa combinaison de 3 touches (lettres au clavier, croix directionnelle à la manette)
## avant la fin du délai. Bouger ou rater sa combinaison = renvoyé en arrière.
## Le premier à atteindre la statue gagne (au temps limite : le plus avancé).
##
## Phases gérées par une [StateMachine] côté serveur (Idle, Counting, Watching) ;
## les clients reçoivent chaque changement de phase par RPC pour l'affichage.

const RUNNER_SCENE: PackedScene = preload("res://src/minigames/freeze_race/runner/freeze_runner.tscn")

const PHASE_IDLE: StringName = &"Idle"
const PHASE_COUNTING: StringName = &"Counting"
const PHASE_WATCHING: StringName = &"Watching"

const TIME_LIMIT: float = 75.0
const TRACK_LENGTH: float = 28.0
const START_Z: float = 13.0
const LANE_SPACING: float = 2.2
const COMBO_LENGTH: int = 3
const LETTERS: String = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
const PAD_BUTTONS: Array[JoyButton] = [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT]
const PAD_SYMBOLS: PackedStringArray = ["↑", "→", "↓", "←"]
const COUNT_KEYS: Array[StringName] = [&"FREEZE_COUNT_1", &"FREEZE_COUNT_2", &"FREEZE_COUNT_3"]

const COLOR_GO := Color(0.45, 1.0, 0.55)
const COLOR_STOP := Color(1.0, 0.35, 0.35)

@export_group("Rules")
## Distance gagnée à chaque appui (en alternant les deux touches).
@export var step_length: float = 0.24
## Recul quand la statue vous surprend.
@export var caught_penalty: float = 7.0
@export var count_min_duration: float = 2.0
@export var count_max_duration: float = 4.8
@export var watch_min_duration: float = 2.6
@export var watch_max_duration: float = 3.4
## Délai pour taper la combinaison après « Soleil ! ».
@export var combo_time: float = 2.0
## Délai de grâce après le retournement (réflexes + latence réseau).
@export var move_grace: float = 0.25

var rng := RandomNumberGenerator.new()
## Phase en cours (tous les pairs) et temps écoulé dans cette phase.
var phase: StringName = PHASE_IDLE
var phase_duration: float = 0.0
var phase_time: float = 0.0
## Incrémenté à chaque changement de phase (permet aux IA de détecter une nouvelle phase).
var phase_serial: int = 0

var _runners: Dictionary[int, FreezeRunner] = {}
## Lettres utilisées par chaque joueur pour avancer : exclues de ses combinaisons (serveur).
var _reserved_letters: Dictionary[int, String] = {}
var _finishing: bool = false

# Combinaison du joueur local (affichage).
var _combo_letters: PackedStringArray = []
var _combo_pads: PackedInt32Array = []
var _combo_step: int = 0
var _using_pad: bool = false

@onready var _phases: StateMachine = $Phases
@onready var _runners_root: Node3D = $Runners
@onready var _spawner: MultiplayerSpawner = $RunnerSpawner
@onready var _statue_pivot: Node3D = $Statue
@onready var _camera: Camera3D = $Camera3D
@onready var _count_label: Label = %CountLabel
@onready var _combo_panel: Control = %ComboPanel
@onready var _combo_keys: HBoxContainer = %ComboKeys
@onready var _combo_hint: Label = %ComboHint
@onready var _timer_label: Label = %TimerLabel
@onready var _feed_label: Label = %FeedLabel
@onready var _count_sound: AudioStreamPlayer = $CountSound
@onready var _turn_sound: AudioStreamPlayer = $TurnSound
@onready var _caught_sound: AudioStreamPlayer = $CaughtSound
@onready var _key_sound: AudioStreamPlayer = $KeySound


func _on_setup() -> void:
	($Scenery as FreezeRaceScenery).build()
	rng.randomize()
	# Seul le serveur fait tourner les phases ; les clients suivent par RPC.
	_phases.active = multiplayer.is_server()
	_spawner.spawn_function = _spawn_runner
	_feed_label.text = ""
	_count_label.text = ""
	_combo_panel.visible = false
	_timer_label.text = str(ceili(TIME_LIMIT))
	_statue_pivot.rotation.y = PI


func _on_server_spawn() -> void:
	for index in players.size():
		_spawner.spawn({ "peer_id": players[index].peer_id, "index": index, "count": players.size() })


func _on_begin() -> void:
	_set_controls_enabled(true)
	if multiplayer.is_server():
		_phases.transition_to(PHASE_COUNTING)


func _on_stop() -> void:
	_set_controls_enabled(false)
	if multiplayer.is_server():
		_phases.transition_to(PHASE_IDLE)


func _on_server_player_left(peer_id: int) -> void:
	var runner: FreezeRunner = _runners.get(peer_id)
	if runner:
		_runners.erase(peer_id)
		runner.queue_free()
	if _runners.size() <= 1 and is_running and not _finishing:
		server_finish(_runners.keys()[0] if _runners.size() == 1 else DRAW)


func _on_server_despawn() -> void:
	for runner in _runners_root.get_children():
		runner.queue_free()


func _physics_process(delta: float) -> void:
	super(delta)
	if not is_running:
		return
	_timer_label.text = str(ceili(maxf(TIME_LIMIT - elapsed, 0.0)))
	if multiplayer.is_server() and elapsed >= TIME_LIMIT and not _finishing:
		server_finish(_furthest_runner())


func _process(delta: float) -> void:
	phase_time += delta
	if phase == PHASE_COUNTING:
		_update_count_label()
	_follow_camera(delta)


## La caméra suit le joueur local (ou le coureur de tête pour un spectateur), sans dépasser la statue.
func _follow_camera(delta: float) -> void:
	var focus_z := START_Z
	var local_runner: FreezeRunner = _runners.get(multiplayer.get_unique_id())
	if local_runner and is_instance_valid(local_runner):
		focus_z = local_runner.position.z
	else:
		for runner in get_runners():
			focus_z = minf(focus_z, runner.position.z)
	var target := Vector3(0.0, 6.5, clampf(focus_z + 11.0, START_Z - TRACK_LENGTH + 9.0, START_Z + 11.0))
	_camera.position = _camera.position.lerp(target, minf(delta * 3.0, 1.0))
	_camera.look_at(Vector3(0.0, 3.4, _camera.position.z - 20.0))


# --- Apparition --------------------------------------------------------------------------

## Exécutée sur tous les pairs avec les mêmes données → même résultat partout.
func _spawn_runner(data: Dictionary) -> Node:
	var peer_id: int = data.peer_id
	var info := get_player_info(peer_id)
	var lane_x := (float(data.index) - (float(data.count) - 1.0) * 0.5) * LANE_SPACING
	var runner: FreezeRunner = RUNNER_SCENE.instantiate()
	runner.name = "Runner_%d" % peer_id
	runner.configure(peer_id, info, Vector3(lane_x, 0.0, START_Z))
	_runners[peer_id] = runner
	runner.tree_exiting.connect(func() -> void: _runners.erase(peer_id))
	if multiplayer.is_server():
		(runner.get_node(^"Input") as PlayerInput).action_pressed.connect(func(action: StringName) -> void:
			_server_on_runner_action(runner, action))
		if info and info.is_bot:
			var brain := FreezeBotBrain.new()
			brain.name = "BotBrain"
			brain.setup(runner, self, info.bot_difficulty)
			runner.add_child(brain)
	if peer_id == multiplayer.get_unique_id():
		_send_reserved_letters.call_deferred()
	return runner


func _set_controls_enabled(enabled: bool) -> void:
	for runner: FreezeRunner in _runners.values():
		if is_instance_valid(runner):
			runner.controls_enabled = enabled


# --- Règles (serveur) --------------------------------------------------------------------

func _server_on_runner_action(runner: FreezeRunner, action: StringName) -> void:
	if not is_running or not runner.controls_enabled:
		return
	var state := _phases.current_state as FreezePhaseState
	if state:
		state.on_runner_action(runner, action)


func server_advance(runner: FreezeRunner, distance: float) -> void:
	runner.progress = minf(runner.progress + distance, TRACK_LENGTH)
	if runner.progress >= TRACK_LENGTH and not _finishing:
		_finishing = true
		_rpc_finished.rpc(runner.peer_id)
		server_finish(runner.peer_id)


func server_catch(runner: FreezeRunner) -> void:
	runner.is_caught = true
	runner.progress = maxf(runner.progress - caught_penalty, 0.0)
	_rpc_caught.rpc(runner.peer_id)


func server_set_phase(phase_name: StringName, duration: float) -> void:
	_rpc_phase.rpc(phase_name, duration)


## Tire une nouvelle combinaison pour [param runner] et l'envoie au joueur concerné.
func server_give_combo(runner: FreezeRunner) -> void:
	runner.reset_combo()
	var pool := Array(LETTERS.split("")).filter(func(letter: String) -> bool:
		return not _reserved_letters.get(runner.peer_id, "").contains(letter))
	for i in COMBO_LENGTH:
		var letter: String = pool.pop_at(rng.randi() % pool.size())
		runner.combo_letters.append(letter)
		runner.combo_pads.append(rng.randi() % PAD_BUTTONS.size())
	if _is_connected_human(runner.peer_id):
		_rpc_combo.rpc_id(runner.peer_id, runner.combo_letters, runner.combo_pads)


func server_combo_progress(runner: FreezeRunner, correct: bool) -> void:
	if _is_connected_human(runner.peer_id):
		_rpc_combo_progress.rpc_id(runner.peer_id, runner.combo_step, correct)


## Saisie d'une touche de combinaison (joueurs via RPC, IA directement).
func server_combo_input(peer_id: int, letter: String, pad: int) -> void:
	var runner: FreezeRunner = _runners.get(peer_id)
	var state := _phases.current_state as FreezePhaseState
	if runner and state and is_running:
		state.on_combo_input(runner, letter, pad)


## Les bots (id négatifs) et les joueurs partis n'ont pas besoin d'affichage.
func _is_connected_human(peer_id: int) -> bool:
	return peer_id > 0 and (peer_id == multiplayer.get_unique_id() or peer_id in multiplayer.get_peers())


func _furthest_runner() -> int:
	var best_peer := DRAW
	var best_progress := -1.0
	for runner: FreezeRunner in _runners.values():
		if runner.progress > best_progress:
			best_progress = runner.progress
			best_peer = runner.peer_id
		elif is_equal_approx(runner.progress, best_progress):
			best_peer = DRAW
	return best_peer


@rpc("any_peer", "call_remote", "reliable")
func _rpc_submit_combo(letter: String, pad: int) -> void:
	if multiplayer.is_server():
		server_combo_input(multiplayer.get_remote_sender_id(), letter, pad)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_reserved_letters(letters: String) -> void:
	if multiplayer.is_server():
		_reserved_letters[multiplayer.get_remote_sender_id()] = letters


# --- Saisie de la combinaison (joueur local) --------------------------------------------

func _input(event: InputEvent) -> void:
	# Mémorise le périphérique utilisé pour afficher lettres ou flèches.
	var pad_event := event is InputEventJoypadButton \
			or (event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.5)
	if pad_event != _using_pad and (pad_event or event is InputEventKey):
		_using_pad = pad_event
		_refresh_combo_display()


func _unhandled_input(event: InputEvent) -> void:
	if phase != PHASE_WATCHING or _combo_letters.is_empty() or PlayerInput.blocked:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var key_event := event as InputEventKey
		# key_label tient compte de la disposition du clavier (AZERTY, QWERTZ…).
		var keycode := key_event.key_label if key_event.key_label != KEY_NONE else key_event.keycode
		var letter := OS.get_keycode_string(keycode).to_upper()
		if letter.length() == 1 and LETTERS.contains(letter):
			_submit_combo(letter, -1)
			get_viewport().set_input_as_handled()
	elif event is InputEventJoypadButton and event.pressed:
		var pad := PAD_BUTTONS.find((event as InputEventJoypadButton).button_index)
		if pad >= 0:
			_submit_combo("", pad)
			get_viewport().set_input_as_handled()


func _submit_combo(letter: String, pad: int) -> void:
	if multiplayer.is_server():
		server_combo_input(multiplayer.get_unique_id(), letter, pad)
	else:
		_rpc_submit_combo.rpc_id(Network.SERVER_ID, letter, pad)


## Indique au serveur les lettres servant déjà à avancer, pour ne pas les mettre dans nos combinaisons.
func _send_reserved_letters() -> void:
	var letters := ""
	for action: StringName in PlayerInput.ACTIONS:
		for event in InputMap.action_get_events(action):
			var key_event := event as InputEventKey
			if key_event == null:
				continue
			var keycode := key_event.keycode
			if key_event.physical_keycode != KEY_NONE and DisplayServer.get_name() != "headless":
				keycode = DisplayServer.keyboard_get_keycode_from_physical(key_event.physical_keycode)
			var letter := OS.get_keycode_string(keycode).to_upper()
			if letter.length() == 1 and LETTERS.contains(letter):
				letters += letter
	if multiplayer.is_server():
		_reserved_letters[multiplayer.get_unique_id()] = letters
	else:
		_rpc_reserved_letters.rpc_id(Network.SERVER_ID, letters)


# --- Interface (tous les pairs) ----------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _rpc_phase(phase_name: StringName, duration: float) -> void:
	phase = phase_name
	phase_duration = duration
	phase_time = 0.0
	phase_serial += 1
	var tween := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if phase_name == PHASE_WATCHING:
		# « Soleil ! » : la statue se retourne vers les coureurs.
		tween.tween_property(_statue_pivot, ^"rotation:y", 0.0, 0.25)
		_count_label.text = tr(&"FREEZE_SUN")
		_count_label.modulate = COLOR_STOP
		_turn_sound.play()
		_pop_label(_count_label)
	else:
		tween.tween_property(_statue_pivot, ^"rotation:y", PI, 0.45)
		_combo_letters = []
		_combo_panel.visible = false
		_count_label.modulate = COLOR_GO
		_count_label.set_meta(&"words", -1)
		_update_count_label()


@rpc("authority", "call_local", "reliable")
func _rpc_combo(letters: PackedStringArray, pads: PackedInt32Array) -> void:
	_combo_letters = letters
	_combo_pads = pads
	_combo_step = 0
	_combo_hint.text = tr(&"FREEZE_COMBO_HINT")
	_combo_hint.modulate = Color.WHITE
	_combo_panel.visible = true
	_refresh_combo_display()
	_pop_label(_combo_panel)


@rpc("authority", "call_local", "reliable")
func _rpc_combo_progress(step: int, correct: bool) -> void:
	_combo_step = step
	_key_sound.pitch_scale = 1.2 + step * 0.15 if correct else 0.6
	_key_sound.play()
	if step >= _combo_letters.size():
		_combo_hint.text = tr(&"FREEZE_COMBO_DONE")
		_combo_hint.modulate = COLOR_GO
	elif not correct:
		_combo_hint.text = tr(&"FREEZE_COMBO_WRONG")
		_combo_hint.modulate = COLOR_STOP
	_refresh_combo_display()


@rpc("authority", "call_local", "reliable")
func _rpc_caught(peer_id: int) -> void:
	var info := get_player_info(peer_id)
	_feed_label.text = tr(&"FREEZE_CAUGHT") % (info.display_name if info else "?")
	_caught_sound.play()
	if peer_id == multiplayer.get_unique_id():
		_combo_hint.text = tr(&"FREEZE_YOU_CAUGHT")
		_combo_hint.modulate = COLOR_STOP
		_combo_panel.visible = true
		Settings.vibrate(0.6, 0.4, 0.3)


@rpc("authority", "call_local", "reliable")
func _rpc_finished(peer_id: int) -> void:
	var info := get_player_info(peer_id)
	_feed_label.text = tr(&"FREEZE_REACHED") % (info.display_name if info else "?")
	_count_label.text = ""


func _update_count_label() -> void:
	# « Un… deux… trois… » s'affiche au rythme du décompte : on peut anticiper.
	var fraction := phase_time / maxf(phase_duration, 0.01)
	var words := clampi(int(fraction * COUNT_KEYS.size()) + 1, 1, COUNT_KEYS.size())
	if words == _count_label.get_meta(&"words", -1):
		return
	_count_label.set_meta(&"words", words)
	var parts: PackedStringArray = []
	for i in words:
		parts.append(tr(COUNT_KEYS[i]))
	_count_label.text = "… ".join(parts) + "…"
	_count_sound.pitch_scale = 0.9 + words * 0.1
	_count_sound.play()


func _refresh_combo_display() -> void:
	if _combo_letters.is_empty():
		return
	for child in _combo_keys.get_children():
		child.queue_free()
	for i in _combo_letters.size():
		var key := Label.new()
		key.text = PAD_SYMBOLS[_combo_pads[i]] if _using_pad else _combo_letters[i]
		key.theme_type_variation = &"HeaderLarge"
		key.custom_minimum_size = Vector2(90, 0)
		key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		key.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		key.modulate = COLOR_GO if i < _combo_step else (Color.WHITE if i == _combo_step else Color(1, 1, 1, 0.45))
		_combo_keys.add_child(key)


func _pop_label(control: Control) -> void:
	control.pivot_offset = control.size * 0.5
	control.scale = Vector2.ONE * 1.4
	create_tween().tween_property(control, ^"scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)


# --- Requêtes utilisées par les IA (serveur) ---------------------------------------------

func get_runners() -> Array[FreezeRunner]:
	var list: Array[FreezeRunner] = []
	for runner: FreezeRunner in _runners.values():
		if is_instance_valid(runner) and not runner.is_queued_for_deletion():
			list.append(runner)
	return list


func phase_time_left() -> float:
	return maxf(phase_duration - phase_time, 0.0)
