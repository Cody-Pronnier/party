class_name GolfBall
extends RigidBody3D
## Balle de golf d'un joueur.
##
## Physique 100 % serveur (RigidBody3D, rotation bloquée : la balle glisse et ralentit par
## amortissement, le roulement n'est qu'un effet visuel). Les clients la gardent figée et
## reçoivent sa position par le StateSynchronizer.
##
## Le joueur qui la contrôle vise et dose localement (nœud [GolfAim], répliqué pour que tout
## le monde voie sa flèche), puis envoie son tir au serveur. On ne peut tirer que balle arrêtée.

const RADIUS: float = 0.42
## Vitesse de tir à puissance nulle / maximale (m/s).
const MIN_SHOT: float = 2.0
const MAX_SHOT: float = 15.0
## En dessous, la balle est considérée arrêtée (on peut retirer).
const STOP_SPEED: float = 0.3
## Durée d'un aller (0 → 1) de la jauge de puissance.
const CHARGE_PERIOD: float = 1.1
const AIM_SPEED: float = 2.2
## Visée de précision (action secondaire maintenue).
const AIM_SPEED_FINE: float = 0.5
const FALL_LIMIT: float = -2.5
## Amortissement (fraction de vitesse perdue par seconde) : portée d'un tir ≈ vitesse / DAMPING.
const DAMPING: float = 0.8

## Émis côté serveur quand la balle tombe du parcours.
signal fell(ball: GolfBall)

@export_group("Replicated")
@export var is_ready: bool = false
@export var strokes: int = 0
@export var is_out: bool = false:
	set = _set_out
@export var is_sunk: bool = false:
	set = _set_sunk

var peer_id: int = 0
var player_name: String = ""
var player_color: Color = Color.WHITE
var controls_enabled: bool = false
var is_bot: bool = false

# --- État serveur ---
var last_shot_position: Vector3

## Dernière balle adverse qui nous a touchés, et quand (secondes).
var last_hitter: int = 0
var last_hit_time: float = -100.0
var _settle_delay: float = 0.0
var _falling: bool = false
var _stuck_time: float = 0.0
var _teleport_to := Vector3.INF
## Vitesse au plan à la fin de la frame physique précédente (pour savoir qui a frappé).
var _speed_before: float = 0.0

var _charge_time: float = 0.0
var _previous_position: Vector3

@onready var aim: GolfAim = $Aim
@onready var _visual: Node3D = $Visual
@onready var _arrow: Node3D = $Arrow
@onready var _arrow_shaft: MeshInstance3D = $Arrow/Shaft
@onready var _arrow_head: MeshInstance3D = $Arrow/Head
@onready var _name_label: Label3D = $NameLabel
@onready var _ring: MeshInstance3D = $Ring
@onready var _hit_sound: AudioStreamPlayer3D = $HitSound
@onready var _shot_sound: AudioStreamPlayer3D = $ShotSound


## Appelée par la fonction de spawn, sur TOUS les pairs, avant l'entrée dans l'arbre.
func configure(owner_peer_id: int, info: PlayerInfo, at: Vector3) -> void:
	peer_id = owner_peer_id
	player_name = info.display_name if info else "?"
	player_color = info.color if info else Color.WHITE
	is_bot = info != null and info.is_bot
	position = at + Vector3.UP * RADIUS
	last_shot_position = position
	$Aim.set_multiplayer_authority(Network.SERVER_ID if is_bot else owner_peer_id)


func _ready() -> void:
	_previous_position = global_position
	_build_visual()
	_name_label.text = player_name
	_name_label.modulate = player_color.lightened(0.3)
	var arrow_material := StandardMaterial3D.new()
	arrow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	arrow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	arrow_material.albedo_color = Color(player_color.lightened(0.2), 0.95 if _is_local() else 0.45)
	arrow_material.no_depth_test = true
	_arrow_shaft.material_override = arrow_material
	_arrow_head.material_override = arrow_material
	_arrow_head.rotation.x = PI * 0.5 # La pointe du prisme vise +z (sens du tir).
	var ring_material := StandardMaterial3D.new()
	ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_material.albedo_color = player_color
	_ring.material_override = ring_material
	_ring.visible = _is_local()
	if _is_local():
		var pulse := create_tween().set_loops()
		pulse.tween_property(_ring, ^"scale", Vector3.ONE * 1.25, 0.5).set_trans(Tween.TRANS_SINE)
		pulse.tween_property(_ring, ^"scale", Vector3.ONE, 0.5).set_trans(Tween.TRANS_SINE)
	# Seul le serveur simule ; tout le monde reste figé jusqu'au départ.
	linear_damp = DAMPING
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	if multiplayer.is_server():
		body_entered.connect(_on_body_entered)


func _is_local() -> bool:
	return not is_bot and peer_id == multiplayer.get_unique_id()


func _process(delta: float) -> void:
	_roll_visual()
	_update_arrow()
	# Le ring et le nom suivent la balle sans tourner (la rotation est bloquée).
	_ring.global_position = global_position + Vector3.DOWN * (RADIUS - 0.03)
	if _is_local():
		_local_control(delta)


## Roulement purement visuel, d'après le déplacement.
func _roll_visual() -> void:
	var moved := global_position - _previous_position
	moved.y = 0.0
	_previous_position = global_position
	if moved.length_squared() > 0.000001:
		var axis := Vector3.UP.cross(moved).normalized()
		_visual.global_rotate(axis, moved.length() / RADIUS)


func _update_arrow() -> void:
	_arrow.visible = is_ready and controls_enabled and not is_out and not is_sunk
	if not _arrow.visible:
		return
	_arrow.global_rotation = Vector3(0.0, aim.angle, 0.0)
	var length := 1.0 + (aim.power * 3.0 if aim.charging else 0.0)
	_arrow_shaft.scale = Vector3(1.0, 1.0, length)
	_arrow_shaft.position = Vector3(0.0, 0.0, RADIUS + 0.2 + length * 0.5)
	_arrow_head.position = Vector3(0.0, 0.0, RADIUS + 0.2 + length + 0.2)


# --- Commandes du joueur local -----------------------------------------------------------

func _local_control(delta: float) -> void:
	if PlayerInput.blocked or not controls_enabled or is_out or is_sunk:
		aim.charging = false
		return
	var turn := Input.get_axis(&"move_left", &"move_right")
	var fine := Input.is_action_pressed(&"action_secondary")
	aim.angle = wrapf(aim.angle - turn * (AIM_SPEED_FINE if fine else AIM_SPEED) * delta, -PI, PI)
	if not is_ready:
		aim.charging = false
		return
	if Input.is_action_just_pressed(&"action_primary"):
		aim.charging = true
		_charge_time = 0.0
	if aim.charging:
		_charge_time += delta
		aim.power = pingpong(_charge_time / CHARGE_PERIOD, 1.0)
		if not Input.is_action_pressed(&"action_primary"):
			aim.charging = false
			if multiplayer.is_server():
				server_shoot(aim.angle, aim.power)
			else:
				_rpc_shoot.rpc_id(Network.SERVER_ID, aim.angle, aim.power)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_shoot(angle: float, power: float) -> void:
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() == peer_id:
		server_shoot(angle, power)


# --- Simulation (serveur) ----------------------------------------------------------------

func server_start() -> void:
	freeze = false
	is_ready = true


func server_shoot(angle: float, power: float) -> void:
	if not is_ready or not controls_enabled or is_out or is_sunk or _falling:
		return
	power = clampf(power, 0.0, 1.0)
	last_shot_position = global_position
	strokes += 1
	is_ready = false
	_settle_delay = 0.35
	linear_velocity = Vector3(sin(angle), 0.0, cos(angle)) * lerpf(MIN_SHOT, MAX_SHOT, power)
	_rpc_shot_feedback.rpc(power)


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server() or freeze or is_out or is_sunk or _teleport_to.is_finite():
		return
	_settle_delay = maxf(_settle_delay - delta, 0.0)
	var planar_speed := Vector2(linear_velocity.x, linear_velocity.z).length()
	_speed_before = planar_speed
	if global_position.y < -0.3:
		_falling = true
		is_ready = false
	if global_position.y < FALL_LIMIT:
		fell.emit(self)
		return
	if _falling:
		return
	# Coincée hors du green (sur une bande, au bord…) : on la traite comme une chute.
	if not is_ready and planar_speed < STOP_SPEED and not GolfCourse.is_on_course(global_position):
		_stuck_time += delta
		if _stuck_time > 2.0:
			_stuck_time = 0.0
			fell.emit(self)
			return
	else:
		_stuck_time = 0.0
	if is_ready and planar_speed > STOP_SPEED * 3.0:
		is_ready = false # Poussée par une autre balle : il faut attendre qu'elle s'arrête.
	elif not is_ready and _settle_delay <= 0.0 and planar_speed < STOP_SPEED \
			and GolfCourse.is_on_course(global_position):
		linear_velocity = Vector3(0.0, linear_velocity.y, 0.0)
		is_ready = true


## (Serveur) Replace la balle (après une chute sans responsable). La téléportation passe par
## _integrate_forces : modifier la position d'un RigidBody gelé serait écrasé par le moteur.
func server_respawn(at: Vector3) -> void:
	_teleport_to = at
	freeze = false


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if not _teleport_to.is_finite():
		return
	state.transform.origin = _teleport_to
	state.linear_velocity = Vector3.ZERO
	_previous_position = _teleport_to
	_teleport_to = Vector3.INF
	_falling = false
	_stuck_time = 0.0
	if not is_out and not is_sunk:
		is_ready = true


func server_eliminate() -> void:
	freeze = true
	is_ready = false
	is_out = true


func server_sink(cup: Vector3) -> void:
	freeze = true
	is_ready = false
	linear_velocity = Vector3.ZERO
	global_position = cup + Vector3.UP * RADIUS
	is_sunk = true


func _on_body_entered(body: Node) -> void:
	var other := body as GolfBall
	if other == null:
		return
	# La balle la plus rapide avant le choc est la « frappeuse » : si l'autre tombe ensuite,
	# elle est éjectée. Celle qui tombe en ayant frappé est simplement tombée toute seule.
	var now := Time.get_ticks_msec() / 1000.0
	var striker := self if _speed_before >= other._speed_before else other
	var struck := other if striker == self else self
	struck.last_hitter = striker.peer_id
	struck.last_hit_time = now
	var speed := (linear_velocity - other.linear_velocity).length()
	if speed > 1.0:
		_rpc_hit_feedback.rpc(clampf(speed / MAX_SHOT, 0.2, 1.0))


# --- Retours visuels (tous les pairs) ----------------------------------------------------

@rpc("authority", "call_local", "unreliable")
func _rpc_shot_feedback(power: float) -> void:
	_shot_sound.pitch_scale = lerpf(1.3, 0.8, power)
	_shot_sound.play()


@rpc("authority", "call_local", "unreliable")
func _rpc_hit_feedback(strength: float) -> void:
	_hit_sound.pitch_scale = randf_range(1.1, 1.5)
	_hit_sound.volume_db = linear_to_db(0.4 + strength * 0.6)
	_hit_sound.play()
	var tween := create_tween()
	tween.tween_property(_visual, ^"scale", Vector3.ONE * (1.0 + strength * 0.35), 0.05)
	tween.tween_property(_visual, ^"scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	if _is_local():
		Settings.vibrate(0.3 + strength * 0.4, 0.5 * strength, 0.15)


func _set_out(value: bool) -> void:
	is_out = value
	if is_node_ready():
		visible = not value


## Dans le trou : la balle s'enfonce et rebondit une dernière fois.
func _set_sunk(value: bool) -> void:
	if value == is_sunk:
		return
	is_sunk = value
	if is_node_ready() and value:
		var tween := create_tween()
		tween.tween_property(_visual, ^"position:y", -RADIUS * 1.6, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		_ring.visible = false


## Balle à la couleur du joueur, avec une bande blanche (on la voit rouler).
func _build_visual() -> void:
	var ball := SphereMesh.new()
	ball.radius = RADIUS
	ball.height = RADIUS * 2.0
	var paint := StandardMaterial3D.new()
	paint.albedo_color = player_color
	paint.roughness = 0.35
	ball.material = paint
	var sphere := MeshInstance3D.new()
	sphere.mesh = ball
	_visual.add_child(sphere)
	var band := TorusMesh.new()
	band.inner_radius = RADIUS * 0.93
	band.outer_radius = RADIUS * 1.04
	var white := StandardMaterial3D.new()
	white.albedo_color = Color(0.98, 0.98, 0.98)
	band.material = white
	var stripe := MeshInstance3D.new()
	stripe.mesh = band
	stripe.scale = Vector3(1.0, 0.6, 1.0)
	_visual.add_child(stripe)
