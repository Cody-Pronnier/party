class_name EchoLoop
extends Minigame
## Mini-jeu « Échos ».
##
## Toutes les [constant LOOP_TIME] s, chaque joueur encore en jeu laisse un écho : un fantôme qui
## rejoue en boucle son trajet des [constant LOOP_TIME] dernières secondes. Toucher un écho
## (y compris le sien) élimine. À chaque boucle, tous les échos repartent de leur point de départ
## (annoncé [constant WARN_TIME] s avant) et restent inoffensifs [constant ARM_TIME] s.
## Ramasser un orbe efface son plus vieil écho. Après [constant OVERTIME_AT] s, les échos
## grossissent. Dernier joueur en jeu = vainqueur.
##
## Le serveur enregistre les trajets et détecte les contacts ; chaque écho est envoyé une seule
## fois par RPC (ses positions échantillonnées), puis chaque pair le rejoue lui-même.

const RUNNER_SCENE: PackedScene = preload("res://src/minigames/echo_loop/runner/echo_runner.tscn")

const ARENA_HALF := Vector2(8.0, 5.5)
const LOOP_TIME: float = 8.0
const SAMPLE_RATE: float = 15.0
const SAMPLES_PER_LOOP: int = 120
const WARN_TIME: float = 1.5
const ARM_TIME: float = 0.6
## Distance (entre centres) en dessous de laquelle un écho élimine.
const HIT_DISTANCE: float = 0.62
const OVERTIME_AT: float = 64.0
const OVERTIME_GROWTH: float = 0.04 ## Mètres de portée en plus par seconde.
const ORB_DELAY: float = 3.5
const ORB_STOP_AT: float = 64.0
const ORB_PICK_DISTANCE: float = 0.75
const GHOST_PUSH: float = 11.0

var _rng := RandomNumberGenerator.new()
var _runners: Dictionary[int, EchoRunner] = {}
var _finishing: bool = false

# Serveur.
var _history: Dictionary[int, PackedVector2Array] = {}
var _next_boundary: float = LOOP_TIME
var _warned: bool = false
var _next_echo_id: int = 1
var _orb_wait: float = ORB_DELAY
var _overtime_announced: bool = false

# Tous les pairs.
var _echoes: Dictionary[int, Dictionary] = {} ## id → { peer, samples, start }
var _ghosts: Dictionary[int, EchoGhost] = {}
var orb_active: bool = false
var orb_position: Vector2 = Vector2.ZERO
var _orb_node: Node3D
var _loop_number: int = 1
var _cards: Dictionary[int, Dictionary] = {}
var _camera_origin: Vector3
var _shake_tween: Tween

@onready var _props: Node3D = $Props
@onready var _runners_root: Node3D = $Runners
@onready var _spawner: MultiplayerSpawner = $RunnerSpawner
@onready var _camera: Camera3D = $Camera3D
@onready var _timer_card: PanelContainer = %TimerCard
@onready var _dial: EchoDial = %Dial
@onready var _loop_label: Label = %LoopLabel
@onready var _loop_caption: Label = %LoopCaption
@onready var _feed_label: Label = %FeedLabel
@onready var _cards_row: HBoxContainer = %CardsRow
@onready var _loop_sound: AudioStreamPlayer = $LoopSound
@onready var _warn_sound: AudioStreamPlayer = $WarnSound
@onready var _dash_sound: AudioStreamPlayer = $DashSound
@onready var _orb_sound: AudioStreamPlayer = $OrbSound
@onready var _out_sound: AudioStreamPlayer = $OutSound


func _on_setup() -> void:
	_rng.randomize()
	_spawner.spawn_function = _spawn_runner
	_feed_label.text = ""
	_camera.look_at_from_position(Vector3(0.0, 15.5, 10.0), Vector3(0.0, 0.0, 0.9))
	_build_arena()
	($Scenery as EchoLoopScenery).build(ARENA_HALF, ($WorldEnvironment as WorldEnvironment).environment)
	_style_timer_card()
	_build_cards()
	_update_hud()


func _on_server_spawn() -> void:
	for index in players.size():
		_spawner.spawn({ "peer_id": players[index].peer_id, "index": index, "count": players.size() })


func _on_begin() -> void:
	_set_controls_enabled(true)


func _on_stop() -> void:
	_set_controls_enabled(false)


func _on_server_player_left(peer_id: int) -> void:
	var runner: EchoRunner = _runners.get(peer_id)
	if runner:
		runner.queue_free()
	_runners.erase(peer_id)
	_server_check_end()


func _on_server_despawn() -> void:
	for runner in _runners_root.get_children():
		runner.queue_free()


func _physics_process(delta: float) -> void:
	super(delta)
	if not is_running or not multiplayer.is_server():
		return
	_server_record()
	_server_loop()
	_server_orbs(delta)
	_server_hits()
	if not _overtime_announced and elapsed >= OVERTIME_AT:
		_overtime_announced = true
		_rpc_overtime.rpc()
	_server_check_end()


func _process(_delta: float) -> void:
	_update_hud()
	_refresh_cards()


# --- Requêtes (utilisées aussi par les IA) -----------------------------------------------

func get_runners() -> Array[EchoRunner]:
	var result: Array[EchoRunner] = []
	result.assign(_runners.values())
	return result


## Position d'un écho à l'instant [param t] (temps de la manche).
func echo_position(echo: Dictionary, t: float) -> Vector2:
	var phase := fposmod(maxf(t - float(echo.start), 0.0), LOOP_TIME) * SAMPLE_RATE
	return _sample(echo.samples, phase)


## Un écho est inoffensif pendant [constant ARM_TIME] s à chaque (ré)apparition.
func is_armed(echo: Dictionary, t: float) -> bool:
	return t >= float(echo.start) and fposmod(t - float(echo.start), LOOP_TIME) >= ARM_TIME


## Distance de contact à l'instant [param t] (les échos grossissent en prolongation).
func hit_distance(t: float) -> float:
	return HIT_DISTANCE + maxf(t - OVERTIME_AT, 0.0) * OVERTIME_GROWTH


## (Serveur) Positions des échos dangereux à l'instant [param t], y compris ceux qui
## apparaîtront à la prochaine boucle (leur trajet est déjà enregistré).
func danger_points(t: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for echo: Dictionary in _echoes.values():
		if is_armed(echo, t):
			points.append(echo_position(echo, t))
	if t >= _next_boundary + ARM_TIME and t < _next_boundary + LOOP_TIME:
		var recorded := t - LOOP_TIME
		for peer_id: int in _runners:
			if not _runners[peer_id].is_out and _history.has(peer_id):
				points.append(_sample(_history[peer_id], recorded * SAMPLE_RATE))
	return points


func echo_count(peer_id: int) -> int:
	var count := 0
	for echo: Dictionary in _echoes.values():
		if echo.peer == peer_id:
			count += 1
	return count


func next_boundary_in() -> float:
	return LOOP_TIME - fposmod(elapsed, LOOP_TIME)


static func _sample(samples: PackedVector2Array, index: float) -> Vector2:
	if samples.is_empty():
		return Vector2.ZERO
	var i := clampi(int(index), 0, samples.size() - 1)
	if i >= samples.size() - 1:
		return samples[i]
	return samples[i].lerp(samples[i + 1], clampf(index - i, 0.0, 1.0))


# --- Serveur -----------------------------------------------------------------------------

func _server_record() -> void:
	var wanted := int(elapsed * SAMPLE_RATE) + 1
	for peer_id: int in _runners:
		var runner := _runners[peer_id]
		if runner.is_out:
			continue
		var samples: PackedVector2Array = _history.get(peer_id, PackedVector2Array())
		while samples.size() < wanted:
			samples.append(runner.flat_position())
		_history[peer_id] = samples


func _server_loop() -> void:
	if not _warned and elapsed >= _next_boundary - WARN_TIME:
		_warned = true
		var peers := PackedInt32Array()
		var starts := PackedVector2Array()
		for peer_id: int in _runners:
			if not _runners[peer_id].is_out and _history.has(peer_id):
				peers.append(peer_id)
				starts.append(_sample(_history[peer_id], (_next_boundary - LOOP_TIME) * SAMPLE_RATE))
		_rpc_warn_loop.rpc(peers, starts)
	if elapsed < _next_boundary:
		return
	var first := int(roundf((_next_boundary - LOOP_TIME) * SAMPLE_RATE))
	for peer_id: int in _runners:
		if _runners[peer_id].is_out or not _history.has(peer_id):
			continue
		var history := _history[peer_id]
		var samples := history.slice(first, first + SAMPLES_PER_LOOP)
		while samples.size() < SAMPLES_PER_LOOP:
			samples.append(history[history.size() - 1])
		_rpc_echo.rpc(_next_echo_id, peer_id, samples, _next_boundary)
		_next_echo_id += 1
	_next_boundary += LOOP_TIME
	_warned = false
	_rpc_new_loop.rpc(int(roundf(_next_boundary / LOOP_TIME)))


func _server_orbs(delta: float) -> void:
	if orb_active:
		for runner: EchoRunner in _runners.values():
			if runner.is_out or runner.flat_position().distance_to(orb_position) > ORB_PICK_DISTANCE:
				continue
			var oldest := -1
			for id: int in _echoes:
				if _echoes[id].peer == runner.peer_id and (oldest < 0 or id < oldest):
					oldest = id
			_rpc_take_orb.rpc(runner.peer_id, oldest)
			_orb_wait = ORB_DELAY
			return
		return
	if elapsed >= ORB_STOP_AT or elapsed < LOOP_TIME * 0.5:
		return
	_orb_wait -= delta
	if _orb_wait > 0.0:
		return
	var best := Vector2.ZERO
	var best_score := -INF
	var hazards := danger_points(elapsed)
	for attempt in 24:
		var candidate := Vector2(_rng.randf_range(-1.0, 1.0) * (ARENA_HALF.x - 1.0),
				_rng.randf_range(-1.0, 1.0) * (ARENA_HALF.y - 1.0))
		var score := INF
		for runner: EchoRunner in _runners.values():
			if not runner.is_out:
				score = minf(score, candidate.distance_to(runner.flat_position()))
		for point in hazards:
			score = minf(score, candidate.distance_to(point) * 1.5)
		if score > best_score:
			best_score = score
			best = candidate
	_rpc_orb.rpc(best)


func _server_hits() -> void:
	var reach := hit_distance(elapsed)
	for runner: EchoRunner in _runners.values():
		if runner.is_out:
			continue
		var here := runner.flat_position()
		for echo: Dictionary in _echoes.values():
			if is_armed(echo, elapsed) and here.distance_to(echo_position(echo, elapsed)) < reach:
				runner.eliminate()
				_rpc_eliminated.rpc(runner.peer_id, echo.peer)
				server_make_ghost(runner.peer_id, runner.global_position)
				break


func _alive() -> Array[int]:
	var alive: Array[int] = []
	for peer_id: int in _runners:
		if not _runners[peer_id].is_out:
			alive.append(peer_id)
	return alive


func _server_check_end() -> void:
	if not is_running or _finishing:
		return
	var alive := _alive()
	if alive.size() <= 1 and players.size() > 1:
		_finishing = true
		var winner := alive[0] if alive.size() == 1 else DRAW
		get_tree().create_timer(0.8).timeout.connect(server_finish.bind(winner))


# --- Apparition --------------------------------------------------------------------------

func _spawn_runner(data: Dictionary) -> Node:
	var peer_id: int = data.peer_id
	var info := get_player_info(peer_id)
	var runner: EchoRunner = RUNNER_SCENE.instantiate()
	runner.name = "Runner_%d" % peer_id
	var angle := TAU * float(data.index) / maxf(float(data.count), 1.0) + PI * 0.25
	var spawn := Vector3(cos(angle) * (ARENA_HALF.x - 2.2), 0.0, sin(angle) * (ARENA_HALF.y - 1.8))
	runner.configure(peer_id, info, spawn)
	runner.game = self
	_runners[peer_id] = runner
	runner.tree_exiting.connect(func() -> void: _runners.erase(peer_id))
	if multiplayer.is_server() and info and info.is_bot:
		var brain := EchoBotBrain.new()
		brain.name = "BotBrain"
		brain.setup(runner, self, info.bot_difficulty)
		runner.add_child(brain)
	return runner


func _set_controls_enabled(enabled: bool) -> void:
	for runner: EchoRunner in _runners.values():
		if not runner.is_out:
			runner.controls_enabled = enabled


## Appelé (tous les pairs) quand un joueur déclenche un dash.
func on_runner_dashed(runner: EchoRunner) -> void:
	_dash_sound.pitch_scale = randf_range(1.2, 1.4)
	_dash_sound.play()
	_spawn_afterimage(runner.position, runner.player_color)


# --- Événements (tous les pairs) ---------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _rpc_warn_loop(peers: PackedInt32Array, starts: PackedVector2Array) -> void:
	for echo: Dictionary in _echoes.values():
		var info := get_player_info(echo.peer)
		_spawn_start_marker(echo.samples[0], info.color if info else Color.WHITE)
	for i in peers.size():
		var info := get_player_info(peers[i])
		_spawn_start_marker(starts[i], info.color if info else Color.WHITE, true)
	_warn_sound.play()


@rpc("authority", "call_local", "reliable")
func _rpc_echo(id: int, peer_id: int, samples: PackedVector2Array, start: float) -> void:
	var echo := { "peer": peer_id, "samples": samples, "start": start }
	_echoes[id] = echo
	var info := get_player_info(peer_id)
	var color := info.color if info else Color.WHITE
	var ghost := EchoGhost.new(self, echo, color, info.character if info else 0)
	ghost.name = "Echo_%d" % id
	_props.add_child(ghost)
	_ghosts[id] = ghost
	_spawn_path_preview(samples, color)
	_pulse_card(peer_id)


@rpc("authority", "call_local", "reliable")
func _rpc_new_loop(loop_number: int) -> void:
	_loop_number = loop_number
	_loop_sound.play()
	($Scenery as EchoLoopScenery).pulse()
	_shake(0.12)
	_show_feed(tr(&"ECHO_NEW") % loop_number, Color(0.6, 0.9, 1.0))
	Settings.vibrate(0.2, 0.3, 0.12)


@rpc("authority", "call_local", "reliable")
func _rpc_orb(at: Vector2) -> void:
	orb_active = true
	orb_position = at
	_orb_node = _make_orb()
	_orb_node.position = Vector3(at.x, 0.0, at.y)
	_props.add_child(_orb_node)


@rpc("authority", "call_local", "reliable")
func _rpc_take_orb(peer_id: int, erased_echo: int) -> void:
	orb_active = false
	if _orb_node:
		var node := _orb_node
		_orb_node = null
		var tween := node.create_tween()
		tween.tween_property(node, ^"scale", Vector3.ONE * 1.8, 0.1)
		tween.tween_property(node, ^"scale", Vector3.ZERO, 0.15)
		tween.tween_callback(node.queue_free)
	if erased_echo >= 0:
		_echoes.erase(erased_echo)
		var ghost: EchoGhost = _ghosts.get(erased_echo)
		_ghosts.erase(erased_echo)
		if ghost:
			var fade := ghost.create_tween()
			fade.tween_property(ghost, ^"scale", Vector3(1.6, 0.05, 1.6), 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
			fade.tween_callback(ghost.queue_free)
	if peer_id == multiplayer.get_unique_id():
		_orb_sound.play()
		_show_feed(tr(&"ECHO_ORB") if erased_echo >= 0 else tr(&"ECHO_ORB_NONE"), Color(0.75, 1.0, 0.6))
	_pulse_card(peer_id)


@rpc("authority", "call_local", "reliable")
func _rpc_overtime() -> void:
	_show_feed(tr(&"ECHO_OVERTIME"), Color(1.0, 0.55, 0.45))
	_warn_sound.play()


@rpc("authority", "call_local", "reliable")
func _rpc_eliminated(peer_id: int, by_peer: int) -> void:
	var info := get_player_info(peer_id)
	var victim := info.display_name if info else "?"
	var text: String
	if by_peer == peer_id:
		text = tr(&"ECHO_SELF_OUT") % victim
	else:
		var killer := get_player_info(by_peer)
		text = tr(&"ECHO_OUT") % [victim, killer.display_name if killer else "?"]
	_show_feed(text, Color(1.0, 0.6, 0.5))
	_out_sound.play()
	_shake(0.2)
	if peer_id == multiplayer.get_unique_id():
		Settings.vibrate(0.9, 0.9, 0.4)


# --- Visuels -----------------------------------------------------------------------------

func _build_arena() -> void:
	var floor_mesh := BoxMesh.new()
	floor_mesh.size = Vector3(ARENA_HALF.x * 2.0, 0.4, ARENA_HALF.y * 2.0)
	var floor_material := ShaderMaterial.new()
	floor_material.shader = preload("res://src/minigames/echo_loop/echo_floor.gdshader")
	floor_material.set_shader_parameter(&"half_size", ARENA_HALF)
	floor_mesh.material = floor_material
	var floor_instance := MeshInstance3D.new()
	floor_instance.mesh = floor_mesh
	floor_instance.position.y = -0.2
	add_child(floor_instance)

	var rim_material := StandardMaterial3D.new()
	rim_material.albedo_color = Color(0.42, 0.3, 0.96)
	rim_material.roughness = 0.6
	var glow_material := StandardMaterial3D.new()
	glow_material.albedo_color = Color(0.31, 0.85, 1.0)
	glow_material.emission_enabled = true
	glow_material.emission = Color(0.31, 0.85, 1.0)
	glow_material.emission_energy_multiplier = 1.6
	var thickness := 0.6
	for side in 4:
		var horizontal := side < 2
		var length := ARENA_HALF.x * 2.0 + thickness * 2.0 if horizontal else ARENA_HALF.y * 2.0
		var rim := MeshInstance3D.new()
		var rim_mesh := BoxMesh.new()
		rim_mesh.size = Vector3(length, 0.7, thickness) if horizontal else Vector3(thickness, 0.7, length)
		rim_mesh.material = rim_material
		rim.mesh = rim_mesh
		var glow := MeshInstance3D.new()
		var glow_mesh := BoxMesh.new()
		glow_mesh.size = Vector3(rim_mesh.size.x, 0.08, rim_mesh.size.z)
		glow_mesh.material = glow_material
		glow.mesh = glow_mesh
		glow.position.y = 0.38
		rim.add_child(glow)
		var side_sign := -1.0 if side % 2 == 0 else 1.0
		if horizontal:
			rim.position = Vector3(0.0, 0.0, side_sign * (ARENA_HALF.y + thickness * 0.5))
		else:
			rim.position = Vector3(side_sign * (ARENA_HALF.x + thickness * 0.5), 0.0, 0.0)
		add_child(rim)


func _make_orb() -> Node3D:
	var root := Node3D.new()
	var core := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.28
	sphere.height = 0.56
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.75, 1.0, 0.55)
	material.emission_enabled = true
	material.emission = Color(0.55, 1.0, 0.4)
	material.emission_energy_multiplier = 2.0
	sphere.material = material
	core.mesh = sphere
	core.position.y = 0.6
	root.add_child(core)
	var halo := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.42
	torus.outer_radius = 0.52
	var halo_material := StandardMaterial3D.new()
	halo_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	halo_material.albedo_color = Color(0.7, 1.0, 0.5)
	torus.material = halo_material
	halo.mesh = torus
	halo.position.y = 0.05
	root.add_child(halo)
	var bob := root.create_tween().set_loops()
	bob.tween_property(core, ^"position:y", 0.85, 0.5).set_trans(Tween.TRANS_SINE)
	bob.tween_property(core, ^"position:y", 0.6, 0.5).set_trans(Tween.TRANS_SINE)
	var pulse := root.create_tween().set_loops()
	pulse.tween_property(halo, ^"scale", Vector3.ONE * 1.25, 0.5).set_trans(Tween.TRANS_SINE)
	pulse.tween_property(halo, ^"scale", Vector3.ONE, 0.5).set_trans(Tween.TRANS_SINE)
	root.scale = Vector3.ZERO
	root.create_tween().tween_property(root, ^"scale", Vector3.ONE, 0.3).set_trans(Tween.TRANS_BACK)
	return root


## Cercle pulsant (+ colonne de lumière pour un nouvel écho) là où un écho va (ré)apparaître.
func _spawn_start_marker(at: Vector2, color: Color, is_new: bool = false) -> void:
	var root := Node3D.new()
	root.position = Vector3(at.x, 0.0, at.y)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(color.lightened(0.3), 0.85)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.42
	torus.outer_radius = 0.55
	torus.material = material
	ring.mesh = torus
	ring.position.y = 0.06
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)
	if is_new:
		var beam := MeshInstance3D.new()
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = 0.32
		cylinder.bottom_radius = 0.32
		cylinder.height = 3.0
		var beam_material := material.duplicate() as StandardMaterial3D
		beam_material.albedo_color = Color(color.lightened(0.4), 0.25)
		cylinder.material = beam_material
		beam.mesh = cylinder
		beam.position.y = 1.5
		beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(beam)
	_props.add_child(root)
	var pulse := root.create_tween().set_loops(4)
	pulse.tween_property(ring, ^"scale", Vector3.ONE * 1.35, 0.18)
	pulse.tween_property(ring, ^"scale", Vector3.ONE, 0.18)
	var life := root.create_tween()
	life.tween_interval(WARN_TIME + ARM_TIME * 0.5)
	life.tween_property(root, ^"scale", Vector3(1.0, 0.0, 1.0), 0.2)
	life.tween_callback(root.queue_free)


## Pointillés du trajet d'un nouvel écho, qui s'effacent en quelques secondes.
func _spawn_path_preview(samples: PackedVector2Array, color: Color) -> void:
	var dot := SphereMesh.new()
	dot.radius = 0.09
	dot.height = 0.06
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(color.lightened(0.3), 0.85)
	dot.material = material
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = dot
	var step := 3
	multimesh.instance_count = ceili(samples.size() / float(step))
	for i in multimesh.instance_count:
		var point := samples[mini(i * step, samples.size() - 1)]
		multimesh.set_instance_transform(i, Transform3D(Basis(), Vector3(point.x, 0.05, point.y)))
	var instance := MultiMeshInstance3D.new()
	instance.multimesh = multimesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_props.add_child(instance)
	var tween := instance.create_tween()
	tween.tween_interval(1.5)
	tween.tween_property(material, ^"albedo_color:a", 0.0, 1.5)
	tween.tween_callback(instance.queue_free)


func _spawn_afterimage(at: Vector3, color: Color) -> void:
	var puff := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.2
	torus.outer_radius = 0.35
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(color.lightened(0.4), 0.8)
	torus.material = material
	puff.mesh = torus
	puff.position = at + Vector3.UP * 0.06
	_props.add_child(puff)
	var tween := puff.create_tween().set_parallel()
	tween.tween_property(puff, ^"scale", Vector3.ONE * 2.6, 0.35)
	tween.tween_property(material, ^"albedo_color:a", 0.0, 0.35)
	tween.chain().tween_callback(puff.queue_free)


func _shake(strength: float) -> void:
	if _camera_origin == Vector3.ZERO:
		_camera_origin = _camera.position
	if _shake_tween and _shake_tween.is_valid():
		_shake_tween.kill()
	_shake_tween = create_tween()
	for i in 5:
		var offset := Vector3(randf_range(-1, 1), randf_range(-1, 1), 0.0) * strength * (1.0 - i / 5.0)
		_shake_tween.tween_property(_camera, ^"position", _camera_origin + offset, 0.035)
	_shake_tween.tween_property(_camera, ^"position", _camera_origin, 0.05)


func _update_hud() -> void:
	var left := next_boundary_in()
	_dial.progress = 1.0 - left / LOOP_TIME
	_dial.warning = left <= WARN_TIME
	_dial.set_seconds(ceili(left))
	_loop_label.text = tr(&"ECHO_LOOP") % _loop_number
	_loop_caption.text = tr(&"ECHO_OVERTIME_SHORT") if elapsed >= OVERTIME_AT else tr(&"ECHO_LOOP_CAPTION")


func _show_feed(text: String, color: Color) -> void:
	_feed_label.text = text
	_feed_label.modulate = color
	_feed_label.pivot_offset = _feed_label.size * 0.5
	_feed_label.scale = Vector2(1.3, 1.3)
	create_tween().tween_property(_feed_label, ^"scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)


func _style_timer_card() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.1, 0.1, 0.18, 0.88)
	box.border_color = Color(0.31, 0.85, 1.0)
	box.set_border_width_all(4)
	box.set_corner_radius_all(22)
	box.set_content_margin_all(10)
	box.content_margin_right = 22
	box.shadow_color = Color(0, 0, 0, 0.3)
	box.shadow_size = 6
	_timer_card.add_theme_stylebox_override(&"panel", box)


func _build_cards() -> void:
	for info in players:
		var card := PanelContainer.new()
		var box := StyleBoxFlat.new()
		box.bg_color = Color(0.1, 0.1, 0.18, 0.88)
		box.border_color = info.color
		box.border_width_top = 7
		box.set_corner_radius_all(18)
		box.set_content_margin_all(10)
		box.shadow_color = Color(0, 0, 0, 0.3)
		box.shadow_size = 6
		card.add_theme_stylebox_override(&"panel", box)
		card.custom_minimum_size = Vector2(190, 0)
		card.resized.connect(func() -> void: card.pivot_offset = card.size * 0.5)
		var column := VBoxContainer.new()
		column.alignment = BoxContainer.ALIGNMENT_CENTER
		column.add_theme_constant_override(&"separation", 2)
		card.add_child(column)
		var name_label := Label.new()
		name_label.text = info.display_name
		name_label.theme_type_variation = &"HeaderSmall"
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		name_label.add_theme_color_override(&"font_color", info.color.lightened(0.3))
		column.add_child(name_label)
		var stats := HBoxContainer.new()
		stats.alignment = BoxContainer.ALIGNMENT_CENTER
		stats.add_theme_constant_override(&"separation", 6)
		column.add_child(stats)
		var chips: Array[Label] = []
		var boxes: Array[StyleBoxFlat] = []
		for kind in 2:
			var chip := Label.new()
			chip.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			chip.add_theme_font_size_override(&"font_size", 20)
			chip.add_theme_constant_override(&"outline_size", 5)
			var chip_box := StyleBoxFlat.new()
			chip_box.bg_color = info.color.darkened(0.25) if kind == 0 else Color(0.18, 0.72, 0.42)
			chip_box.set_corner_radius_all(999)
			chip_box.content_margin_left = 10
			chip_box.content_margin_right = 10
			chip_box.content_margin_top = 1
			chip_box.content_margin_bottom = 2
			chip.add_theme_stylebox_override(&"normal", chip_box)
			stats.add_child(chip)
			chips.append(chip)
			boxes.append(chip_box)
		_cards_row.add_child(card)
		_cards[info.peer_id] = { "card": card, "chips": chips, "boxes": boxes }


func _refresh_cards() -> void:
	var echo_text := tr(&"ECHO_STAT_ECHOES")
	var dash_text := tr(&"ECHO_STAT_DASH")
	for peer_id: int in _cards:
		var entry: Dictionary = _cards[peer_id]
		var runner: EchoRunner = _runners.get(peer_id)
		if runner == null or not is_instance_valid(runner):
			continue
		var chips: Array[Label] = entry.chips
		var boxes: Array[StyleBoxFlat] = entry.boxes
		chips[0].text = "%s %d" % [echo_text, echo_count(peer_id)]
		chips[1].text = dash_text
		boxes[1].bg_color = Color(0.18, 0.72, 0.42) if runner.dash_ready else Color(0.3, 0.3, 0.4)
		chips[1].modulate.a = 1.0 if runner.dash_ready else 0.6
		(entry.card as Control).modulate = Color(1, 1, 1, 0.4) if runner.is_out else Color.WHITE


func _pulse_card(peer_id: int) -> void:
	var entry: Dictionary = _cards.get(peer_id, {})
	if entry.is_empty():
		return
	var card: PanelContainer = entry.card
	var tween := create_tween()
	tween.tween_property(card, ^"scale", Vector2(1.12, 1.12), 0.1)
	tween.tween_property(card, ^"scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)


# --- Fantômes farceurs ---------------------------------------------------------------------

func ghosts_enabled() -> bool:
	return true


func ghost_bounds() -> Rect2:
	return Rect2(-ARENA_HALF, ARENA_HALF * 2.0)


func ghost_blast_radius() -> float:
	return 2.0


func ghost_targets() -> Array[Vector3]:
	var targets: Array[Vector3] = []
	for runner: EchoRunner in _runners.values():
		if not runner.is_out:
			targets.append(runner.global_position)
	return targets


## Souffle : les coureurs proches sont projetés (peut-être sur un écho…).
func _server_ghost_blast(_ghost_peer_id: int, at: Vector3) -> void:
	for runner: EchoRunner in _runners.values():
		if runner.is_out:
			continue
		var flat := Vector2(runner.global_position.x - at.x, runner.global_position.z - at.z)
		if flat.length() <= ghost_blast_radius():
			runner.velocity = ghost_push_direction(at, runner.global_position) * GHOST_PUSH
