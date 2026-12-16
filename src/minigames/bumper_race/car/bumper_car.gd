class_name BumperCar
extends CharacterBody3D
## Auto tamponneuse d'un joueur.
##
## Simulation 100 % serveur : le client envoie ses commandes ([PlayerInput]) et reçoit
## position / cap / état via le StateSynchronizer. La voiture tourne vers la direction du
## stick et accélère d'autant plus que le stick est poussé ; l'adhérence est faible (ça glisse).
## Action principale : coup de boutoir (accélération brutale) pour percuter fort.
## Les chocs entre voitures se font par impulsions : on rebondit, et on perd le contrôle un
## court instant. Sans rambarde, celui qui sort de la piste tombe dans le vide.

## Émis côté serveur quand la voiture est tombée.
signal fell(peer_id: int)

const BUMPER := Color(0.12, 0.12, 0.14)
const CHROME := Color(0.85, 0.87, 0.92)

@export_group("Driving")
@export var max_speed: float = 9.0
@export var acceleration: float = 14.0
## Adhérence (plus c'est bas, plus la voiture glisse).
@export var grip: float = 4.2
@export var turn_speed: float = 4.0
@export var gravity: float = 28.0
## En dessous, la voiture est éliminée.
@export var fall_limit: float = -7.0

@export_group("Boost")
@export var boost_speed: float = 17.0
@export var boost_duration: float = 0.3
@export var boost_cooldown: float = 1.6

@export_group("Bumps")
## Poussée minimale d'un choc, plus une part de la vitesse d'impact.
@export var bump_base: float = 2.4
@export var bump_transfer: float = 0.55
## Supplément quand le choc est donné pendant un coup de boutoir.
@export var boost_hit: float = 7.5
## Perte de contrôle après un choc (s).
@export var stun_time: float = 0.35

@export_group("Replicated")
@export var heading: float = 0.0:
	set = _set_heading
@export var is_boosting: bool = false:
	set = _set_boosting
@export var is_out: bool = false:
	set = _set_out
## Progression sur le circuit (mètres, tours compris).
@export var progress: float = 0.0
@export var finished: bool = false

var peer_id: int = 0
var player_name: String = ""
var player_color: Color = Color.WHITE
var controls_enabled: bool = false
var track: BumperTrack

# --- État serveur ---
var boost_cooldown_left: float = 0.0
var track_index: int = -1
var laps: int = 0
var _boost_left: float = 0.0
var _boost_direction: Vector3
var _stun_left: float = 0.0
## Dernier choc avec chaque autre voiture (évite de compter deux fois le même contact).
var _recent_hits: Dictionary[int, float] = {}
var _falling: bool = false

var _visual_tween: Tween

@onready var input: PlayerInput = $Input
@onready var visual: Node3D = $Visual
@onready var _body: Node3D = $Visual/Body
@onready var _driver: CharacterModel = $Visual/Body/Driver
@onready var _name_label: Label3D = $NameLabel
@onready var _ring: MeshInstance3D = $Ring
@onready var _collision: CollisionShape3D = $CollisionShape3D
@onready var _bump_sound: AudioStreamPlayer3D = $BumpSound
@onready var _boost_sound: AudioStreamPlayer3D = $BoostSound
var _spark: MeshInstance3D


## Appelée par la fonction de spawn, sur TOUS les pairs, avant l'entrée dans l'arbre.
func configure(owner_peer_id: int, info: PlayerInfo, p_track: BumperTrack, at: Vector3, p_heading: float) -> void:
	peer_id = owner_peer_id
	player_name = info.display_name if info else "?"
	player_color = info.color if info else Color.WHITE
	track = p_track
	position = at
	heading = p_heading
	($Visual/Body/Driver as CharacterModel).set_player(info)
	var is_bot := info != null and info.is_bot
	$Input.is_bot = is_bot
	$Input.set_multiplayer_authority(Network.SERVER_ID if is_bot else owner_peer_id)


func _ready() -> void:
	_build_car()
	_name_label.text = player_name
	_name_label.modulate = player_color.lightened(0.3)
	var ring_material := StandardMaterial3D.new()
	ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_material.albedo_color = player_color
	_ring.material_override = ring_material
	if peer_id == multiplayer.get_unique_id():
		var pulse := create_tween().set_loops()
		pulse.tween_property(_ring, ^"scale", Vector3.ONE * 1.2, 0.5).set_trans(Tween.TRANS_SINE)
		pulse.tween_property(_ring, ^"scale", Vector3.ONE, 0.5).set_trans(Tween.TRANS_SINE)
	_driver.play(&"drive")
	visual.rotation.y = heading
	if multiplayer.is_server():
		input.action_pressed.connect(_on_action_pressed)
		track_index = track.nearest_index(global_position)
		# Derrière la ligne de départ : on n'a pas encore commencé le premier tour.
		laps = -1 if track_index > track.sample_count() / 2 else 0
		progress = laps * track.length + track_index * BumperTrack.SAMPLE_STEP


func _process(delta: float) -> void:
	if _spark and visible:
		_spark.scale = Vector3.ONE * (0.8 + randf() * 0.6 if is_boosting or randf() < 0.1 else 0.8)
	# Légère inclinaison dans les virages et quand on accélère (purement visuel).
	var local_velocity := velocity.rotated(Vector3.UP, -heading)
	_body.rotation.z = lerpf(_body.rotation.z, clampf(local_velocity.x * 0.03, -0.15, 0.15), minf(delta * 8.0, 1.0))
	_body.rotation.x = lerpf(_body.rotation.x, 0.08 if is_boosting else 0.0, minf(delta * 8.0, 1.0))


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server() or is_out:
		return
	boost_cooldown_left = maxf(boost_cooldown_left - delta, 0.0)
	_stun_left = maxf(_stun_left - delta, 0.0)
	_drive(delta)
	if not is_on_floor():
		velocity.y -= gravity * delta
	var planar_before := Vector3(velocity.x, 0.0, velocity.z)
	move_and_slide()
	_handle_bumps(planar_before)
	_update_progress()
	if global_position.y < -1.0:
		_falling = true
	if global_position.y < fall_limit:
		_eliminate()


func _drive(delta: float) -> void:
	var planar := Vector3(velocity.x, 0.0, velocity.z)
	if _boost_left > 0.0:
		_boost_left -= delta
		planar = _boost_direction * boost_speed
		if _boost_left <= 0.0:
			is_boosting = false
			planar *= 0.6
	elif _falling or not is_on_floor():
		pass # En l'air : plus aucun contrôle.
	else:
		var wish := Vector3.ZERO
		if controls_enabled and not finished:
			wish = Vector3(input.move_direction.x, 0.0, input.move_direction.y).limit_length(1.0)
		var control := 0.25 if _stun_left > 0.0 else 1.0
		if wish.length_squared() > 0.01:
			var target := atan2(wish.x, wish.z)
			heading = rotate_toward(heading, target, turn_speed * control * delta)
		var forward := Vector3(sin(heading), 0.0, cos(heading))
		var target_velocity := forward * max_speed * wish.length()
		# Glisse : la vitesse rejoint lentement la direction du capot.
		var blend := 1.0 - exp(-grip * control * delta)
		planar = planar.lerp(target_velocity, blend)
		planar = planar.move_toward(target_velocity, acceleration * control * delta * 0.3)
	velocity.x = planar.x
	velocity.z = planar.z


## Chocs avec les autres voitures : chacun est repoussé selon la vitesse d'impact.
func _handle_bumps(planar_before: Vector3) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for i in get_slide_collision_count():
		var other := get_slide_collision(i).get_collider() as BumperCar
		if other == null or other.is_out:
			continue
		if now - _recent_hits.get(other.peer_id, -10.0) < 0.25 or now - other._recent_hits.get(peer_id, -10.0) < 0.25:
			continue
		_recent_hits[other.peer_id] = now
		var normal := other.global_position - global_position
		normal.y = 0.0
		normal = normal.normalized() if normal.length_squared() > 0.0001 else Vector3(sin(heading), 0.0, cos(heading))
		var other_planar := Vector3(other.velocity.x, 0.0, other.velocity.z)
		var closing := maxf((planar_before - other_planar).dot(normal), 0.0)
		var force := bump_base + closing * bump_transfer + (boost_hit if is_boosting else 0.0)
		other.receive_bump(normal, force)
		# Recul de celui qui percute (plus faible), puis fin du coup de boutoir.
		receive_bump(-normal, force * (0.35 if is_boosting else 0.6), false)
		if is_boosting:
			_boost_left = 0.0
			is_boosting = false
		_rpc_bump_feedback.rpc(clampf(force / 15.0, 0.2, 1.0))


## (Serveur) Pousse la voiture dans [param direction].
func receive_bump(direction: Vector3, force: float, stun: bool = true) -> void:
	if is_out:
		return
	var planar := Vector3(velocity.x, 0.0, velocity.z) * 0.3 + direction * force
	velocity.x = planar.x
	velocity.z = planar.z
	if stun:
		_stun_left = stun_time
		if _boost_left > 0.0:
			_boost_left = 0.0
			is_boosting = false


func _update_progress() -> void:
	if track == null:
		return
	var previous := track_index
	track_index = track.nearest_index(global_position, track_index)
	var count := track.sample_count()
	if previous > count * 3 / 4 and track_index < count / 4:
		laps += 1
	elif previous < count / 4 and track_index > count * 3 / 4:
		laps -= 1
	progress = laps * track.length + track_index * BumperTrack.SAMPLE_STEP


func _eliminate() -> void:
	if is_out:
		return
	is_out = true
	velocity = Vector3.ZERO
	fell.emit(peer_id)


func _on_action_pressed(action: StringName) -> void:
	if action != &"action_primary" or not controls_enabled or finished or is_out or _falling:
		return
	if boost_cooldown_left > 0.0 or not is_on_floor():
		return
	var wish := Vector3(input.move_direction.x, 0.0, input.move_direction.y)
	if wish.length_squared() > 0.1:
		heading = atan2(wish.x, wish.z)
	_boost_direction = Vector3(sin(heading), 0.0, cos(heading))
	_boost_left = boost_duration
	boost_cooldown_left = boost_cooldown
	_stun_left = 0.0
	is_boosting = true


# --- Retours visuels (tous les pairs) ----------------------------------------------------

func _set_heading(value: float) -> void:
	heading = value
	if is_node_ready():
		visual.rotation.y = value


func _set_boosting(value: bool) -> void:
	if value == is_boosting:
		return
	is_boosting = value
	if is_node_ready() and value:
		_boost_sound.pitch_scale = randf_range(0.9, 1.1)
		_boost_sound.play()
		_squash(Vector3(0.9, 0.95, 1.2), 0.08)
		_visual_tween.tween_property(visual, ^"scale", Vector3.ONE, 0.3).set_trans(Tween.TRANS_BACK)


func _set_out(value: bool) -> void:
	is_out = value
	if is_node_ready():
		visible = not value
		_collision.set_deferred(&"disabled", value)


@rpc("authority", "call_local", "unreliable")
func _rpc_bump_feedback(strength: float) -> void:
	_squash(Vector3(1.0 + 0.3 * strength, 1.0 - 0.25 * strength, 1.0 + 0.3 * strength), 0.05)
	_visual_tween.tween_property(visual, ^"scale", Vector3.ONE, 0.35).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_bump_sound.pitch_scale = randf_range(0.8, 1.2)
	_bump_sound.volume_db = linear_to_db(0.5 + strength * 0.5)
	_bump_sound.play()
	if peer_id == multiplayer.get_unique_id():
		Settings.vibrate(0.3 + strength * 0.5, 0.6 * strength, 0.2)


func _squash(target_scale: Vector3, duration: float) -> void:
	if _visual_tween:
		_visual_tween.kill()
	_visual_tween = create_tween()
	_visual_tween.tween_property(visual, ^"scale", target_scale, duration)


## Carrosserie en formes simples : socle arrondi, gros boudin en caoutchouc, siège, volant,
## et la perche typique des autos tamponneuses, avec son étincelle au sommet.
func _build_car() -> void:
	var paint := StandardMaterial3D.new()
	paint.albedo_color = player_color
	paint.roughness = 0.3
	paint.metallic = 0.2
	var rubber := StandardMaterial3D.new()
	rubber.albedo_color = BUMPER
	rubber.roughness = 0.9
	var chrome := StandardMaterial3D.new()
	chrome.albedo_color = CHROME
	chrome.metallic = 0.8
	chrome.roughness = 0.25
	var base := CylinderMesh.new()
	base.top_radius = 0.85
	base.bottom_radius = 0.95
	base.height = 0.45
	base.radial_segments = 24
	_add_part(base, paint, Vector3(0.0, 0.35, 0.0), Vector3(1.0, 1.0, 1.25))
	var bumper := TorusMesh.new()
	bumper.inner_radius = 0.82
	bumper.outer_radius = 1.12
	bumper.rings = 32
	_add_part(bumper, rubber, Vector3(0.0, 0.25, 0.0), Vector3(1.0, 1.0, 1.25))
	var nose := SphereMesh.new()
	nose.radius = 0.55
	nose.height = 0.7
	_add_part(nose, paint, Vector3(0.0, 0.55, 0.62), Vector3(1.3, 0.8, 0.9))
	var seat := BoxMesh.new()
	seat.size = Vector3(0.9, 0.7, 0.22)
	_add_part(seat, paint, Vector3(0.0, 0.85, -0.6), Vector3.ONE)
	var wheel := TorusMesh.new()
	wheel.inner_radius = 0.14
	wheel.outer_radius = 0.2
	var steering := _add_part(wheel, rubber, Vector3(0.0, 0.95, 0.35), Vector3.ONE)
	steering.rotation.x = -1.0
	var pole := CylinderMesh.new()
	pole.top_radius = 0.04
	pole.bottom_radius = 0.05
	pole.height = 1.9
	_add_part(pole, chrome, Vector3(0.0, 1.55, -0.85), Vector3.ONE)
	var spark_mesh := SphereMesh.new()
	spark_mesh.radius = 0.13
	spark_mesh.height = 0.26
	var spark_material := StandardMaterial3D.new()
	spark_material.albedo_color = Color(0.7, 0.9, 1.0)
	spark_material.emission_enabled = true
	spark_material.emission = Color(0.6, 0.85, 1.0)
	spark_material.emission_energy_multiplier = 4.0
	_spark = _add_part(spark_mesh, spark_material, Vector3(0.0, 2.5, -0.85), Vector3.ONE)
	_spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _add_part(mesh: Mesh, material: Material, at: Vector3, part_scale: Vector3) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = material
	part.position = at
	part.scale = part_scale
	_body.add_child(part)
	return part
