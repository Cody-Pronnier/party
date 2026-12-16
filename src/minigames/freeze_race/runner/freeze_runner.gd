class_name FreezeRunner
extends Node3D
## Coureur du mini-jeu « Un, deux, trois… soleil ! ».
##
## Le serveur fait autorité sur [member progress] (distance parcourue) et [member is_caught] ;
## chaque pair en déduit la position et lisse le mouvement à l'affichage.
## La combinaison à taper n'est connue que du serveur (et du joueur concerné, via RPC).

@export_group("Replicated")
## Distance parcourue depuis la ligne de départ (mètres).
@export var progress: float = 0.0
## Pris en flagrant délit : immobilisé jusqu'au prochain décompte.
@export var is_caught: bool = false:
	set = _set_caught

var peer_id: int = 0
var player_name: String = ""
var player_color: Color = Color.WHITE
var start_position: Vector3
var controls_enabled: bool = false

# --- État serveur ---
## Dernière touche d'avancée utilisée : il faut alterner les deux.
var last_action: StringName = &""
var combo_letters: PackedStringArray = []
var combo_pads: PackedInt32Array = []
var combo_step: int = 0
var combo_done: bool = false

var _was_moving: bool = false

@onready var input: PlayerInput = $Input
@onready var visual: Node3D = $Visual
@onready var _animation: AnimationPlayer = $Visual/Soldier/AnimationPlayer
@onready var _name_label: Label3D = $NameLabel
@onready var _ring: MeshInstance3D = $Ring


## Appelée par la fonction de spawn, sur TOUS les pairs, avant l'entrée dans l'arbre.
func configure(owner_peer_id: int, info: PlayerInfo, start: Vector3) -> void:
	peer_id = owner_peer_id
	player_name = info.display_name if info else "?"
	player_color = info.color if info else Color.WHITE
	($Visual/Soldier as CharacterModel).set_player(info)
	start_position = start
	position = start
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
		pulse.tween_property(_ring, ^"scale", Vector3.ONE * 1.25, 0.5).set_trans(Tween.TRANS_SINE)
		pulse.tween_property(_ring, ^"scale", Vector3.ONE, 0.5).set_trans(Tween.TRANS_SINE)
	for looping: StringName in [&"sprint", &"idle"]:
		if _animation.has_animation(looping):
			_animation.get_animation(looping).loop_mode = Animation.LOOP_LINEAR
	_play(&"idle")


func _process(delta: float) -> void:
	# Lissage : la position suit la progression répliquée (y compris le recul quand on est pris).
	var target_z := start_position.z - progress
	var gap := target_z - position.z
	position.z += gap * minf(delta * 10.0, 1.0)
	var moving := gap < -0.03 and not is_caught
	if moving != _was_moving:
		_was_moving = moving
		_play(&"sprint" if moving else &"idle")


func reset_combo() -> void:
	combo_letters = []
	combo_pads = []
	combo_step = 0
	combo_done = false


func _set_caught(value: bool) -> void:
	if value == is_caught:
		return
	is_caught = value
	if not is_node_ready():
		return
	if value:
		_play(&"die")
		var flash := create_tween()
		flash.tween_property(visual, ^"scale", Vector3(1.2, 0.8, 1.2), 0.08)
		flash.tween_property(visual, ^"scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK)
	else:
		_play(&"idle")
		_was_moving = false


func _play(animation: StringName) -> void:
	if _animation and _animation.has_animation(animation):
		_animation.play(animation, 0.12)
