class_name SweepJumper
extends Node3D
## Joueur du « Tourniquet ». Il se déplace librement sur la plateforme ronde, saute par-dessus
## les bras bas, se baisse sous les bras hauts et peut bousculer les autres en leur fonçant
## dessus. Balayé par un bras ou tombé du bord = plouf dans l'eau (une vie en moins).
## Le serveur simule ; position, hauteur et états sont répliqués, les visuels calculés partout.

const STATE_STAND: StringName = &"Stand"
const STATE_JUMP: StringName = &"Jump"
const STATE_DUCK: StringName = &"Duck"
const STATE_KNOCKED: StringName = &"Knocked"
const STATE_OUT: StringName = &"Out"

## Hauteur de la tête au-dessus des pieds, debout et baissé.
const STAND_HEAD: float = 1.75
const DUCK_HEAD: float = 0.9

@export_group("Movement")
@export var move_speed: float = 3.6
@export var acceleration: float = 28.0
## Contrôle réduit en l'air et juste après une bousculade.
@export var air_control: float = 0.45
@export var stagger_control: float = 0.25
@export var duck_speed_factor: float = 0.3
@export var turn_speed: float = 14.0
@export var jump_speed: float = 7.2
@export var gravity: float = 20.0
@export_group("Hit")
@export var knock_duration: float = 2.0
@export var invulnerable_time: float = 1.2

# Répliqué (la position et la rotation du nœud aussi).
@export var height: float = 0.0
@export var ducking: bool = false
@export var lives: int = 3
## Direction de l'éjection (monde), envoyée juste avant [member is_knocked].
@export var knock_direction: Vector3 = Vector3.BACK
@export var is_knocked: bool = false:
	set = _set_knocked
@export var is_out: bool = false:
	set = _set_out

var peer_id: int = 0
var player_name: String = ""
var player_color: Color = Color.WHITE
## Point de réapparition.
var spawn_position: Vector3 = Vector3.ZERO
## Choisit un point libre à la réapparition (fourni par le mini-jeu, serveur).
var respawn_picker: Callable
var controls_enabled: bool = false

# Serveur.
var planar_velocity: Vector3 = Vector3.ZERO
var vertical_speed: float = 0.0
var invulnerable: float = 0.0
var stagger: float = 0.0
var _jump_requested: bool = false
var _current_animation: StringName = &""

@onready var input: PlayerInput = $Input
@onready var state_machine: StateMachine = $StateMachine
@onready var visual: Node3D = $Visual
@onready var _animation: AnimationPlayer = $Visual/Soldier/AnimationPlayer
@onready var _ring: MeshInstance3D = $Ring
@onready var _name_label: Label3D = $NameLabel


func configure(owner_peer_id: int, info: PlayerInfo, spawn: Vector3) -> void:
	peer_id = owner_peer_id
	player_name = info.display_name if info else "?"
	player_color = info.color if info else Color.WHITE
	($Visual/Soldier as CharacterModel).set_player(info)
	spawn_position = spawn
	position = spawn
	face_direction(-spawn)
	var is_bot := info != null and info.is_bot
	$Input.is_bot = is_bot
	$Input.set_multiplayer_authority(Network.SERVER_ID if is_bot else owner_peer_id)


func _ready() -> void:
	_name_label.text = player_name
	_name_label.modulate = player_color.lightened(0.3)
	var ring_material := StandardMaterial3D.new()
	ring_material.albedo_color = player_color
	ring_material.emission_enabled = true
	ring_material.emission = player_color
	ring_material.emission_energy_multiplier = 0.8
	_ring.material_override = ring_material
	if peer_id == multiplayer.get_unique_id():
		var pulse := create_tween().set_loops()
		pulse.tween_property(_ring, ^"scale", Vector3.ONE * 1.2, 0.5).set_trans(Tween.TRANS_SINE)
		pulse.tween_property(_ring, ^"scale", Vector3.ONE, 0.5).set_trans(Tween.TRANS_SINE)
	for looping: StringName in [&"idle", &"crouch", &"walk"]:
		if _animation.has_animation(looping):
			_animation.get_animation(looping).loop_mode = Animation.LOOP_LINEAR
	if multiplayer.is_server():
		input.action_pressed.connect(func(action: StringName) -> void:
			if action == &"action_primary":
				_jump_requested = true)
	_play(&"idle")


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	invulnerable = maxf(invulnerable - delta, 0.0)
	stagger = maxf(stagger - delta, 0.0)
	state_machine.physics_update(delta)


func _process(_delta: float) -> void:
	if is_knocked or is_out:
		return
	visual.position.y = height
	var animation := &"idle"
	if ducking:
		animation = &"crouch"
	elif height > 0.05:
		animation = &"jump"
	elif _is_walking():
		animation = &"walk"
	_play(animation)


# --- Règles (serveur) --------------------------------------------------------------------

func wants_duck() -> bool:
	return controls_enabled and input.is_held(&"action_secondary")


## Renvoie true (une seule fois) si un saut a été demandé.
func consume_jump() -> bool:
	var requested := _jump_requested and controls_enabled
	_jump_requested = false
	return requested


## Déplacement horizontal (vue de dessus : la caméra regarde vers -Z).
## [param control] module l'accélération (moins de contrôle en l'air).
func move_planar(delta: float, control: float) -> void:
	var wish := Vector3.ZERO
	if controls_enabled:
		wish = Vector3(input.move_direction.x, 0.0, input.move_direction.y).limit_length(1.0)
	var target := wish * move_speed * (duck_speed_factor if ducking else 1.0)
	var grip := control * (stagger_control if stagger > 0.0 else 1.0)
	planar_velocity = planar_velocity.move_toward(target, acceleration * grip * delta)
	position += planar_velocity * delta
	if wish.length_squared() > 0.01 and stagger <= 0.0:
		var target_angle := atan2(-wish.x, -wish.z)
		rotation.y = lerp_angle(rotation.y, target_angle, minf(turn_speed * delta, 1.0))


## Bousculade reçue : vitesse ajoutée et contrôle réduit un court instant.
## Baissé, on est plus stable.
func receive_push(impulse: Vector3, stagger_time: float = 0.35) -> void:
	planar_velocity += impulse * (0.45 if ducking else 1.0)
	stagger = maxf(stagger, stagger_time)


func head_height() -> float:
	return height + (DUCK_HEAD if ducking else STAND_HEAD)


func is_active() -> bool:
	var state := state_machine.current_state_name
	return state != STATE_KNOCKED and state != STATE_OUT


func can_be_hit() -> bool:
	return invulnerable <= 0.0 and is_active()


## Éjecté (bras ou chute) : une vie en moins, plouf.
func server_knock(direction: Vector3) -> void:
	if not is_active():
		return
	lives = maxi(lives - 1, 0)
	knock_direction = direction.normalized()
	state_machine.transition_to(STATE_KNOCKED)


func face_direction(direction: Vector3) -> void:
	if direction.length_squared() > 0.001:
		rotation.y = atan2(-direction.x, -direction.z)


func respawn() -> void:
	if respawn_picker.is_valid():
		spawn_position = respawn_picker.call(self)
	position = spawn_position
	planar_velocity = Vector3.ZERO
	face_direction(-spawn_position)


# --- Visuels (tous les pairs) ------------------------------------------------------------

var _last_position: Vector3 = Vector3.ZERO
var _walk_frames: int = 0


func _is_walking() -> bool:
	var moved := position.distance_squared_to(_last_position) > 0.0004
	_last_position = position
	_walk_frames = mini(_walk_frames + 1, 4) if moved else maxi(_walk_frames - 1, 0)
	return _walk_frames > 1


func _set_knocked(value: bool) -> void:
	if value == is_knocked:
		return
	is_knocked = value
	if not is_node_ready():
		return
	if value:
		# Vol dans la direction de l'éjection (convertie en repère local), puis plouf.
		var local_direction := (basis.inverse() * knock_direction).normalized()
		_play(&"fall")
		var tween := create_tween()
		tween.tween_property(visual, ^"position", local_direction * 3.0 + Vector3.UP * 2.6, 0.35).set_ease(Tween.EASE_OUT)
		tween.parallel().tween_property(visual, ^"rotation:x", -TAU, 0.9)
		tween.tween_property(visual, ^"position", local_direction * 6.0 + Vector3.DOWN * 3.0, 0.5).set_ease(Tween.EASE_IN)
		_ring.visible = false
	else:
		visual.position = Vector3.ZERO
		visual.rotation = Vector3.ZERO
		_ring.visible = true
		_play(&"idle")
		# Clignote pendant l'invulnérabilité.
		var blink := create_tween().set_loops(6)
		blink.tween_callback(func() -> void: visual.visible = false).set_delay(0.1)
		blink.tween_callback(func() -> void: visual.visible = not is_out).set_delay(0.1)


func _set_out(value: bool) -> void:
	is_out = value
	if is_node_ready() and value:
		visual.visible = false
		_ring.visible = false
		_name_label.visible = false


func _play(animation: StringName) -> void:
	if animation == _current_animation:
		return
	_current_animation = animation
	if _animation and _animation.has_animation(animation):
		_animation.play(animation, 0.1)


## (Tous les pairs) Balayé par un bras : le personnage s'écrase puis rebondit, en titubant.
func play_swept_feedback() -> void:
	if not is_node_ready() or is_knocked:
		return
	var tween := create_tween()
	tween.tween_property(visual, ^"scale", Vector3(1.25, 0.7, 1.25), 0.06)
	tween.tween_property(visual, ^"scale", Vector3.ONE, 0.4).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(visual, ^"rotation:z", 0.0, 0.5).from(0.35).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
