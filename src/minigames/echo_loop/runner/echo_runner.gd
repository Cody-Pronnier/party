class_name EchoRunner
extends Node3D
## Joueur de « Échos » : déplacement libre dans l'arène + dash.
## Le serveur simule (états Move / Dash / Out) ; position, orientation et état sont répliqués.

const STATE_MOVE: StringName = &"Move"
const STATE_DASH: StringName = &"Dash"
const STATE_OUT: StringName = &"Out"

const DEADZONE: float = 0.2
const RADIUS: float = 0.3

@export_group("Movement")
@export var speed: float = 4.4
@export var acceleration: float = 34.0
@export_group("Dash")
@export var dash_speed: float = 13.0
@export var dash_time: float = 0.18
@export var dash_cooldown: float = 2.2

# Répliqué (la position aussi).
@export var facing: float = 0.0
@export var moving: bool = false
@export var dashing: bool = false:
	set = _set_dashing
@export var dash_ready: bool = true
@export var is_out: bool = false:
	set = _set_out

var peer_id: int = 0
var player_name: String = ""
var player_color: Color = Color.WHITE
var controls_enabled: bool = false
## Fourni par le mini-jeu.
var game: EchoLoop

# Serveur.
var velocity: Vector3 = Vector3.ZERO
var cooldown_left: float = 0.0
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
	facing = atan2(spawn.x, spawn.z) # Regarde vers le centre.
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
	for looping: StringName in [&"idle", &"sprint"]:
		if _animation.has_animation(looping):
			_animation.get_animation(looping).loop_mode = Animation.LOOP_LINEAR
	visual.rotation.y = facing
	if multiplayer.is_server():
		input.action_pressed.connect(func(action: StringName) -> void:
			if action == &"action_primary" and controls_enabled \
					and state_machine.current_state_name == STATE_MOVE and cooldown_left <= 0.0:
				state_machine.transition_to(STATE_DASH))
	_play(&"idle")


func _physics_process(delta: float) -> void:
	if multiplayer.is_server():
		state_machine.physics_update(delta)


func _process(_delta: float) -> void:
	if is_out:
		return
	visual.rotation.y = lerp_angle(visual.rotation.y, facing, 0.3)
	_play(&"sprint" if moving else &"idle")


# --- Simulation (serveur) ----------------------------------------------------------------

func flat_position() -> Vector2:
	return Vector2(position.x, position.z)


## Direction demandée dans le plan (x, z), ou zéro.
func wanted_direction() -> Vector3:
	if not controls_enabled:
		return Vector3.ZERO
	var stick := input.move_direction
	if stick.length() < DEADZONE:
		return Vector3.ZERO
	return Vector3(stick.x, 0.0, stick.y).limit_length(1.0)


func tick_cooldown(delta: float) -> void:
	if cooldown_left > 0.0:
		cooldown_left -= delta
		if cooldown_left <= 0.0:
			dash_ready = true


func move_free(direction: Vector3, delta: float) -> void:
	velocity = velocity.move_toward(direction * speed, acceleration * delta)
	_apply_velocity(delta)


func start_dash() -> void:
	dashing = true
	dash_ready = false
	cooldown_left = dash_cooldown


func dash_step(direction: Vector3, delta: float) -> void:
	velocity = direction * dash_speed
	_apply_velocity(delta)
	velocity = direction * speed


func eliminate() -> void:
	if not is_out:
		state_machine.transition_to(STATE_OUT)


func _apply_velocity(delta: float) -> void:
	position += velocity * delta
	var limit := EchoLoop.ARENA_HALF - Vector2.ONE * RADIUS
	position.x = clampf(position.x, -limit.x, limit.x)
	position.z = clampf(position.z, -limit.y, limit.y)
	moving = velocity.length() > 0.4
	if moving:
		facing = atan2(-velocity.x, -velocity.z)


# --- Visuels -----------------------------------------------------------------------------

func _set_dashing(value: bool) -> void:
	var started := value and not dashing
	dashing = value
	if started and is_node_ready():
		game.on_runner_dashed(self)
		var tween := create_tween()
		tween.tween_property(visual, ^"scale", Vector3(0.8, 1.15, 0.8), 0.06)
		tween.tween_property(visual, ^"scale", Vector3.ONE, 0.2).set_trans(Tween.TRANS_BACK)


func _set_out(value: bool) -> void:
	is_out = value
	if is_node_ready() and value:
		_marker.visible = false
		_name_label.visible = false
		_you_arrow.visible = false
		_play(&"die")
		var tween := create_tween()
		tween.tween_interval(0.9)
		tween.tween_property(visual, ^"scale", Vector3.ZERO, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)


func _play(animation: StringName) -> void:
	if animation == _current_animation:
		return
	_current_animation = animation
	if _animation and _animation.has_animation(animation):
		_animation.play(animation, 0.1)
