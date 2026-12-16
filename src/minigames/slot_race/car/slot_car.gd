class_name SlotCar
extends Node3D
## Voiture sur rail du mini-jeu « Course sur rails ».
##
## Le joueur ne gère que l'accélérateur et le frein : la voiture suit son rail.
## Dans un virage, si la vitesse dépasse ce que l'adhérence permet (v² / R > adhérence), la
## voiture dérape ([member slip] monte) ; si le dérapage dure, elle sort du rail, vole hors
## de la piste et repart arrêtée quelques secondes plus tard.
##
## Simulation serveur ; les pairs reçoivent distance / vitesse / dérapage et en déduisent
## la position sur le circuit (généré à l'identique partout). États : Racing, Off, Finished.

const STATE_RACING: StringName = &"Racing"
const STATE_OFF: StringName = &"Off"
const STATE_FINISHED: StringName = &"Finished"

const TRUCKS: Array[PackedScene] = [
	preload("res://assets/models/racing/vehicle-truck-red.glb"),
	preload("res://assets/models/racing/vehicle-truck-yellow.glb"),
	preload("res://assets/models/racing/vehicle-truck-green.glb"),
	preload("res://assets/models/racing/vehicle-truck-purple.glb"),
]
## Teinte de chaque modèle, pour choisir celui qui ressemble le plus à la couleur du joueur.
const TRUCK_HUES: PackedFloat32Array = [0.0, 0.14, 0.33, 0.75]
const CAR_LENGTH: float = 1.5
const CRASH_GRAVITY: float = 22.0

@export_group("Physics")
@export var max_speed: float = 20.0
@export var acceleration: float = 11.0
@export var brake_force: float = 26.0
## Ralentissement quand on ne touche à rien.
@export var drag: float = 3.0
## Accélération latérale supportée avant de déraper (m/s²).
@export var grip: float = 22.0
## Vitesse à laquelle le dérapage s'accumule (par fraction d'excès d'accélération latérale).
@export var slip_rate: float = 8.0
@export var slip_recovery: float = 1.5
@export var off_duration: float = 2.0

@export_group("Replicated")
## Distance parcourue sur la ligne centrale depuis le départ (tours compris).
@export var distance: float = 0.0
@export var speed: float = 0.0
## Dérapage de 0 à 1 ; à 1, la voiture sort du rail.
@export var slip: float = 0.0
@export var is_off: bool = false:
	set = _set_off

var peer_id: int = 0
var lane: int = 0
var player_name: String = ""
var player_color: Color = Color.WHITE
var controls_enabled: bool = false
var track: SlotTrack

var _visual_distance: float = 0.0
var _crash_time: float = 0.0
var _crash_origin: Vector3
var _crash_velocity: Vector3
var _crash_spin: Vector3

@onready var input: PlayerInput = $Input
@onready var state_machine: StateMachine = $StateMachine
@onready var visual: Node3D = $Visual
@onready var _body: Node3D = $Visual/Body
@onready var _name_label: Label3D = $NameLabel
@onready var _flag: MeshInstance3D = $Visual/Flag


## Appelée par la fonction de spawn, sur TOUS les pairs, avant l'entrée dans l'arbre.
func configure(owner_peer_id: int, info: PlayerInfo, slot_track: SlotTrack, lane_index: int) -> void:
	peer_id = owner_peer_id
	player_name = info.display_name if info else "?"
	player_color = info.color if info else Color.WHITE
	track = slot_track
	lane = lane_index
	var is_bot := info != null and info.is_bot
	$Input.is_bot = is_bot
	$Input.set_multiplayer_authority(Network.SERVER_ID if is_bot else owner_peer_id)


func _ready() -> void:
	_name_label.text = player_name
	_name_label.modulate = player_color.lightened(0.3)
	var flag_material := StandardMaterial3D.new()
	flag_material.albedo_color = player_color
	flag_material.emission_enabled = true
	flag_material.emission = player_color
	flag_material.emission_energy_multiplier = 0.6
	_flag.material_override = flag_material
	_add_truck_model()
	_visual_distance = distance
	_update_pose(0.0)


func _physics_process(delta: float) -> void:
	if multiplayer.is_server():
		state_machine.physics_update(delta)


func _process(delta: float) -> void:
	if is_off:
		_update_crash(delta)
	else:
		_update_pose(delta)


# --- Conduite (serveur) ------------------------------------------------------------------

func wants_gas() -> bool:
	return controls_enabled and (input.is_held(&"action_primary") or input.move_direction.y < -0.5)


func wants_brake() -> bool:
	return controls_enabled and (input.is_held(&"action_secondary") or input.move_direction.y > 0.5)


## Fait avancer la voiture d'un pas. Renvoie true si elle vient de sortir du rail.
func drive(delta: float) -> bool:
	if wants_brake():
		speed = move_toward(speed, 0.0, brake_force * delta)
	elif wants_gas():
		speed = minf(speed + acceleration * delta, max_speed)
	else:
		speed = move_toward(speed, 0.0, drag * delta)
	distance += speed * delta
	var lateral := speed * speed * absf(track.curvature_at(distance))
	var excess := (lateral - grip) / grip
	if excess > 0.0:
		slip = minf(slip + excess * slip_rate * delta, 1.0)
	else:
		slip = maxf(slip - slip_recovery * delta, 0.0)
	return slip >= 1.0


# --- Visuels (tous les pairs) ------------------------------------------------------------

func _update_pose(delta: float) -> void:
	if track == null:
		return
	# Extrapolation avec la vitesse puis recalage doux sur la distance répliquée.
	if multiplayer.is_server():
		_visual_distance = distance
	else:
		_visual_distance += speed * delta
		_visual_distance = lerpf(_visual_distance, distance, minf(delta * 8.0, 1.0))
	var direction := track.direction_at(_visual_distance)
	position = track.position_at(_visual_distance, lane)
	# En dérapage, l'arrière chasse vers l'extérieur du virage.
	var drift := -slip * 0.6 * signf(track.curvature_at(_visual_distance))
	basis = Basis.looking_at(direction.rotated(Vector3.UP, drift), Vector3.UP)
	visual.rotation = Vector3(0.0, 0.0, -drift * 0.3)


func _set_off(value: bool) -> void:
	if value == is_off:
		return
	is_off = value
	if not is_node_ready():
		return
	if value:
		# Envol hors de la piste, vers l'extérieur du virage.
		var direction := track.direction_at(_visual_distance)
		var right := direction.cross(Vector3.UP).normalized()
		var side := -signf(track.curvature_at(_visual_distance))
		if side == 0.0:
			side = 1.0
		_crash_time = 0.0
		_crash_origin = position
		_crash_velocity = direction * maxf(speed, 6.0) * 0.6 + right * side * 5.0 + Vector3.UP * 6.0
		_crash_spin = Vector3(randf_range(-8, 8), randf_range(-10, 10), randf_range(-8, 8))
	else:
		visual.rotation = Vector3.ZERO
		visual.position = Vector3.ZERO
		_visual_distance = distance
		var blink := create_tween().set_loops(4)
		blink.tween_property(visual, ^"visible", false, 0.1)
		blink.tween_property(visual, ^"visible", true, 0.1)


func _update_crash(delta: float) -> void:
	_crash_time += delta
	var t := _crash_time
	position = _crash_origin + _crash_velocity * t + Vector3.DOWN * CRASH_GRAVITY * 0.5 * t * t
	visual.rotation += _crash_spin * delta


func _add_truck_model() -> void:
	# Modèle le plus proche de la couleur du joueur (le drapeau donne la couleur exacte).
	var best := 0
	var best_gap := INF
	for i in TRUCK_HUES.size():
		var gap := absf(player_color.h - TRUCK_HUES[i])
		gap = minf(gap, 1.0 - gap)
		if gap < best_gap:
			best_gap = gap
			best = i
	var model := TRUCKS[best].instantiate() as Node3D
	_body.add_child(model)
	# Mise à l'échelle d'après la taille réelle du modèle.
	var bounds := AABB()
	var first := true
	for mesh_instance: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var box := mesh_instance.get_aabb()
		box = (model.global_transform.affine_inverse() * mesh_instance.global_transform) * box if mesh_instance.is_inside_tree() else box
		bounds = box if first else bounds.merge(box)
		first = false
	var longest := maxf(bounds.size.x, bounds.size.z)
	if longest > 0.0:
		model.scale = Vector3.ONE * (CAR_LENGTH / longest)
	# Les modèles Kenney regardent vers +Z ; la voiture avance vers -Z.
	model.rotation.y = PI
