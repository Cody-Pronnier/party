class_name RopePuller
extends Node3D
## Joueur de « Tire-Corde » : attaché à l'anneau central par sa corde, sur son rayon autour de la fosse ; il tire
## (à l'opposé de l'anneau) et donne des coups secs. L'endurance s'épuise quand on tire.
## Le serveur simule (états Active / Yank / Out) ; l'état utile au visuel est répliqué.

const STATE_ACTIVE: StringName = &"Active"
const STATE_YANK: StringName = &"Yank"
const STATE_OUT: StringName = &"Out"

const DEADZONE: float = 0.2
const RADIUS: float = 0.35

@export_group("Sidestep")
@export var side_speed: float = 2.2 ## m/s, divisé par deux en tirant.
@export_group("Stamina")
@export var stamina_max: float = 100.0
@export var stamina_drain: float = 12.0 ## Par seconde, en tirant à fond.
@export var stamina_regen: float = 15.0 ## Par seconde, sans tirer.
@export var recover_at: float = 40.0 ## Endurance à retrouver pour ne plus être épuisé.
@export_group("Yank")
@export var yank_cost: float = 20.0
@export var yank_cooldown: float = 0.9
@export var yank_time: float = 0.25

# Répliqué (la position aussi).
@export var facing: float = 0.0
@export var moving: bool = false
@export var pulling: bool = false
@export var stamina: float = 100.0
@export var exhausted: bool = false
@export var yank_count: int = 0:
	set = _set_yank_count
@export var home_angle: float = 0.0 ## Centre de sa zone de déplacement latéral.
@export var sector_half: float = 0.5 ## Demi-largeur (rad) de cette zone.
@export var is_out: bool = false:
	set = _set_out

var peer_id: int = 0
var player_name: String = ""
var player_color: Color = Color.WHITE
var controls_enabled: bool = false
## Fourni par le mini-jeu.
var game: RopePit

# Serveur.
var angle: float = 0.0 ## Angle de son rayon autour de la fosse (géré par le mini-jeu).
var effort: float = 0.0 ## Force de traction actuelle (0 → 1), lue par le mini-jeu.
var lateral: float = 0.0 ## Pas de côté demandé (-1 → 1, sens trigonométrique), lu par le mini-jeu.

var cooldown_left: float = 0.0
var _current_animation: StringName = &""
var _lean: float = 0.0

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
	facing = atan2(spawn.x, spawn.z) # Face à l'anneau (au centre).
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
	for looping: StringName in [&"idle", &"walk"]:
		if _animation.has_animation(looping):
			_animation.get_animation(looping).loop_mode = Animation.LOOP_LINEAR
	visual.rotation.y = facing
	if multiplayer.is_server():
		input.action_pressed.connect(func(action: StringName) -> void:
			if action == &"action_primary" and can_yank():
				state_machine.transition_to(STATE_YANK))
	_play(&"idle")


func _process(delta: float) -> void:
	if is_out:
		return
	visual.rotation.y = lerp_angle(visual.rotation.y, facing, 0.3)
	# Penché en arrière quand on tire (plus encore épuisé : on peine).
	var target_lean := 0.3 if pulling else (-0.15 if exhausted else 0.0)
	_lean = lerpf(_lean, target_lean, minf(delta * 10.0, 1.0))
	visual.rotation.x = _lean
	_play(&"walk" if moving or pulling else &"idle")


# --- Simulation (serveur) ----------------------------------------------------------------

## Appelé par le mini-jeu à chaque pas de simulation (ordre maîtrisé avec l'anneau).
func server_step(delta: float) -> void:
	if cooldown_left > 0.0:
		cooldown_left -= delta
	state_machine.physics_update(delta)


func flat_position() -> Vector2:
	return Vector2(position.x, position.z)


func set_flat_position(value: Vector2) -> void:
	position = Vector3(value.x, position.y, value.y)


## Direction de la corde, de l'anneau vers soi (tirer = aller dans ce sens).
func rope_direction() -> Vector2:
	var offset := flat_position() - game.knot_flat()
	return offset.normalized() if offset.length() > 0.01 else Vector2.RIGHT


func wanted_direction() -> Vector2:
	if not controls_enabled:
		return Vector2.ZERO
	var stick := input.move_direction
	if stick.length() < DEADZONE:
		return Vector2.ZERO
	return stick.limit_length(1.0)


func can_yank() -> bool:
	return controls_enabled and not is_out and state_machine.current_state_name == STATE_ACTIVE \
			and cooldown_left <= 0.0 and stamina >= yank_cost and not exhausted


## Pas de côté : composante du stick le long de la plateforme (possible même épuisé).
## Force de traction : tirer = pousser le stick à l'opposé de l'anneau (à ~50° près, pleine
## force). Tirer use l'endurance ; elle revient quand on relâche. Épuisé (endurance à zéro),
## on ne peut plus tirer du tout tant qu'on n'est pas remonté à [member recover_at].
func update_effort(direction: Vector2, delta: float) -> void:
	var pull := 0.0
	if direction.length() > 0.01 and not exhausted:
		var alignment := direction.normalized().dot(rope_direction())
		pull = clampf((alignment - 0.1) / 0.55, 0.0, 1.0) * minf(direction.length(), 1.0)
	lateral = 0.0
	if direction.length() > 0.01:
		var side := direction.dot(Vector2.from_angle(angle).rotated(PI * 0.5))
		if absf(side) > 0.3:
			lateral = clampf(side, -1.0, 1.0)
	pulling = pull > 0.15
	moving = pulling or lateral != 0.0
	if pull > 0.1:
		stamina = maxf(stamina - stamina_drain * pull * delta, 0.0)
	else:
		stamina = minf(stamina + stamina_regen * delta, stamina_max)
	if stamina <= 0.0:
		exhausted = true
	elif exhausted and stamina >= recover_at:
		exhausted = false
	effort = pull


func consume_yank() -> void:
	stamina = maxf(stamina - yank_cost, 0.0)
	cooldown_left = yank_cooldown
	yank_count += 1


func eliminate() -> void:
	if not is_out:
		state_machine.transition_to(STATE_OUT)


# --- Visuels -----------------------------------------------------------------------------

func _set_yank_count(value: int) -> void:
	var changed := value != yank_count
	yank_count = value
	if changed and is_node_ready() and game:
		game.on_puller_yanked(self)
		var tween := create_tween()
		tween.tween_property(visual, ^"scale", Vector3(1.1, 0.88, 1.1), 0.06)
		tween.tween_property(visual, ^"scale", Vector3.ONE, 0.22).set_trans(Tween.TRANS_BACK)


func _set_out(value: bool) -> void:
	is_out = value
	if is_node_ready() and value:
		_marker.visible = false
		_name_label.visible = false
		_you_arrow.visible = false
		visual.rotation.x = 0.0
		_play(&"fall")
		var tween := create_tween()
		tween.tween_property(self, ^"position:y", -5.0, 0.9).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.parallel().tween_property(visual, ^"scale", Vector3.ONE * 0.4, 0.9)
		tween.tween_callback(func() -> void: visual.visible = false)


func _play(animation: StringName) -> void:
	if animation == _current_animation:
		return
	_current_animation = animation
	if _animation and _animation.has_animation(animation):
		_animation.play(animation, 0.12)
