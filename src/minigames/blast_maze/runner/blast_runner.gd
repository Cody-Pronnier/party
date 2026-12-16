class_name BlastRunner
extends Node3D
## Joueur de « Labyrinthe explosif » : se déplace dans les couloirs de la grille et pose des bombes.
## Le serveur simule (états Alive / Out) ; position, orientation, état et bonus sont répliqués.

const STATE_ALIVE: StringName = &"Alive"
const STATE_OUT: StringName = &"Out"

const DEADZONE: float = 0.35
## Décalage minimal (en cases) vers un couloir voisin pour y glisser quand on bute sur un obstacle.
const CORNER_ASSIST: float = 0.15

@export_group("Movement")
@export var base_speed: float = 3.4 ## Cases par seconde.
@export var speed_step: float = 0.55
@export var max_speed_level: int = 4
@export_group("Bombs")
@export var start_bombs: int = 1
@export var start_range: int = 2
@export var max_bombs: int = 6
@export var max_range: int = 7

# Répliqué (la position aussi).
@export var facing: float = 0.0
@export var moving: bool = false
@export var is_out: bool = false:
	set = _set_out
@export var bomb_capacity: int = 1
@export var blast_range: int = 2
@export var speed_level: int = 0

var peer_id: int = 0
var player_name: String = ""
var player_color: Color = Color.WHITE
var controls_enabled: bool = false
## Fourni par le mini-jeu.
var game: BlastMaze

# Serveur.
var bombs_down: int = 0
var last_direction: Vector2i = Vector2i(0, 1)
var stun_left: float = 0.0 ## Étourdi par un fantôme : ne bouge plus (serveur).
var _current_animation: StringName = &""

@onready var input: PlayerInput = $Input
@onready var state_machine: StateMachine = $StateMachine
@onready var visual: Node3D = $Visual
@onready var _animation: AnimationPlayer = $Visual/Soldier/AnimationPlayer
@onready var _marker: MeshInstance3D = $Marker
@onready var _name_label: Label3D = $NameLabel
@onready var _you_arrow: MeshInstance3D = $YouArrow


func configure(owner_peer_id: int, info: PlayerInfo, start_cell: Vector2i) -> void:
	peer_id = owner_peer_id
	player_name = info.display_name if info else "?"
	player_color = info.color if info else Color.WHITE
	($Visual/Soldier as CharacterModel).set_player(info)
	position = BlastGrid.cell_to_world(start_cell)
	facing = atan2(position.x, position.z)
	bomb_capacity = start_bombs
	blast_range = start_range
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
			if action == &"action_primary" and state_machine.current_state_name == STATE_ALIVE:
				game.server_place_bomb(self))
	_play(&"idle")


func _physics_process(delta: float) -> void:
	if multiplayer.is_server() and game and game.grid.is_built():
		state_machine.physics_update(delta)


func _process(_delta: float) -> void:
	if is_out:
		return
	visual.rotation.y = lerp_angle(visual.rotation.y, facing, 0.3)
	_play(&"sprint" if moving else &"idle")


# --- Simulation (serveur) ----------------------------------------------------------------

func cell() -> Vector2i:
	return BlastGrid.world_to_cell(position)


func speed() -> float:
	return base_speed + speed_step * speed_level


## Direction demandée (un seul axe), ou zéro.
func wanted_direction() -> Vector2i:
	if not controls_enabled:
		return Vector2i.ZERO
	var stick := input.move_direction
	if stick.length() < DEADZONE:
		return Vector2i.ZERO
	if absf(stick.x) > absf(stick.y) * 1.15:
		return Vector2i(int(signf(stick.x)), 0)
	if absf(stick.y) > absf(stick.x) * 1.15:
		return Vector2i(0, int(signf(stick.y)))
	# Diagonale : on garde l'axe perpendiculaire au dernier pour tourner aux intersections.
	return Vector2i(0, int(signf(stick.y))) if last_direction.x != 0 else Vector2i(int(signf(stick.x)), 0)


## Avance dans [param direction] en restant dans les couloirs. On s'aligne d'abord sur la
## rangée / colonne si on en est décalé, et on glisse dans un couloir voisin si l'on est
## presque en face (aide aux virages).
func move_on_grid(direction: Vector2i, delta: float) -> void:
	moving = direction != Vector2i.ZERO
	if not moving:
		return
	facing = atan2(-float(direction.x), -float(direction.y))
	last_direction = direction
	var step := speed() * delta
	var grid := BlastGrid.world_to_grid(position)
	var along := 0 if direction.x != 0 else 1 # Axe du mouvement.
	var across := 1 - along
	var sign_along := float(direction.x + direction.y)
	var here := Vector2i(roundi(grid.x), roundi(grid.y))
	var lane := float(here[across])
	var offset := grid[across] - lane
	var ahead := here + direction
	if game.is_walkable(ahead, self):
		if absf(offset) > 0.02:
			# S'aligner d'abord sur le couloir.
			grid[across] = move_toward(grid[across], lane, step)
		else:
			grid[across] = lane
			grid[along] += sign_along * step
	else:
		# Bloqué : on avance jusqu'au centre de la case, et on glisse vers un couloir libre voisin.
		var center := float(here[along])
		if (center - grid[along]) * sign_along > 0.0:
			grid[along] = move_toward(grid[along], center, step)
		elif absf(offset) > CORNER_ASSIST:
			var side := Vector2i.ZERO
			side[across] = int(signf(offset))
			if game.is_walkable(here + side + direction, self) and game.is_walkable(here + side, self):
				grid[across] = move_toward(grid[across], lane + signf(offset), step)
		else:
			moving = false
	position = BlastGrid.grid_to_world(grid)


func eliminate() -> void:
	if not is_out:
		state_machine.transition_to(STATE_OUT)


# --- Visuels -----------------------------------------------------------------------------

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
