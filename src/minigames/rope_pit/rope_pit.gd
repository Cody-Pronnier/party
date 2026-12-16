class_name RopePit
extends Minigame
## Mini-jeu « Tire-Corde ».
##
## Tous les joueurs sont attachés par une corde au même anneau, au-dessus d'une fosse de lave au
## centre d'une plateforme ronde, chacun sur son rayon. Tirer (stick à l'opposé de l'anneau) entraîne l'anneau
## vers soi… et donc les autres joueurs vers lui : celui qui passe au-dessus de la fosse tombe.
## Tirer use l'endurance (épuisé = presque plus de force) ; le coup sec (action) donne une
## impulsion à l'anneau. Quand quelqu'un tombe, les survivants se répartissent de nouveau autour
## de la fosse. Dès [constant GROW_AT] s le bord de la fosse s'effrite (de plus en plus vite après
## [constant FAST_AT] s) : la fosse s'agrandit jusqu'à ce qu'il ne reste qu'un joueur. Dernier debout
## gagnant.
##
## Le serveur simule l'anneau et les contraintes de corde ; la position de l'anneau est
## répliquée par un MultiplayerSynchronizer, les joueurs par le leur.

const PULLER_SCENE: PackedScene = preload("res://src/minigames/rope_pit/puller/rope_puller.tscn")

const PLATFORM_RADIUS: float = 8.0
const PIT_RADIUS: float = 1.9
const ROPE_START: float = 4.2
const GROW_AT: float = 12.0
const GROW_SPEED: float = 0.04 ## m/s de rayon en plus.
const FAST_AT: float = 50.0
const FAST_SPEED: float = 0.13
const PIT_MAX: float = PLATFORM_RADIUS
const GHOST_STAMINA_DRAIN: float = 45.0
## Résistance d'un joueur qui ne tire pas (son poids), ajoutée à sa traction.
const PASSIVE_WEIGHT: float = 0.35
const KNOT_GAIN: float = 2.6 ## Vitesse de l'anneau (m/s) par unité de force nette.
const KNOT_RESPONSE: float = 6.0
const KNOT_LIMIT: float = 5.0
## Rappel de l'anneau vers le centre (force par mètre d'écart) : la fosse reste entre les joueurs.
const CENTER_SPRING: float = 0.12
const YANK_IMPULSE: float = 5.0
const IMPULSE_DECAY: float = 4.0
const KNOT_HEIGHT: float = 0.8
const HAND_HEIGHT: float = 0.95
const SPREAD_SPEED: float = 2.0 ## Vitesse (rad/s) de la nouvelle répartition après une chute.
## Part de l'écart entre deux joueurs que chacun peut parcourir de chaque côté de sa place.
const SECTOR_SHARE: float = 0.25
## Après une chute : temps mort pendant lequel l'anneau revient au centre et personne ne tombe.
const REGROUP_TIME: float = 1.6

var _rng := RandomNumberGenerator.new()
var _pullers: Dictionary[int, RopePuller] = {}
var _ropes: Dictionary[int, RopeVisual] = {}
var _zones: Dictionary[int, MeshInstance3D] = {} ## Zone de pas de côté de chaque joueur (au sol).
var _zone_keys: Dictionary[int, Vector2] = {}
var _finishing: bool = false

# Serveur.
var _knot_velocity: Vector2 = Vector2.ZERO
var _knot_impulse: Vector2 = Vector2.ZERO
var _regroup_left: float = 0.0

# Tous les pairs.
var _cards: Dictionary[int, Dictionary] = {}
var _fast_announced: bool = false
var _debris_left: float = 0.0
var _was_exhausted: bool = false
var _crumble_announced: bool = false
var _shown_pit_radius: float = 0.0
var _platform := MeshInstance3D.new()
var _platform_material := StandardMaterial3D.new()
var _lava: MeshInstance3D
var _rim: MeshInstance3D
var _glow: OmniLight3D
var _camera_origin: Vector3
var _shake_tween: Tween

@onready var knot: Node3D = $Knot
@onready var _props: Node3D = $Props
@onready var _pullers_root: Node3D = $Pullers
@onready var _spawner: MultiplayerSpawner = $PullerSpawner
@onready var _camera: Camera3D = $Camera3D
@onready var _timer_card: PanelContainer = %TimerCard
@onready var _timer_label: Label = %TimerLabel
@onready var _timer_caption: Label = %TimerCaption
@onready var _feed_label: Label = %FeedLabel
@onready var _cards_row: HBoxContainer = %CardsRow
@onready var _yank_sound: AudioStreamPlayer = $YankSound
@onready var _fall_sound: AudioStreamPlayer = $FallSound
@onready var _alert_sound: AudioStreamPlayer = $AlertSound


func _on_setup() -> void:
	_rng.randomize()
	_spawner.spawn_function = _spawn_puller
	_feed_label.text = ""
	_camera.look_at_from_position(Vector3(0.0, 17.0, 11.5), Vector3(0.0, 0.0, 1.0))
	_build_arena()
	($Scenery as RopePitScenery).build(PLATFORM_RADIUS)
	_build_knot()
	_style_timer_card()
	_build_cards()
	_update_timer()


func _on_server_spawn() -> void:
	for index in players.size():
		_spawner.spawn({ "peer_id": players[index].peer_id, "index": index, "count": players.size() })


func _on_begin() -> void:
	_set_controls_enabled(true)


func _on_stop() -> void:
	_set_controls_enabled(false)


func _on_server_player_left(peer_id: int) -> void:
	var puller: RopePuller = _pullers.get(peer_id)
	if puller:
		puller.queue_free()
	_pullers.erase(peer_id)
	_server_check_end()


func _on_server_despawn() -> void:
	for puller in _pullers_root.get_children():
		puller.queue_free()


func _physics_process(delta: float) -> void:
	super(delta)
	if not is_running or not multiplayer.is_server():
		return
	_server_step(delta)
	_server_check_end()


func _process(delta: float) -> void:
	_update_ropes()
	_update_zones()
	_update_timer()
	_refresh_cards()
	_watch_local_stamina()
	var radius := pit_radius(elapsed)
	if absf(radius - _shown_pit_radius) > 0.01:
		_rebuild_platform(radius)
	_tick_debris(delta, radius)


# --- Requêtes (utilisées aussi par les IA) -----------------------------------------------

func get_pullers() -> Array[RopePuller]:
	var result: Array[RopePuller] = []
	result.assign(_pullers.values())
	return result


func knot_flat() -> Vector2:
	return Vector2(knot.position.x, knot.position.z)


## (Serveur) Vitesse actuelle de l'anneau, impulsions comprises.
func knot_velocity() -> Vector2:
	return _knot_velocity + _knot_impulse


func rope_length(_t: float) -> float:
	return ROPE_START


func pit_radius(t: float) -> float:
	var slow := clampf(t, GROW_AT, FAST_AT) - GROW_AT
	var fast := maxf(t - FAST_AT, 0.0)
	return minf(PIT_RADIUS + slow * GROW_SPEED + fast * FAST_SPEED, PIT_MAX)


## Distance entre un point et le bord de la fosse (négative = au-dessus du vide).
func pit_margin(point: Vector2) -> float:
	return point.length() - pit_radius(elapsed)


# --- Serveur -----------------------------------------------------------------------------

func _server_step(delta: float) -> void:
	var alive := _alive_pullers()
	for puller in alive:
		puller.server_step(delta)

	# L'anneau suit la somme des tractions (chacun tire le long de sa corde), rappelé au centre.
	var force := -knot_flat() * CENTER_SPRING
	for puller in alive:
		force += puller.rope_direction() * (PASSIVE_WEIGHT + puller.effort)
	_knot_velocity = _knot_velocity.lerp(force * KNOT_GAIN, 1.0 - exp(-KNOT_RESPONSE * delta))
	_knot_impulse *= exp(-IMPULSE_DECAY * delta)
	var center := (knot_flat() + knot_velocity() * delta).limit_length(KNOT_LIMIT)
	if _regroup_left > 0.0:
		_regroup_left -= delta
		_knot_velocity = Vector2.ZERO
		_knot_impulse = Vector2.ZERO
		center = knot_flat().move_toward(Vector2.ZERO, 3.0 * delta)

	# Chacun reste sur son rayon, à une longueur de corde de l'anneau : si l'anneau s'éloigne,
	# on est entraîné vers le centre. Un joueur bloqué contre la barrière retient l'anneau.
	var length := rope_length(elapsed)
	var limit := PLATFORM_RADIUS - RopePuller.RADIUS
	for puller in alive:
		_move_on_rim(puller, delta)
		var spoke := Vector2.from_angle(puller.angle)
		var reach := _spoke_distance(spoke, center, length)
		if reach > limit:
			var anchor := spoke * limit
			center = anchor + (center - anchor).normalized() * length
	for puller in alive:
		var spoke := Vector2.from_angle(puller.angle)
		puller.set_flat_position(spoke * minf(_spoke_distance(spoke, center, length), limit))
	knot.position = Vector3(center.x, KNOT_HEIGHT, center.y)

	var fell := false
	for puller in alive:
		if not _finishing and _regroup_left <= 0.0 and pit_margin(puller.flat_position()) < 0.0:
			puller.eliminate()
			_rpc_fell.rpc(puller.peer_id)
			server_make_ghost(puller.peer_id, puller.global_position)
			fell = true
	if fell:
		_regroup_left = REGROUP_TIME
		_server_respread()
	if not _crumble_announced and elapsed >= GROW_AT:
		_crumble_announced = true
		_rpc_crumble.rpc()
	if not _fast_announced and elapsed >= FAST_AT:
		_fast_announced = true
		_rpc_fast.rpc()


## Place d'un joueur sur le pourtour : pendant le regroupement il rejoint sa place, sinon il se
## décale (pas de côté) sans sortir de sa zone.
func _move_on_rim(puller: RopePuller, delta: float) -> void:
	if _regroup_left > 0.0:
		puller.angle = rotate_toward(puller.angle, puller.home_angle, SPREAD_SPEED * delta)
		return
	var radius := maxf(puller.flat_position().length(), 1.0)
	var speed := puller.side_speed * puller.lateral * (0.5 if puller.pulling else 1.0)
	var wanted := puller.angle + speed / radius * delta
	var offset := clampf(angle_difference(puller.home_angle, wanted), -puller.sector_half, puller.sector_half)
	puller.angle = puller.home_angle + offset


## Distance au centre du point du rayon [param spoke] situé à [param length] de l'anneau.
static func _spoke_distance(spoke: Vector2, center: Vector2, length: float) -> float:
	var along := spoke.dot(center)
	return along + sqrt(maxf(length * length - center.length_squared() + along * along, 0.0))


## Répartit de nouveau les survivants à intervalles réguliers, dans le même ordre, en les
## déplaçant le moins possible.
func _server_respread() -> void:
	var alive := _alive_pullers()
	if alive.is_empty():
		return
	alive.sort_custom(func(a: RopePuller, b: RopePuller) -> bool:
		return fposmod(a.angle, TAU) < fposmod(b.angle, TAU))
	var step := TAU / alive.size()
	var offset := Vector2.ZERO
	for i in alive.size():
		offset += Vector2.from_angle(alive[i].angle - step * i)
	var base := offset.angle()
	for i in alive.size():
		var target := base + step * i
		alive[i].home_angle = alive[i].angle + angle_difference(alive[i].angle, target)
		alive[i].sector_half = step * SECTOR_SHARE


## Coup sec d'un joueur (appelé par son état Yank).
func server_yank(puller: RopePuller) -> void:
	puller.consume_yank()
	_knot_impulse += puller.rope_direction() * YANK_IMPULSE


func _alive_pullers() -> Array[RopePuller]:
	var alive: Array[RopePuller] = []
	for puller: RopePuller in _pullers.values():
		if not puller.is_out:
			alive.append(puller)
	return alive


func _server_check_end() -> void:
	if not is_running or _finishing:
		return
	var alive := _alive_pullers()
	if alive.size() <= 1 and players.size() > 1:
		_finishing = true
		var winner := alive[0].peer_id if alive.size() == 1 else DRAW
		get_tree().create_timer(1.0).timeout.connect(server_finish.bind(winner))


# --- Apparition --------------------------------------------------------------------------

func _spawn_puller(data: Dictionary) -> Node:
	var peer_id: int = data.peer_id
	var info := get_player_info(peer_id)
	var puller: RopePuller = PULLER_SCENE.instantiate()
	puller.name = "Puller_%d" % peer_id
	var angle := TAU * float(data.index) / maxf(float(data.count), 1.0) + PI * 0.5
	puller.configure(peer_id, info, Vector3(cos(angle), 0.0, sin(angle)) * ROPE_START)
	puller.angle = angle
	puller.home_angle = angle
	puller.sector_half = TAU / maxf(float(data.count), 1.0) * SECTOR_SHARE
	puller.game = self
	_pullers[peer_id] = puller
	var rope := RopeVisual.new(info.color if info else Color.WHITE)
	_props.add_child(rope)
	_ropes[peer_id] = rope
	puller.tree_exiting.connect(func() -> void:
		_pullers.erase(peer_id)
		if is_instance_valid(rope):
			rope.queue_free()
		_ropes.erase(peer_id))
	if multiplayer.is_server() and info and info.is_bot:
		var brain := RopeBotBrain.new()
		brain.name = "BotBrain"
		brain.setup(puller, self, info.bot_difficulty)
		puller.add_child(brain)
	return puller


func _set_controls_enabled(enabled: bool) -> void:
	for puller: RopePuller in _pullers.values():
		if not puller.is_out:
			puller.controls_enabled = enabled


## Appelé (tous les pairs) quand un joueur donne un coup sec.
func on_puller_yanked(_puller: RopePuller) -> void:
	_yank_sound.pitch_scale = randf_range(0.9, 1.15)
	_yank_sound.play()
	var bump := knot.create_tween()
	knot.scale = Vector3.ONE * 1.25
	bump.tween_property(knot, ^"scale", Vector3.ONE, 0.2).set_trans(Tween.TRANS_BACK)


# --- Événements (tous les pairs) ---------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _rpc_fell(peer_id: int) -> void:
	var info := get_player_info(peer_id)
	_show_feed(tr(&"ROPE_OUT") % (info.display_name if info else "?"), Color(1.0, 0.6, 0.45))
	_fall_sound.play()
	_shake(0.25)
	var rope: RopeVisual = _ropes.get(peer_id)
	if rope:
		rope.visible = false
	if peer_id == multiplayer.get_unique_id():
		Settings.vibrate(0.9, 0.9, 0.4)


@rpc("authority", "call_local", "reliable")
func _rpc_crumble() -> void:
	_show_feed(tr(&"ROPE_CRUMBLE"), Color(1.0, 0.5, 0.35))
	_alert_sound.play()
	_shake(0.3)


@rpc("authority", "call_local", "reliable")
func _rpc_fast() -> void:
	_show_feed(tr(&"ROPE_FAST"), Color(1.0, 0.45, 0.35))
	_shake(0.3)
	_alert_sound.play()


# --- Visuels -----------------------------------------------------------------------------

func _update_ropes() -> void:
	var length := rope_length(elapsed)
	var anchor := knot.position
	for peer_id: int in _ropes:
		var puller: RopePuller = _pullers.get(peer_id)
		var rope := _ropes[peer_id]
		if puller == null or not is_instance_valid(puller) or puller.is_out:
			rope.visible = false
			continue
		var hand := puller.position + Vector3.UP * HAND_HEIGHT
		var toward := (anchor - hand) * Vector3(1, 0, 1)
		if toward.length() > 0.01:
			hand += toward.normalized() * 0.3
		var distance := Vector2(hand.x - anchor.x, hand.z - anchor.z).length()
		rope.update_rope(hand, anchor + Vector3.DOWN * 0.05, maxf(length - distance - 0.3, 0.0) + 0.12)


## Arc coloré au sol, le long de la barrière, qui montre où chacun peut se décaler.
func _update_zones() -> void:
	for peer_id: int in _pullers:
		var puller := _pullers[peer_id]
		if not is_instance_valid(puller):
			continue
		var zone: MeshInstance3D = _zones.get(peer_id)
		if zone == null:
			zone = MeshInstance3D.new()
			zone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var material := StandardMaterial3D.new()
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			material.albedo_color = Color(puller.player_color.lightened(0.15), 0.75)
			zone.material_override = material
			_props.add_child(zone)
			_zones[peer_id] = zone
		zone.visible = not puller.is_out
		var key := Vector2(puller.home_angle, puller.sector_half)
		if _zone_keys.get(peer_id, Vector2.INF) == key:
			continue
		_zone_keys[peer_id] = key
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		var segments := 16
		var inner := PLATFORM_RADIUS - 0.95
		var outer := PLATFORM_RADIUS - 0.55
		for i in segments:
			var a0 := puller.home_angle - puller.sector_half + 2.0 * puller.sector_half * i / segments
			var a1 := puller.home_angle - puller.sector_half + 2.0 * puller.sector_half * (i + 1) / segments
			var d0 := Vector3(cos(a0), 0.0, sin(a0))
			var d1 := Vector3(cos(a1), 0.0, sin(a1))
			_quad(tool, d0 * inner, d1 * inner, d1 * outer, d0 * outer, Color.WHITE)
		zone.mesh = tool.commit()
		zone.position.y = 0.03


func _rebuild_platform(radius: float) -> void:
	_shown_pit_radius = radius
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segments := 48
	var wood_a := Color(0.78, 0.55, 0.32)
	var wood_b := Color(0.7, 0.48, 0.27)
	var stone := Color(0.55, 0.5, 0.58)
	for i in segments:
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		# Dessus : planches rayonnantes alternées.
		_quad(tool, d0 * radius, d1 * radius, d1 * PLATFORM_RADIUS, d0 * PLATFORM_RADIUS, wood_a if i % 2 == 0 else wood_b)
		# Paroi extérieure.
		_quad(tool, d0 * PLATFORM_RADIUS, d1 * PLATFORM_RADIUS, d1 * PLATFORM_RADIUS + Vector3.DOWN * 1.6, d0 * PLATFORM_RADIUS + Vector3.DOWN * 1.6, stone)
		# Paroi de la fosse.
		_quad(tool, d1 * radius, d0 * radius, d0 * radius + Vector3.DOWN * 4.0, d1 * radius + Vector3.DOWN * 4.0, stone.darkened(0.35))
	tool.generate_normals()
	tool.set_material(_platform_material)
	_platform.mesh = tool.commit()
	var ratio := radius / PIT_RADIUS
	_lava.scale = Vector3(ratio, 1.0, ratio)
	_rim.scale = Vector3(ratio, 0.4, ratio)
	_glow.omni_range = 4.5 * ratio


func _build_arena() -> void:
	_platform_material.vertex_color_use_as_albedo = true
	_platform_material.vertex_color_is_srgb = true
	_platform_material.roughness = 0.85
	add_child(_platform)

	# Lave au fond de la fosse, qui éclaire les parois.
	_lava = MeshInstance3D.new()
	var lava_mesh := CylinderMesh.new()
	lava_mesh.top_radius = PIT_RADIUS
	lava_mesh.bottom_radius = PIT_RADIUS
	lava_mesh.height = 0.2
	var lava_material := StandardMaterial3D.new()
	lava_material.albedo_color = Color(0.85, 0.22, 0.05)
	lava_material.emission_enabled = true
	lava_material.emission = Color(0.9, 0.22, 0.02)
	lava_material.emission_energy_multiplier = 0.9
	lava_mesh.material = lava_material
	_lava.mesh = lava_mesh
	_lava.position.y = -0.85
	add_child(_lava)
	_glow = OmniLight3D.new()
	var glow := _glow
	glow.light_color = Color(1.0, 0.5, 0.2)
	glow.light_energy = 1.5
	glow.omni_range = 4.5
	glow.position.y = 0.2
	add_child(glow)
	var pulse := glow.create_tween().set_loops()
	pulse.tween_property(glow, ^"light_energy", 2.2, 0.8).set_trans(Tween.TRANS_SINE)
	pulse.tween_property(glow, ^"light_energy", 1.2, 0.8).set_trans(Tween.TRANS_SINE)

	# Liseré d'avertissement autour de la fosse.
	_rim = MeshInstance3D.new()
	var rim := _rim
	var torus := TorusMesh.new()
	torus.inner_radius = PIT_RADIUS
	torus.outer_radius = PIT_RADIUS + 0.22
	torus.rings = 48
	var rim_material := StandardMaterial3D.new()
	rim_material.albedo_color = Color(1.0, 0.82, 0.25)
	rim_material.emission_enabled = true
	rim_material.emission = Color(1.0, 0.6, 0.1)
	rim_material.emission_energy_multiplier = 0.6
	torus.material = rim_material
	rim.mesh = torus
	rim.scale = Vector3(1.0, 0.4, 1.0)
	add_child(rim)

	# Poteaux de barrière.
	var post_mesh := CylinderMesh.new()
	post_mesh.top_radius = 0.13
	post_mesh.bottom_radius = 0.16
	post_mesh.height = 0.9
	var post_material := StandardMaterial3D.new()
	post_material.albedo_color = Color(0.55, 0.36, 0.22)
	post_mesh.material = post_material
	var posts := 24
	for i in posts:
		var angle := TAU * i / posts
		var post := MeshInstance3D.new()
		post.mesh = post_mesh
		post.position = Vector3(cos(angle), 0.0, sin(angle)) * (PLATFORM_RADIUS - 0.15) + Vector3.UP * 0.45
		add_child(post)
	var fence := MeshInstance3D.new()
	var fence_mesh := TorusMesh.new()
	fence_mesh.inner_radius = PLATFORM_RADIUS - 0.2
	fence_mesh.outer_radius = PLATFORM_RADIUS - 0.1
	fence_mesh.rings = 64
	fence_mesh.material = post_material
	fence.mesh = fence_mesh
	fence.position.y = 0.8
	add_child(fence)
	_rebuild_platform(PIT_RADIUS)


static func _quad(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	tool.set_color(color)
	for point in [a, c, b, a, d, c]:
		tool.add_vertex(point)


func _build_knot() -> void:
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.32
	torus.outer_radius = 0.5
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(1.0, 0.82, 0.3)
	metal.metallic = 0.8
	metal.roughness = 0.3
	torus.material = metal
	ring.mesh = torus
	knot.add_child(ring)
	var core := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.22
	sphere.height = 0.44
	var rope_material := StandardMaterial3D.new()
	rope_material.albedo_color = Color(0.86, 0.72, 0.5)
	sphere.material = rope_material
	core.mesh = sphere
	knot.add_child(core)
	knot.position = Vector3(0.0, KNOT_HEIGHT, 0.0)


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


func _update_timer() -> void:
	if elapsed < GROW_AT:
		_timer_label.text = str(ceili(GROW_AT - elapsed))
		_timer_caption.text = tr(&"ROPE_CRUMBLE_CAPTION")
	elif elapsed < FAST_AT:
		_timer_label.text = str(ceili(FAST_AT - elapsed))
		_timer_caption.text = tr(&"ROPE_FAST_CAPTION")
	else:
		_timer_label.text = "!"
		_timer_caption.text = tr(&"ROPE_CRUMBLE_SHORT")


## Morceaux du bord qui tombent dans la lave pendant que la fosse s'agrandit.
func _tick_debris(delta: float, radius: float) -> void:
	if not is_running or elapsed < GROW_AT or radius >= PIT_MAX:
		return
	_debris_left -= delta
	if _debris_left > 0.0:
		return
	_debris_left = 0.35 if elapsed < FAST_AT else 0.12
	var chunk := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(randf_range(0.2, 0.4), 0.18, randf_range(0.2, 0.35))
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.72, 0.5, 0.29).darkened(randf_range(0.0, 0.2))
	box.material = material
	chunk.mesh = box
	var angle := randf() * TAU
	chunk.position = Vector3(cos(angle), 0.0, sin(angle)) * (radius - 0.1)
	chunk.rotation.y = angle
	_props.add_child(chunk)
	var inward := Vector3(-cos(angle), 0.0, -sin(angle)) * 0.5
	var tween := chunk.create_tween().set_parallel()
	tween.tween_property(chunk, ^"position", chunk.position + inward + Vector3.DOWN * 1.2, 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(chunk, ^"rotation:x", randf_range(-2.5, 2.5), 0.7)
	tween.chain().tween_callback(chunk.queue_free)


func _watch_local_stamina() -> void:
	var puller: RopePuller = _pullers.get(multiplayer.get_unique_id())
	if puller == null or not is_instance_valid(puller) or puller.is_out:
		return
	if puller.exhausted and not _was_exhausted and is_running:
		_show_feed(tr(&"ROPE_TIRED"), Color(1.0, 0.75, 0.4))
	_was_exhausted = puller.exhausted


func _show_feed(text: String, color: Color) -> void:
	_feed_label.text = text
	_feed_label.modulate = color
	_feed_label.pivot_offset = _feed_label.size * 0.5
	_feed_label.scale = Vector2(1.3, 1.3)
	create_tween().tween_property(_feed_label, ^"scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)


func _style_timer_card() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.1, 0.1, 0.18, 0.88)
	box.border_color = Color(1.0, 0.55, 0.2)
	box.set_border_width_all(4)
	box.set_corner_radius_all(22)
	box.set_content_margin_all(8)
	box.content_margin_left = 24
	box.content_margin_right = 24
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
		var column := VBoxContainer.new()
		column.alignment = BoxContainer.ALIGNMENT_CENTER
		column.add_theme_constant_override(&"separation", 6)
		card.add_child(column)
		var name_label := Label.new()
		name_label.text = info.display_name
		name_label.theme_type_variation = &"HeaderSmall"
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		name_label.add_theme_color_override(&"font_color", info.color.lightened(0.3))
		column.add_child(name_label)
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(160, 16)
		bar.max_value = 100.0
		var back := StyleBoxFlat.new()
		back.bg_color = Color(1, 1, 1, 0.12)
		back.set_corner_radius_all(999)
		var fill := StyleBoxFlat.new()
		fill.bg_color = Color(0.3, 0.85, 0.45)
		fill.set_corner_radius_all(999)
		bar.add_theme_stylebox_override(&"background", back)
		bar.add_theme_stylebox_override(&"fill", fill)
		column.add_child(bar)
		var caption := Label.new()
		caption.theme_type_variation = &"HintLabel"
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		caption.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		caption.add_theme_font_size_override(&"font_size", 18)
		column.add_child(caption)
		_cards_row.add_child(card)
		_cards[info.peer_id] = { "card": card, "bar": bar, "fill": fill, "caption": caption }


func _refresh_cards() -> void:
	for peer_id: int in _cards:
		var entry: Dictionary = _cards[peer_id]
		var puller: RopePuller = _pullers.get(peer_id)
		if puller == null or not is_instance_valid(puller):
			continue
		var bar: ProgressBar = entry.bar
		bar.value = puller.stamina
		var fill: StyleBoxFlat = entry.fill
		if puller.exhausted:
			fill.bg_color = Color(0.95, 0.35, 0.3)
		elif puller.stamina < 40.0:
			fill.bg_color = Color(1.0, 0.75, 0.25)
		else:
			fill.bg_color = Color(0.3, 0.85, 0.45)
		var caption: Label = entry.caption
		if puller.is_out:
			caption.text = tr(&"ROPE_STATE_OUT")
		elif puller.exhausted:
			caption.text = tr(&"ROPE_STATE_TIRED")
		elif puller.pulling:
			caption.text = tr(&"ROPE_STATE_PULLING")
		else:
			caption.text = tr(&"ROPE_STATE_RESTING")
		(entry.card as Control).modulate = Color(1, 1, 1, 0.4) if puller.is_out else Color.WHITE


# --- Fantômes farceurs ---------------------------------------------------------------------

func ghosts_enabled() -> bool:
	return true


func ghost_bounds() -> Rect2:
	var reach := PLATFORM_RADIUS + 0.5
	return Rect2(-reach, -reach, reach * 2.0, reach * 2.0)


func ghost_blast_radius() -> float:
	return 2.2


func ghost_targets() -> Array[Vector3]:
	var targets: Array[Vector3] = []
	for puller in _alive_pullers():
		targets.append(puller.global_position)
	return targets


## Souffle : les tireurs sous le fantôme perdent une bonne part de leur endurance.
func _server_ghost_blast(_ghost_peer_id: int, at: Vector3) -> void:
	for puller in _alive_pullers():
		var flat := Vector2(puller.global_position.x - at.x, puller.global_position.z - at.z)
		if flat.length() <= ghost_blast_radius():
			puller.stamina = maxf(puller.stamina - GHOST_STAMINA_DRAIN, 0.0)
			if puller.stamina <= 0.0:
				puller.exhausted = true
