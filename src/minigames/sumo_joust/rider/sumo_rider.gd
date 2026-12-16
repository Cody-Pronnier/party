class_name SumoRider
extends CharacterBody3D
## Joueur du mini-jeu « Joute » : un cavalier sur sa monture.
##
## Simulation 100 % serveur : le client envoie ses commandes ([PlayerInput]) et reçoit
## position / rotation / état via le StateSynchronizer. La logique de mouvement est
## découpée en états (Move, Dash, Stunned, Eliminated) dans la StateMachine enfant.

## Émis côté serveur quand le cavalier tombe de l'arène.
signal eliminated(peer_id: int)

const SHIELD: PackedScene = preload("res://assets/models/KayKit_Adventurers_2.0_FREE/Assets/gltf/shield_round_color.gltf")
const STATE_MOVE: StringName = &"Move"
const STATE_DASH: StringName = &"Dash"
const STATE_STUNNED: StringName = &"Stunned"
const STATE_ELIMINATED: StringName = &"Eliminated"

@export_group("Movement")
@export var move_speed: float = 7.0
## Sur la glace : accélération faible…
@export var acceleration: float = 10.0
## …et peu de freinage quand on lâche la direction : on glisse.
@export var friction: float = 3.0
@export var turn_speed: float = 12.0
@export var gravity: float = 25.0
@export var fall_limit: float = -2.2

@export_group("Dash")
@export var dash_speed: float = 18.0
@export var dash_duration: float = 0.22
@export var dash_cooldown: float = 1.0
@export var hit_force: float = 9.5
@export var hit_lift: float = 2.5

@export_group("Knockback")
@export var stun_duration: float = 0.45
@export var knockback_friction: float = 3.2
@export var bump_force: float = 2.5

@export_group("Replicated")
@export var is_eliminated: bool = false:
	set = _set_eliminated
@export var is_dashing: bool = false:
	set = _set_dashing

var peer_id: int = 0
var player_name: String = ""
var player_color: Color = Color.WHITE
## Contrôles actifs uniquement pendant la manche (géré par le mini-jeu, côté serveur).
var controls_enabled: bool = false
var dash_cooldown_left: float = 0.0

var _visual_tween: Tween

@onready var input: PlayerInput = $Input
@onready var state_machine: StateMachine = $StateMachine
@onready var visual: Node3D = $Visual
@onready var _soldier_animation: AnimationPlayer = $Visual/Soldier/AnimationPlayer
@onready var _name_label: Label3D = $NameLabel
@onready var _ring: MeshInstance3D = $Ring
@onready var _collision: CollisionShape3D = $CollisionShape3D
@onready var _dash_sound: AudioStreamPlayer3D = $DashSound
@onready var _hit_sound: AudioStreamPlayer3D = $HitSound


## Appelée par la fonction de spawn, sur TOUS les pairs, avant l'entrée dans l'arbre.
func configure(owner_peer_id: int, info: PlayerInfo) -> void:
	peer_id = owner_peer_id
	player_name = info.display_name if info else "?"
	player_color = info.color if info else Color.WHITE
	($Visual/Soldier as CharacterModel).set_player(info)
	($Visual/Bear as PolarBear).species = info.mount if info else Cosmetics.Mount.POLAR_BEAR
	# Le joueur contrôle ses commandes (sauf un bot : c'est le serveur) ;
	# le serveur garde toujours l'autorité sur le corps.
	var is_bot := info != null and info.is_bot
	$Input.is_bot = is_bot
	$Input.set_multiplayer_authority(Network.SERVER_ID if is_bot else owner_peer_id)


func _ready() -> void:
	($Visual/Bear as PolarBear).set_player_color(player_color)
	_name_label.text = player_name
	_name_label.modulate = player_color.lightened(0.3)
	var ring_material := StandardMaterial3D.new()
	ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_material.albedo_color = player_color
	_ring.material_override = ring_material
	# Anneau de couleur sous chaque cavalier ; celui du joueur local « respire ».
	if peer_id == multiplayer.get_unique_id():
		var pulse := create_tween().set_loops()
		pulse.tween_property(_ring, ^"scale", Vector3.ONE * 1.2, 0.5).set_trans(Tween.TRANS_SINE)
		pulse.tween_property(_ring, ^"scale", Vector3.ONE, 0.5).set_trans(Tween.TRANS_SINE)
	($Visual/Soldier as CharacterModel).attach(SHIELD, &"handslot.l")
	if _soldier_animation.has_animation(&"drive"):
		_soldier_animation.get_animation(&"drive").loop_mode = Animation.LOOP_LINEAR
	_soldier_animation.animation_finished.connect(func(_name: StringName) -> void: _play_rider_animation(&"drive"))
	_play_rider_animation(&"drive")

	state_machine.active = multiplayer.is_server()
	if multiplayer.is_server():
		input.action_pressed.connect(_on_action_pressed)


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server() or is_eliminated:
		return
	dash_cooldown_left = maxf(dash_cooldown_left - delta, 0.0)
	state_machine.physics_update(delta)
	if global_position.y < fall_limit:
		eliminate()


# --- Outils utilisés par les états (serveur) ---------------------------------------------

func get_move_input() -> Vector3:
	if not controls_enabled:
		return Vector3.ZERO
	return Vector3(input.move_direction.x, 0.0, input.move_direction.y).limit_length(1.0)


func get_facing() -> Vector3:
	return -visual.global_basis.z


func turn_towards(direction: Vector3, delta: float) -> void:
	if direction.length_squared() < 0.01:
		return
	var target_angle := atan2(-direction.x, -direction.z)
	visual.rotation.y = lerp_angle(visual.rotation.y, target_angle, 1.0 - exp(-turn_speed * delta))


func face_instantly(direction: Vector3) -> void:
	visual.rotation.y = atan2(-direction.x, -direction.z)


func apply_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= gravity * delta


## Déplace le corps et retourne les autres cavaliers percutés pendant ce déplacement.
func move_and_get_hits() -> Array[SumoRider]:
	move_and_slide()
	var hits: Array[SumoRider] = []
	for i in get_slide_collision_count():
		var other := get_slide_collision(i).get_collider() as SumoRider
		if other and not other.is_eliminated and other not in hits:
			hits.append(other)
	return hits


func direction_to_rider(other: SumoRider) -> Vector3:
	var direction := other.global_position - global_position
	direction.y = 0.0
	return direction.normalized() if direction.length_squared() > 0.0001 else get_facing()


func can_dash() -> bool:
	return controls_enabled and dash_cooldown_left <= 0.0 and is_on_floor() \
		and state_machine.current_state_name == STATE_MOVE


## (Serveur) Projette ce cavalier dans [param direction].
func receive_hit(direction: Vector3, force: float) -> void:
	if is_eliminated:
		return
	velocity = direction * force + Vector3.UP * hit_lift
	state_machine.transition_to(STATE_STUNNED)
	_rpc_hit_feedback.rpc()


func eliminate() -> void:
	if is_eliminated:
		return
	state_machine.transition_to(STATE_ELIMINATED)
	is_eliminated = true
	eliminated.emit(peer_id)


func _on_action_pressed(action: StringName) -> void:
	if action == &"action_primary" and can_dash():
		state_machine.transition_to(STATE_DASH)


# --- Retours visuels (tous les pairs) ----------------------------------------------------

func _set_eliminated(value: bool) -> void:
	is_eliminated = value
	visible = not value
	if is_node_ready():
		_collision.set_deferred(&"disabled", value)


func _set_dashing(value: bool) -> void:
	if value == is_dashing:
		return
	is_dashing = value
	if not is_node_ready():
		return
	_play_squash(Vector3(0.85, 0.9, 1.3) if value else Vector3.ONE, 0.08 if value else 0.2)
	if value:
		_dash_sound.pitch_scale = randf_range(0.9, 1.1)
		_dash_sound.play()
		_play_rider_animation(&"attack-melee-right")
	else:
		_play_rider_animation(&"drive")


@rpc("authority", "call_local", "unreliable")
func _rpc_hit_feedback() -> void:
	if peer_id == Network.local_peer_id():
		Achievements.bump_round(&"joust_hit")
	_play_squash(Vector3(1.3, 0.75, 1.3), 0.06)
	_visual_tween.tween_property(visual, ^"scale", Vector3.ONE, 0.35) \
		.set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_hit_sound.pitch_scale = randf_range(0.85, 1.15)
	_hit_sound.play()
	if peer_id == multiplayer.get_unique_id():
		Settings.vibrate(0.4, 0.8, 0.25)


func _play_squash(target_scale: Vector3, duration: float) -> void:
	if _visual_tween:
		_visual_tween.kill()
	_visual_tween = create_tween()
	_visual_tween.tween_property(visual, ^"scale", target_scale, duration)


## Animation du cavalier (modèle Kenney), si elle existe.
func _play_rider_animation(animation: StringName) -> void:
	if _soldier_animation and _soldier_animation.has_animation(animation):
		_soldier_animation.play(animation, 0.1)
