class_name GuardPaddle
extends Node3D
## Vaisseau-palette d'un joueur : glisse le long de son but et renvoie les billes.
##
## Simulation serveur : le client envoie ses commandes ([PlayerInput]), le serveur fait
## évoluer [member offset] / [member lunge] et les réplique. Chaque pair en déduit la
## position à partir de la géométrie de l'arène (identique partout).
## États : Move, Smash, Out.

const STATE_MOVE: StringName = &"Move"
const STATE_SMASH: StringName = &"Smash"
const STATE_OUT: StringName = &"Out"
const RADIUS: float = 0.45

@export_group("Movement")
@export var max_speed: float = 12.0
@export var acceleration: float = 90.0

@export_group("Smash")
@export var smash_duration: float = 0.22
@export var smash_reach: float = 0.9
@export var smash_cooldown: float = 0.6

@export_group("Replicated")
## Position le long du but (0 = milieu, positif = vers la droite du joueur).
@export var offset: float = 0.0
## Avancée vers le centre pendant un coup de boutoir.
@export var lunge: float = 0.0
@export var is_smashing: bool = false:
	set = _set_smashing
@export var is_out: bool = false:
	set = _set_out

var peer_id: int = 0
var side: int = 0
var player_color: Color = Color.WHITE
## Demi-longueur du segment de collision (hors rayon).
var half_length: float = 1.5
## Vitesse latérale (serveur).
var velocity: float = 0.0
var controls_enabled: bool = false
var smash_cooldown_left: float = 0.0

var _arena: MarbleArena
var _limit: float = 5.0
var _visual_offset: float = 0.0
var _bank: float = 0.0

@onready var input: PlayerInput = $Input
@onready var state_machine: StateMachine = $StateMachine
@onready var _visual: Node3D = $Visual
@onready var _smash_sound: AudioStreamPlayer3D = $SmashSound


## Appelée par la fonction de spawn, sur TOUS les pairs, avant l'entrée dans l'arbre.
func configure(owner_peer_id: int, info: PlayerInfo, arena: MarbleArena, side_index: int) -> void:
	peer_id = owner_peer_id
	side = side_index
	player_color = info.color if info else Color.WHITE
	_arena = arena
	half_length = clampf(arena.side_length * 0.11, 1.3, 2.1)
	_limit = arena.goal_half_width - half_length + 0.4
	var is_bot := info != null and info.is_bot
	$Input.is_bot = is_bot
	$Input.set_multiplayer_authority(Network.SERVER_ID if is_bot else owner_peer_id)


func _ready() -> void:
	_build_visual()
	_update_transform(0.0)
	input.action_pressed.connect(_on_action_pressed)


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	smash_cooldown_left = maxf(smash_cooldown_left - delta, 0.0)
	state_machine.physics_update(delta)


func _process(delta: float) -> void:
	_update_transform(delta)


# --- Outils utilisés par les états et le mini-jeu (serveur) ------------------------------

## Fait glisser la palette selon la commande gauche / droite du joueur.
func slide(delta: float, speed_factor: float) -> void:
	var wish := input.move_direction.x if controls_enabled else 0.0
	velocity = move_toward(velocity, clampf(wish, -1.0, 1.0) * max_speed * speed_factor, acceleration * delta)
	offset += velocity * delta
	if absf(offset) > _limit:
		offset = signf(offset) * _limit
		velocity = 0.0


## Centre du segment de collision, dans le repère du monde.
func get_center() -> Vector3:
	return _arena.paddle_position(side, offset, lunge)


func get_axis() -> Vector3:
	return _arena.side_right(side)


func can_smash() -> bool:
	return controls_enabled and smash_cooldown_left <= 0.0 \
			and state_machine.current_state_name == STATE_MOVE


func knock_out() -> void:
	if is_out:
		return
	state_machine.transition_to(STATE_OUT)
	is_out = true


func _on_action_pressed(action: StringName) -> void:
	if action == &"action_primary" and can_smash():
		state_machine.transition_to(STATE_SMASH)


# --- Visuels (tous les pairs) ------------------------------------------------------------

func _update_transform(delta: float) -> void:
	if _arena == null:
		return
	# Inclinaison dans les virages, déduite du déplacement (fonctionne aussi côté client).
	if delta > 0.0:
		var lateral_speed := (offset - _visual_offset) / delta
		_bank = lerpf(_bank, clampf(-lateral_speed * 0.03, -0.35, 0.35), minf(delta * 10.0, 1.0))
	_visual_offset = offset
	transform = Transform3D(_arena.side_transform(side).basis, get_center())
	_visual.rotation.z = _bank
	# Léger flottement.
	if not is_out:
		_visual.position.y = sin(Time.get_ticks_msec() * 0.004 + side) * 0.05


func _set_out(value: bool) -> void:
	is_out = value
	if not is_node_ready() or not value:
		return
	# Le vaisseau s'enfonce dans le sol.
	var tween := create_tween().set_parallel()
	tween.tween_property(_visual, ^"position:y", -1.2, 0.6).set_ease(Tween.EASE_IN)
	tween.tween_property(_visual, ^"scale", Vector3(1.0, 0.4, 1.0), 0.6)


func _set_smashing(value: bool) -> void:
	if value == is_smashing:
		return
	is_smashing = value
	if value and is_node_ready():
		_play_smash_feedback()


func _play_smash_feedback() -> void:
	_smash_sound.pitch_scale = randf_range(0.95, 1.1)
	_smash_sound.play()
	var tween := create_tween()
	tween.tween_property(_visual, ^"scale", Vector3(1.1, 0.85, 1.2), 0.06)
	tween.tween_property(_visual, ^"scale", Vector3.ONE, 0.18)


func _build_visual() -> void:
	var hull_material := StandardMaterial3D.new()
	hull_material.albedo_color = player_color
	hull_material.metallic = 0.35
	hull_material.roughness = 0.3
	var trim_material := StandardMaterial3D.new()
	trim_material.albedo_color = Color(0.92, 0.94, 1.0)
	trim_material.metallic = 0.5
	trim_material.roughness = 0.25
	var glass_material := StandardMaterial3D.new()
	glass_material.albedo_color = Color(0.55, 0.85, 1.0, 0.7)
	glass_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_material.metallic = 0.2
	glass_material.roughness = 0.05
	glass_material.emission_enabled = true
	glass_material.emission = Color(0.3, 0.6, 1.0)
	glass_material.emission_energy_multiplier = 0.4
	var engine_material := StandardMaterial3D.new()
	engine_material.albedo_color = player_color.lightened(0.5)
	engine_material.emission_enabled = true
	engine_material.emission = player_color.lightened(0.3)
	engine_material.emission_energy_multiplier = 3.0

	# Coque : capsule couchée le long du but.
	var hull := CapsuleMesh.new()
	hull.radius = RADIUS
	hull.height = half_length * 2.0 + RADIUS * 2.0
	hull.material = hull_material
	_add_part(hull, Vector3(0.0, 0.55, 0.0), Vector3(0.0, 0.0, PI * 0.5), Vector3.ONE)

	# Pare-chocs avant (côté centre de l'arène = -Z local).
	var bumper := BoxMesh.new()
	bumper.size = Vector3(half_length * 2.0, 0.18, 0.18)
	bumper.material = trim_material
	_add_part(bumper, Vector3(0.0, 0.55, -RADIUS + 0.05), Vector3.ZERO, Vector3.ONE)

	# Cockpit.
	var cockpit := SphereMesh.new()
	cockpit.radius = 0.38
	cockpit.height = 0.5
	cockpit.material = glass_material
	_add_part(cockpit, Vector3(0.0, 0.95, 0.1), Vector3.ZERO, Vector3(1.3, 1.0, 1.0))

	# Réacteurs à l'arrière.
	for sign_x: float in [-1.0, 1.0]:
		var pod := CylinderMesh.new()
		pod.top_radius = 0.2
		pod.bottom_radius = 0.26
		pod.height = 0.5
		pod.material = trim_material
		_add_part(pod, Vector3(sign_x * half_length * 0.6, 0.55, 0.45), Vector3(PI * 0.5, 0.0, 0.0), Vector3.ONE)
		var flame := SphereMesh.new()
		flame.radius = 0.17
		flame.height = 0.34
		flame.material = engine_material
		_add_part(flame, Vector3(sign_x * half_length * 0.6, 0.55, 0.72), Vector3.ZERO, Vector3(1.0, 1.0, 1.4))

	# Ombre de sustentation sous le vaisseau.
	var hover := CylinderMesh.new()
	hover.top_radius = 1.0
	hover.bottom_radius = 1.0
	hover.height = 0.02
	var hover_material := StandardMaterial3D.new()
	hover_material.albedo_color = Color(player_color, 0.35)
	hover_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hover_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hover.material = hover_material
	_add_part(hover, Vector3(0.0, 0.02, 0.0), Vector3.ZERO, Vector3(half_length + RADIUS, 1.0, 0.55))


func _add_part(mesh: Mesh, position_: Vector3, rotation_: Vector3, scale_: Vector3) -> void:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.position = position_
	part.rotation = rotation_
	part.scale = scale_
	_visual.add_child(part)
