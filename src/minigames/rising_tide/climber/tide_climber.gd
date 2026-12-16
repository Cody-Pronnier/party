class_name TideClimber
extends Node3D
## Grimpeur de « Marée montante » (vue de côté : déplacement dans le plan XY).
## Le serveur simule (états Ground / Air / Out) ; position, vitesse et états sont répliqués,
## animations et orientation sont calculées sur chaque pair.

const STATE_GROUND: StringName = &"Ground"
const STATE_AIR: StringName = &"Air"
const STATE_OUT: StringName = &"Out"

const BODY_HALF_WIDTH: float = 0.3
const HEAD_HEIGHT: float = 1.6

@export_group("Movement")
@export var move_speed: float = 6.5
@export var ground_acceleration: float = 60.0
@export var air_acceleration: float = 32.0
@export var gravity: float = 30.0
## Gravité multipliée quand on relâche le saut en montant (saut plus court).
@export var short_jump_gravity: float = 2.4
@export var max_fall_speed: float = 18.0
@export var jump_speed: float = 12.5
@export var coyote_time: float = 0.1
@export var jump_buffer: float = 0.14
@export var drop_time: float = 0.25
@export_group("Stomp")
@export var stomp_bounce: float = 0.8
@export var stun_time: float = 0.6

# Répliqué (la position aussi).
@export var velocity: Vector2 = Vector2.ZERO
@export var grounded: bool = true
@export var facing: float = 1.0
@export var stunned: bool = false
@export var is_out: bool = false:
	set = _set_out

var peer_id: int = 0
var player_name: String = ""
var player_color: Color = Color.WHITE
var controls_enabled: bool = false
## Fournis par le mini-jeu (serveur).
var tower: TideTower
var game: Minigame

# Serveur.
var platform_index: int = 0
var coyote_left: float = 0.0
var buffer_left: float = 0.0
var stun_left: float = 0.0
var drop_until: float = -1.0
var _current_animation: StringName = &""

@onready var input: PlayerInput = $Input
@onready var state_machine: StateMachine = $StateMachine
@onready var visual: Node3D = $Visual
@onready var _animation: AnimationPlayer = $Visual/Soldier/AnimationPlayer
@onready var _marker: MeshInstance3D = $Marker
@onready var _name_label: Label3D = $NameLabel
@onready var _you_arrow: MeshInstance3D = $YouArrow


func configure(owner_peer_id: int, info: PlayerInfo, spawn: Vector3) -> void:
	peer_id = owner_peer_id
	player_name = info.display_name if info else "?"
	player_color = info.color if info else Color.WHITE
	($Visual/Soldier as CharacterModel).set_player(info)
	position = spawn
	var is_bot := info != null and info.is_bot
	$Input.is_bot = is_bot
	$Input.set_multiplayer_authority(Network.SERVER_ID if is_bot else owner_peer_id)


func _ready() -> void:
	_name_label.text = player_name
	_name_label.modulate = player_color.lightened(0.3)
	var marker_material := StandardMaterial3D.new()
	marker_material.albedo_color = player_color
	marker_material.emission_enabled = true
	marker_material.emission = player_color
	marker_material.emission_energy_multiplier = 0.8
	_marker.material_override = marker_material
	var is_local := peer_id == multiplayer.get_unique_id()
	_you_arrow.visible = is_local
	_you_arrow.material_override = marker_material
	if is_local:
		var bob := create_tween().set_loops()
		bob.tween_property(_you_arrow, ^"position:y", _you_arrow.position.y + 0.25, 0.4).set_trans(Tween.TRANS_SINE)
		bob.tween_property(_you_arrow, ^"position:y", _you_arrow.position.y, 0.4).set_trans(Tween.TRANS_SINE)
		create_tween().set_loops().tween_property(_you_arrow, ^"rotation:y", TAU, 1.6).from(0.0)
	for looping: StringName in [&"idle", &"sprint", &"fall", &"crouch"]:
		if _animation.has_animation(looping):
			_animation.get_animation(looping).loop_mode = Animation.LOOP_LINEAR
	if multiplayer.is_server():
		input.action_pressed.connect(func(action: StringName) -> void:
			if action == &"action_primary":
				buffer_left = jump_buffer)
	_play(&"idle")


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	buffer_left = maxf(buffer_left - delta, 0.0)
	coyote_left = maxf(coyote_left - delta, 0.0)
	stun_left = maxf(stun_left - delta, 0.0)
	stunned = stun_left > 0.0
	if tower and tower.is_built():
		state_machine.physics_update(delta)


func _process(_delta: float) -> void:
	if is_out:
		return
	if absf(velocity.x) > 0.3 and not stunned:
		facing = signf(velocity.x) if multiplayer.is_server() else facing
	# De profil, légèrement tourné vers la caméra.
	visual.rotation.y = lerp_angle(visual.rotation.y, -facing * (PI * 0.5 + 0.35), 0.25)
	var animation := &"idle"
	if stunned:
		animation = &"crouch"
	elif not grounded:
		animation = &"jump" if velocity.y > 0.0 else &"fall"
	elif absf(velocity.x) > 0.6:
		animation = &"sprint"
	_play(animation)


# --- Simulation (serveur) ----------------------------------------------------------------

func is_active() -> bool:
	return not is_out


func time() -> float:
	return game.elapsed if game else 0.0


## Saut demandé (mémorisé un court instant) ; le consomme.
func consume_jump() -> bool:
	if buffer_left > 0.0 and controls_enabled and not stunned:
		buffer_left = 0.0
		return true
	return false


func wants_drop() -> bool:
	return controls_enabled and not stunned and input.move_direction.y > 0.6


func jump_held() -> bool:
	return controls_enabled and input.is_held(&"action_primary")


func move_horizontal(delta: float, acceleration: float) -> void:
	var wish := 0.0
	if controls_enabled and not stunned:
		wish = clampf(input.move_direction.x, -1.0, 1.0)
	velocity.x = move_toward(velocity.x, wish * move_speed, acceleration * delta)
	position.x += velocity.x * delta
	var limit := TideTower.HALF_WIDTH - BODY_HALF_WIDTH
	if absf(position.x) > limit:
		position.x = clampf(position.x, -limit, limit)
		velocity.x = 0.0


func start_jump(strength: float = 1.0) -> void:
	velocity.y = jump_speed * strength
	coyote_left = 0.0
	state_machine.transition_to(STATE_AIR)


## Vrai si la plateforme [param index] est sous les pieds (horizontalement).
func is_over(index: int) -> bool:
	return absf(position.x - tower.platform_x(index, time())) <= tower.hw[index] + BODY_HALF_WIDTH * 0.5


## Rebond sur la tête d'un autre joueur.
func bounce() -> void:
	start_jump(stomp_bounce)


## Écrasé par un autre joueur : sonné un instant (et poussé vers le bas s'il est en l'air).
func get_stomped() -> void:
	stun_left = stun_time
	stunned = true
	velocity.x = 0.0
	if not grounded:
		velocity.y = minf(velocity.y, -6.0)


func drown() -> void:
	if is_out:
		return
	state_machine.transition_to(STATE_OUT)


# --- Visuels -----------------------------------------------------------------------------

func _set_out(value: bool) -> void:
	is_out = value
	if is_node_ready() and value:
		visual.visible = false
		_marker.visible = false
		_name_label.visible = false
		_you_arrow.visible = false


func _play(animation: StringName) -> void:
	if animation == _current_animation:
		return
	_current_animation = animation
	if _animation and _animation.has_animation(animation):
		_animation.play(animation, 0.1)
