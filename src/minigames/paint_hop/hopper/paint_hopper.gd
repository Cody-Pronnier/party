class_name PaintHopper
extends Node3D
## Joueur de « Saute-Peinture » : il bondit de case en case sur la grille.
## Le serveur simule (états Idle / Hop / Stunned) ; position, orientation et états sont répliqués,
## les animations sont calculées sur chaque pair.

const STATE_IDLE: StringName = &"Idle"
const STATE_HOP: StringName = &"Hop"
const STATE_STUNNED: StringName = &"Stunned"

## Seuil du stick en dessous duquel on ne bouge pas.
const DEADZONE: float = 0.35

@export_group("Hop")
@export var hop_time: float = 0.2
@export var hop_height: float = 0.5
@export_group("Splash")
@export var splash_cooldown: float = 4.0
## Un appui pendant un bond est gardé en mémoire jusqu'à l'atterrissage.
@export var splash_buffer: float = 0.3
@export var stun_time: float = 1.0

# Répliqué (la position aussi).
@export var facing: float = 0.0
@export var stunned: bool = false
@export var splash_ready: bool = true

var peer_id: int = 0
var player_name: String = ""
var player_color: Color = Color.WHITE
var controls_enabled: bool = false
## Fourni par le mini-jeu (serveur).
var game: PaintHop

# Serveur.
var cell: Vector2i = Vector2i.ZERO
var target_cell: Vector2i = Vector2i.ZERO
var hop_progress: float = 0.0
var stun_left: float = 0.0
var splash_cooldown_left: float = 0.0
var splash_request_left: float = 0.0
var last_direction: Vector2i = Vector2i(0, 1)

var _current_animation: StringName = &""

@onready var input: PlayerInput = $Input
@onready var state_machine: StateMachine = $StateMachine
@onready var visual: Node3D = $Visual
@onready var _animation: AnimationPlayer = $Visual/Soldier/AnimationPlayer
@onready var _marker: MeshInstance3D = $Marker
@onready var _name_label: Label3D = $NameLabel
@onready var _you_arrow: MeshInstance3D = $YouArrow
@onready var _stars: Node3D = $Stars


func configure(owner_peer_id: int, info: PlayerInfo, start_cell: Vector2i) -> void:
	peer_id = owner_peer_id
	player_name = info.display_name if info else "?"
	player_color = info.color if info else Color.WHITE
	($Visual/Soldier as CharacterModel).set_player(info)
	cell = start_cell
	target_cell = start_cell
	position = PaintBoard.cell_to_world(start_cell)
	# Tout le monde regarde vers le centre au départ.
	var to_center := -position
	facing = atan2(-to_center.x, -to_center.z)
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
	_stars.visible = false
	for looping: StringName in [&"idle", &"crouch"]:
		if _animation.has_animation(looping):
			_animation.get_animation(looping).loop_mode = Animation.LOOP_LINEAR
	visual.rotation.y = facing
	if multiplayer.is_server():
		input.action_pressed.connect(func(action: StringName) -> void:
			if action == &"action_primary":
				splash_request_left = splash_buffer)
	_play(&"idle")


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	stun_left = maxf(stun_left - delta, 0.0)
	splash_cooldown_left = maxf(splash_cooldown_left - delta, 0.0)
	splash_request_left = maxf(splash_request_left - delta, 0.0)
	splash_ready = splash_cooldown_left <= 0.0
	if game == null:
		return
	state_machine.physics_update(delta)
	# L'éclaboussure part au sol (entre deux bonds si on maintient une direction).
	if splash_request_left > 0.0 and splash_ready and controls_enabled \
			and state_machine.current_state_name == STATE_IDLE:
		splash_request_left = 0.0
		splash_cooldown_left = splash_cooldown
		splash_ready = false
		game.server_splash(self)


func _process(_delta: float) -> void:
	_stars.visible = stunned
	if stunned:
		_stars.rotation.y += _delta * 6.0
		visual.rotation.y += _delta * 9.0
	else:
		visual.rotation.y = lerp_angle(visual.rotation.y, facing, 0.35)
	var animation := &"idle"
	if stunned:
		animation = &"crouch"
	elif position.y > 0.04:
		animation = &"jump"
	_play(animation)


# --- Simulation (serveur) ----------------------------------------------------------------

## Direction demandée sur la grille (un seul axe), ou zéro.
func wanted_direction() -> Vector2i:
	if not controls_enabled or stun_left > 0.0:
		return Vector2i.ZERO
	var stick := input.move_direction
	if stick.length() < DEADZONE:
		return Vector2i.ZERO
	var horizontal := Vector2i(int(signf(stick.x)), 0)
	var vertical := Vector2i(0, int(signf(stick.y)))
	if absf(stick.x) > absf(stick.y) * 1.15:
		return horizontal
	if absf(stick.y) > absf(stick.x) * 1.15:
		return vertical
	# Diagonale : on alterne pour avancer en escalier.
	return vertical if last_direction.x != 0 else horizontal


## Tente un bond dans [param direction]. Renvoie vrai si le bond commence.
func try_hop(direction: Vector2i) -> bool:
	facing = atan2(-float(direction.x), -float(direction.y))
	var next := cell + direction
	if not game.is_cell_free(next, self):
		return false
	last_direction = direction
	target_cell = next
	hop_progress = 0.0
	state_machine.transition_to(STATE_HOP)
	return true


## Case occupée (celle d'arrivée pendant un bond compte aussi).
func occupies(which: Vector2i) -> bool:
	return which == cell or (state_machine.current_state_name == STATE_HOP and which == target_cell)


func is_hopping() -> bool:
	return state_machine.current_state_name == STATE_HOP


func get_stunned() -> void:
	stun_left = stun_time
	if state_machine.current_state_name == STATE_IDLE:
		state_machine.transition_to(STATE_STUNNED)


# --- Visuels -----------------------------------------------------------------------------

func _play(animation: StringName) -> void:
	if animation == _current_animation:
		return
	_current_animation = animation
	if _animation and _animation.has_animation(animation):
		_animation.play(animation, 0.08)
