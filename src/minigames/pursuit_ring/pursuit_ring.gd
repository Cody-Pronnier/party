class_name PursuitRing
extends Minigame
## Mini-jeu « Course-poursuite ».
##
## Les coureurs partent à égale distance les uns des autres sur une piste circulaire et courent
## tous dans le même sens. On accélère en alternant le plus vite possible les deux touches
## d'action ; appuyer deux fois sur la même touche fait trébucher. Rattraper le coureur de
## devant l'éjecte de la piste. Dernier en course = vainqueur ; au temps limite, le coureur qui
## a parcouru le plus de distance l'emporte.
##
## La simulation (vitesses, distances, éliminations) tourne sur le serveur ; les coureurs sont
## répliqués par leur MultiplayerSynchronizer.

const RUNNER_SCENE: PackedScene = preload("res://src/minigames/pursuit_ring/runner/pursuit_runner.tscn")

## Rayon de la ligne de course (mètres).
const TRACK_RADIUS: float = 8.0
const CIRCUMFERENCE: float = TAU * TRACK_RADIUS
const TIME_LIMIT: float = 60.0
## En dessous de cette distance, le poursuivant est affiché en rouge.
const DANGER_GAP: float = 5.0
## Souffle d'un fantôme (coureur éjecté) : le coureur touché trébuche (comme un faux pas).
const GHOST_STUMBLE: float = 0.6

const COLOR_OK := Color(0.45, 1.0, 0.55)
const COLOR_DANGER := Color(1.0, 0.35, 0.35)
const KEY_IDLE := Color(0.22, 0.16, 0.42)
const KEY_NEXT := Color(1.0, 0.78, 0.22)

@export_group("Rules")
## Gain de vitesse (m/s) à chaque appui alterné.
@export var step_gain: float = 0.55
## Freinage naturel (fraction de la vitesse perdue par seconde, exponentiel).
@export var drag: float = 0.9
@export var max_speed: float = 8.5
## Durée d'un faux pas (même touche deux fois) et vitesse conservée.
@export var stumble_time: float = 0.45
@export var stumble_keep: float = 0.4
## Distance à laquelle on attrape le coureur de devant.
@export var catch_gap: float = 0.9
## Aspiration : bonus de vitesse quand la cible est à moins de [member draft_range] mètres.
@export var draft_range: float = 6.0
@export var draft_bonus: float = 0.12

var _runners: Dictionary[int, PursuitRunner] = {}
var _finishing: bool = false
var _shake: float = 0.0
var _camera_rest: Transform3D

# Affichage du joueur local.
var _using_pad: bool = false
var _expected_action: int = -1
var _key_caps: Array[PanelContainer] = []
var _key_labels: Array[Label] = []
var _speed_bar: ProgressBar
var _target_label: Label
var _chaser_label: Label
var _status_label: Label
var _local_stumbling: bool = false

@onready var _runners_root: Node3D = $Runners
@onready var _marks_root: Node3D = $StartMarks
@onready var _spawner: MultiplayerSpawner = $RunnerSpawner
@onready var _camera: Camera3D = $Camera3D
@onready var _timer_label: Label = %TimerLabel
@onready var _feed_label: Label = %FeedLabel
@onready var _mash_panel: PanelContainer = %MashPanel
@onready var _catch_sound: AudioStreamPlayer = $CatchSound
@onready var _stumble_sound: AudioStreamPlayer = $StumbleSound


## Point de la ligne de course à [param along] mètres de l'origine (sens de course).
static func point_on_track(along: float) -> Vector3:
	var angle := along / TRACK_RADIUS + PI * 0.5
	return Vector3(cos(angle) * TRACK_RADIUS, 0.0, sin(angle) * TRACK_RADIUS)


func _on_setup() -> void:
	($Scenery as PursuitRingScenery).build()
	_spawner.spawn_function = _spawn_runner
	_camera.look_at_from_position(Vector3(0.0, 27.0, 12.2), Vector3(0.0, 0.0, 0.6))
	_camera.v_offset = 1.3 # Laisse la place au tableau des scores en haut.
	_camera_rest = _camera.transform
	_feed_label.text = ""
	_timer_label.text = str(ceili(TIME_LIMIT))
	_build_mash_panel()


func _on_server_spawn() -> void:
	for index in players.size():
		_spawner.spawn({ "peer_id": players[index].peer_id, "slot": index, "count": players.size() })


func _on_begin() -> void:
	_set_controls_enabled(true)


func _on_stop() -> void:
	_set_controls_enabled(false)


func _on_server_player_left(peer_id: int) -> void:
	var runner: PursuitRunner = _runners.get(peer_id)
	if runner:
		_runners.erase(peer_id)
		runner.queue_free()
	_server_check_winner()


func _on_server_despawn() -> void:
	for runner in _runners_root.get_children():
		runner.queue_free()


# --- Apparition --------------------------------------------------------------------------

## Exécutée sur tous les pairs avec les mêmes données → même résultat partout.
func _spawn_runner(data: Dictionary) -> Node:
	var peer_id: int = data.peer_id
	var info := get_player_info(peer_id)
	var offset := CIRCUMFERENCE * float(data.slot) / float(data.count)
	var runner: PursuitRunner = RUNNER_SCENE.instantiate()
	runner.name = "Runner_%d" % peer_id
	runner.configure(peer_id, info, data.slot, offset, self)
	_runners[peer_id] = runner
	runner.tree_exiting.connect(func() -> void: _runners.erase(peer_id))
	_add_start_mark(offset, info.color if info else Color.WHITE)
	if multiplayer.is_server():
		(runner.get_node(^"Input") as PlayerInput).action_pressed.connect(func(action: StringName) -> void:
			_server_on_action(runner, action))
		if info and info.is_bot:
			var brain := PursuitBotBrain.new()
			brain.name = "BotBrain"
			brain.setup(runner, self, info.bot_difficulty)
			runner.add_child(brain)
	return runner


## Bande à la couleur du joueur sur la piste, à sa position de départ.
func _add_start_mark(offset: float, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3(2.5, 0.02, 0.4)
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 0.4
	mesh.material = material
	var mark := MeshInstance3D.new()
	mark.mesh = mesh
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mark.position = point_on_track(offset) + Vector3.UP * 0.04
	mark.rotation.y = -(offset / TRACK_RADIUS + PI * 0.5)
	_marks_root.add_child(mark)


func _set_controls_enabled(enabled: bool) -> void:
	for runner: PursuitRunner in _runners.values():
		if is_instance_valid(runner):
			runner.controls_enabled = enabled


# --- Simulation (serveur) ----------------------------------------------------------------

func _server_on_action(runner: PursuitRunner, action: StringName) -> void:
	if not is_running or not runner.controls_enabled or runner.is_out or runner.stumble_left > 0.0:
		return
	if action == runner.last_action:
		# Faux pas : la même touche deux fois de suite.
		runner.stumble_left = stumble_time
		runner.stumbling = true
		runner.speed *= stumble_keep
		runner.last_action = &""
		return
	runner.last_action = action
	runner.speed = minf(runner.speed + step_gain, max_speed)


func _physics_process(delta: float) -> void:
	super(delta)
	if not is_running:
		return
	_timer_label.text = str(ceili(maxf(TIME_LIMIT - elapsed, 0.0)))
	if not multiplayer.is_server():
		return
	var alive := get_alive_runners()
	for runner in alive:
		if runner.stumble_left > 0.0:
			runner.stumble_left -= delta
			if runner.stumble_left <= 0.0:
				runner.stumbling = false
		runner.speed *= exp(-drag * delta)
		var boost := 1.0
		var gap := gap_to_target(runner)
		if gap < draft_range:
			boost += draft_bonus * (1.0 - gap / draft_range)
		runner.distance += runner.speed * boost * delta
	for runner in alive:
		if runner.is_out:
			continue
		var target := _target_of(runner)
		if target and gap_to_target(runner) <= catch_gap:
			target.is_out = true
			target.speed = 0.0
			_rpc_caught.rpc(runner.peer_id, target.peer_id)
			server_make_ghost(target.peer_id, target.global_position)
	_server_check_winner()
	if elapsed >= TIME_LIMIT and not _finishing:
		_finishing = true
		server_finish(_furthest_runner())


func _server_check_winner() -> void:
	if not is_running or _finishing:
		return
	var alive := get_alive_runners()
	if alive.size() <= 1:
		_finishing = true
		server_finish(alive[0].peer_id if alive.size() == 1 else DRAW)


func _furthest_runner() -> int:
	var best_peer := DRAW
	var best := -1.0
	for runner in get_alive_runners():
		if runner.distance > best + 0.01:
			best = runner.distance
			best_peer = runner.peer_id
		elif absf(runner.distance - best) <= 0.01:
			best_peer = DRAW
	return best_peer


# --- Requêtes (tous les pairs ; utilisées par les IA et l'affichage) ----------------------

## Coureurs encore en piste, dans l'ordre de départ autour du cercle.
func get_alive_runners() -> Array[PursuitRunner]:
	var list: Array[PursuitRunner] = []
	for runner: PursuitRunner in _runners.values():
		if is_instance_valid(runner) and not runner.is_queued_for_deletion() and not runner.is_out:
			list.append(runner)
	list.sort_custom(func(a: PursuitRunner, b: PursuitRunner) -> bool: return a.slot < b.slot)
	return list


## Distance (mètres) jusqu'au coureur de devant ; INF s'il n'y en a pas.
func gap_to_target(runner: PursuitRunner) -> float:
	var target := _target_of(runner)
	return _gap(runner, target) if target else INF


## Distance (mètres) du coureur de derrière ; INF s'il n'y en a pas.
func gap_to_chaser(runner: PursuitRunner) -> float:
	var chaser := _chaser_of(runner)
	return _gap(chaser, runner) if chaser else INF


func _target_of(runner: PursuitRunner) -> PursuitRunner:
	var alive := get_alive_runners()
	var index := alive.find(runner)
	if index < 0 or alive.size() < 2:
		return null
	return alive[(index + 1) % alive.size()]


func _chaser_of(runner: PursuitRunner) -> PursuitRunner:
	var alive := get_alive_runners()
	var index := alive.find(runner)
	if index < 0 or alive.size() < 2:
		return null
	return alive[(index - 1 + alive.size()) % alive.size()]


func _gap(back: PursuitRunner, front: PursuitRunner) -> float:
	var gap := fposmod((front.start_offset + front.distance) - (back.start_offset + back.distance), CIRCUMFERENCE)
	# Juste après un dépassement (impossible en principe : on est attrapé avant), l'écart
	# « boucle » presque à un tour complet.
	return 0.0 if gap > CIRCUMFERENCE - catch_gap else gap


# --- Effets (tous les pairs) -------------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _rpc_caught(catcher_id: int, caught_id: int) -> void:
	var catcher := get_player_info(catcher_id)
	var caught := get_player_info(caught_id)
	_feed_label.text = tr(&"PURSUIT_CAUGHT") % [catcher.display_name if catcher else "?", caught.display_name if caught else "?"]
	_feed_label.modulate = catcher.color.lightened(0.35) if catcher else Color.WHITE
	_pop(_feed_label)
	_catch_sound.play()
	_shake = 0.35
	if caught_id == multiplayer.get_unique_id():
		Settings.vibrate(0.8, 0.6, 0.4)
	elif catcher_id == multiplayer.get_unique_id():
		Settings.vibrate(0.4, 0.2, 0.2)


func _process(delta: float) -> void:
	if _shake > 0.0:
		_shake = maxf(_shake - delta, 0.0)
		var strength := _shake * 0.6
		_camera.transform = _camera_rest.translated(Vector3(randf_range(-1, 1), randf_range(-1, 1), 0.0) * strength)
	else:
		_camera.transform = _camera_rest
	_update_local_hud()


# --- Interface du joueur local -----------------------------------------------------------

func _input(event: InputEvent) -> void:
	var pad_event := event is InputEventJoypadButton \
			or (event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.5)
	if pad_event != _using_pad and (pad_event or event is InputEventKey or event is InputEventMouseButton):
		_using_pad = pad_event
		_refresh_key_labels()
	if not is_running or PlayerInput.blocked:
		return
	for i in PlayerInput.ACTIONS.size():
		if event.is_action_pressed(PlayerInput.ACTIONS[i], false, true):
			_expected_action = 1 - i
			_bump_key(i)


func _build_mash_panel() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 8)
	_mash_panel.add_child(box)
	var keys := HBoxContainer.new()
	keys.alignment = BoxContainer.ALIGNMENT_CENTER
	keys.add_theme_constant_override(&"separation", 18)
	box.add_child(keys)
	for i in PlayerInput.ACTIONS.size():
		var cap := PanelContainer.new()
		cap.custom_minimum_size = Vector2(140, 64)
		var style := StyleBoxFlat.new()
		style.bg_color = KEY_IDLE
		style.set_corner_radius_all(14)
		style.set_border_width_all(4)
		style.border_color = Color(1, 1, 1, 0.25)
		style.shadow_color = Color(0, 0, 0, 0.35)
		style.shadow_offset = Vector2(0, 5)
		style.shadow_size = 1
		cap.add_theme_stylebox_override(&"panel", style)
		var label := Label.new()
		label.theme_type_variation = &"HeaderSmall"
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		cap.add_child(label)
		keys.add_child(cap)
		_key_caps.append(cap)
		_key_labels.append(label)
		cap.resized.connect(func() -> void: cap.pivot_offset = cap.size * 0.5)
	_speed_bar = ProgressBar.new()
	_speed_bar.custom_minimum_size = Vector2(320, 16)
	_speed_bar.show_percentage = false
	_speed_bar.max_value = max_speed
	var fill := StyleBoxFlat.new()
	fill.bg_color = KEY_NEXT
	fill.set_corner_radius_all(8)
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0, 0, 0, 0.35)
	back.set_corner_radius_all(8)
	_speed_bar.add_theme_stylebox_override(&"fill", fill)
	_speed_bar.add_theme_stylebox_override(&"background", back)
	box.add_child(_speed_bar)
	_status_label = _hud_label(box, 22)
	_target_label = _hud_label(box, 18)
	_chaser_label = _hud_label(box, 18)
	_refresh_key_labels()
	_mash_panel.visible = false


func _hud_label(parent: Control, font_size: int) -> Label:
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.add_theme_font_size_override(&"font_size", font_size)
	parent.add_child(label)
	return label


func _refresh_key_labels() -> void:
	for i in _key_labels.size():
		var slot := InputBindings.Slot.GAMEPAD if _using_pad else InputBindings.Slot.PRIMARY
		_key_labels[i].text = InputBindings.code_to_display(InputBindings.get_binding(PlayerInput.ACTIONS[i], slot))


func _bump_key(index: int) -> void:
	var cap := _key_caps[index]
	cap.scale = Vector2.ONE * 0.88
	cap.create_tween().tween_property(cap, ^"scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK)


func _update_local_hud() -> void:
	var runner: PursuitRunner = _runners.get(multiplayer.get_unique_id())
	if runner == null or not is_instance_valid(runner):
		_mash_panel.visible = false
		return
	_mash_panel.visible = true
	_speed_bar.value = runner.speed
	for i in _key_caps.size():
		var style := _key_caps[i].get_theme_stylebox(&"panel") as StyleBoxFlat
		var next := not runner.is_out and (_expected_action == -1 or _expected_action == i)
		style.bg_color = KEY_NEXT if next else KEY_IDLE
		_key_labels[i].modulate = Color(0.12, 0.07, 0.25) if next else Color(1, 1, 1, 0.55)
	if runner.stumbling != _local_stumbling:
		_local_stumbling = runner.stumbling
		if _local_stumbling:
			_stumble_sound.play()
			_expected_action = -1
	if runner.is_out:
		_status_label.text = tr(&"PURSUIT_YOU_OUT")
		_status_label.modulate = COLOR_DANGER
		_target_label.text = ""
		_chaser_label.text = ""
		return
	if runner.stumbling:
		_status_label.text = tr(&"PURSUIT_STUMBLE")
		_status_label.modulate = COLOR_DANGER
	else:
		_status_label.text = tr(&"PURSUIT_ALTERNATE")
		_status_label.modulate = Color.WHITE
	var target := _target_of(runner)
	var chaser := _chaser_of(runner)
	if chaser == target:
		chaser = null # En duel, la cible est aussi le poursuivant.
	_target_label.text = tr(&"PURSUIT_TARGET") % [target.player_name, gap_to_target(runner)] if target else ""
	_target_label.modulate = COLOR_OK
	_chaser_label.text = tr(&"PURSUIT_CHASER") % [chaser.player_name, gap_to_chaser(runner)] if chaser else ""
	_chaser_label.modulate = COLOR_DANGER if chaser and gap_to_chaser(runner) < DANGER_GAP else Color(1, 1, 1, 0.7)


func _pop(control: Control) -> void:
	control.pivot_offset = control.size * 0.5
	control.scale = Vector2.ONE * 1.4
	create_tween().tween_property(control, ^"scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)


# --- Fantômes farceurs ---------------------------------------------------------------------

func ghosts_enabled() -> bool:
	return true


func ghost_bounds() -> Rect2:
	var reach := TRACK_RADIUS + 1.5
	return Rect2(-reach, -reach, reach * 2.0, reach * 2.0)


func ghost_blast_radius() -> float:
	return 1.8


func ghost_targets() -> Array[Vector3]:
	var targets: Array[Vector3] = []
	for runner in get_alive_runners():
		targets.append(runner.global_position)
	return targets


## Souffle : les coureurs sous le fantôme trébuchent et perdent leur élan.
func _server_ghost_blast(_ghost_peer_id: int, at: Vector3) -> void:
	for runner in get_alive_runners():
		var flat := Vector2(runner.global_position.x - at.x, runner.global_position.z - at.z)
		if flat.length() <= ghost_blast_radius():
			runner.stumble_left = GHOST_STUMBLE
			runner.stumbling = true
			runner.speed *= stumble_keep
			runner.last_action = &""
