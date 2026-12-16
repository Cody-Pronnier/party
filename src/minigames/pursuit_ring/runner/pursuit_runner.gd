class_name PursuitRunner
extends Node3D
## Coureur de la « Course-poursuite ».
##
## Le serveur fait autorité sur [member distance] (mètres parcourus sur la piste depuis sa
## position de départ), [member speed], [member stumbling] et [member is_out]. Chaque pair en
## déduit la position sur le cercle et lisse le mouvement à l'affichage.

## Durée de la culbute hors de la piste quand on se fait rattraper.
const KNOCKOUT_TIME: float = 0.7
## Vitesse (m/s) à laquelle l'animation de course est jouée à vitesse normale.
const ANIMATION_REFERENCE_SPEED: float = 5.0

@export_group("Replicated")
@export var distance: float = 0.0
@export var speed: float = 0.0
## Faux pas : la même touche deux fois de suite, le coureur trébuche.
@export var stumbling: bool = false:
	set = _set_stumbling
## Rattrapé : éjecté de la piste.
@export var is_out: bool = false:
	set = _set_out

var peer_id: int = 0
var player_name: String = ""
var player_color: Color = Color.WHITE
## Rang de départ autour du cercle (0 … nombre de coureurs - 1).
var slot: int = 0
## Position de départ le long de la piste (mètres).
var start_offset: float = 0.0
var ring: PursuitRing
var controls_enabled: bool = false

# --- État serveur ---
var last_action: StringName = &""
var stumble_left: float = 0.0

var _shown_distance: float = 0.0
var _animation_name: StringName = &""

@onready var input: PlayerInput = $Input
@onready var visual: Node3D = $Visual
@onready var _animation: AnimationPlayer = $Visual/Soldier/AnimationPlayer
@onready var _name_label: Label3D = $NameLabel
@onready var _ring_mark: MeshInstance3D = $Ring


## Appelée par la fonction de spawn, sur TOUS les pairs, avant l'entrée dans l'arbre.
func configure(owner_peer_id: int, info: PlayerInfo, p_slot: int, offset: float, p_ring: PursuitRing) -> void:
	peer_id = owner_peer_id
	player_name = info.display_name if info else "?"
	player_color = info.color if info else Color.WHITE
	($Visual/Soldier as CharacterModel).set_player(info)
	slot = p_slot
	start_offset = offset
	ring = p_ring
	var is_bot := info != null and info.is_bot
	$Input.is_bot = is_bot
	$Input.set_multiplayer_authority(Network.SERVER_ID if is_bot else owner_peer_id)
	_place(0.0)


func _ready() -> void:
	_name_label.text = player_name
	_name_label.modulate = player_color.lightened(0.3)
	var ring_material := StandardMaterial3D.new()
	ring_material.albedo_color = player_color
	ring_material.emission_enabled = true
	ring_material.emission = player_color
	ring_material.emission_energy_multiplier = 0.8
	_ring_mark.material_override = ring_material
	if peer_id == multiplayer.get_unique_id():
		var pulse := create_tween().set_loops()
		pulse.tween_property(_ring_mark, ^"scale", Vector3.ONE * 1.25, 0.5).set_trans(Tween.TRANS_SINE)
		pulse.tween_property(_ring_mark, ^"scale", Vector3.ONE, 0.5).set_trans(Tween.TRANS_SINE)
	_play(&"idle")


func _process(delta: float) -> void:
	if is_out:
		return
	# Lissage : on suit la distance répliquée, en extrapolant avec la vitesse.
	_shown_distance += speed * delta
	_shown_distance = lerpf(_shown_distance, distance, minf(delta * 8.0, 1.0))
	_place(_shown_distance)
	if stumbling:
		return
	if speed > 0.4:
		_play(&"sprint")
		_animation.speed_scale = clampf(speed / ANIMATION_REFERENCE_SPEED, 0.5, 1.8)
	else:
		_play(&"idle")
		_animation.speed_scale = 1.0


## Position sur le cercle : le coureur regarde dans le sens de la course.
func _place(along: float) -> void:
	var at := PursuitRing.point_on_track(start_offset + along)
	var ahead := PursuitRing.point_on_track(start_offset + along + 0.5)
	transform = Transform3D(Basis.looking_at(ahead - at, Vector3.UP), at)


func _set_stumbling(value: bool) -> void:
	if value == stumbling:
		return
	stumbling = value
	if is_node_ready() and value and not is_out:
		_animation.speed_scale = 1.6
		_play(&"crouch")
		var wobble := create_tween()
		wobble.tween_property(visual, ^"rotation:z", 0.35, 0.08)
		wobble.tween_property(visual, ^"rotation:z", -0.25, 0.12)
		wobble.tween_property(visual, ^"rotation:z", 0.0, 0.15)


## Éjecté : culbute vers l'extérieur de la piste, puis reste au sol.
func _set_out(value: bool) -> void:
	if value == is_out:
		return
	is_out = value
	if not is_node_ready() or not value:
		return
	_animation.speed_scale = 1.0
	_play(&"die")
	var outward := Vector3(position.x, 0.0, position.z).normalized()
	var landing := outward * (PursuitRing.TRACK_RADIUS + 2.7) + basis.z * -1.2
	var start := position
	var tween := create_tween().set_parallel()
	tween.tween_method(func(t: float) -> void:
		position = start.lerp(landing, t) + Vector3.UP * sin(t * PI) * 2.2,
		0.0, 1.0, KNOCKOUT_TIME)
	tween.tween_property(visual, ^"rotation:x", -TAU, KNOCKOUT_TIME).as_relative()
	tween.tween_property(_name_label, ^"modulate:a", 0.35, KNOCKOUT_TIME)
	tween.tween_property(_ring_mark, ^"scale", Vector3.ZERO, 0.3)


func _play(animation: StringName) -> void:
	if animation == _animation_name or _animation == null or not _animation.has_animation(animation):
		return
	_animation_name = animation
	_animation.play(animation, 0.12)
