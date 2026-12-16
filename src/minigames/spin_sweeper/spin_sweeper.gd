class_name SpinSweeper
extends Minigame
## Mini-jeu « Le Tourniquet ».
##
## Les joueurs se déplacent librement sur une plateforme ronde et peuvent se bousculer. Au centre, un pivot fait
## tourner des bras en mousse : les bras bas se sautent, les bras hauts s'esquivent en se
## baissant. La rotation accélère, de nouveaux bras apparaissent et le sens s'inverse parfois
## (annoncé juste avant). Touché par un bras ou tombé du bord = plouf (une vie en moins) ; dernier en lice gagnant.
##
## Le serveur simule les joueurs, les bousculades et les collisions ; les clients intègrent la même
## rotation et sont recalés régulièrement par RPC.

const JUMPER_SCENE: PackedScene = preload("res://src/minigames/spin_sweeper/jumper/sweep_jumper.tscn")

enum ArmKind { LOW, HIGH }

const PLATFORM_RADIUS: float = 7.25
## Rayon des points d'apparition et de réapparition.
const SPAWN_RADIUS: float = 4.2
## On ne peut pas entrer dans le pilier central.
const HUB_RADIUS: float = 1.25
const ARM_START: float = 0.9
const ARM_LENGTH: float = 7.8
const BAR_RADIUS: float = 0.24
const LOW_BAR_Y: float = 0.4
const HIGH_BAR_Y: float = 1.45
const BODY_RADIUS: float = 0.3
## Distance entre deux joueurs à partir de laquelle ils se touchent.
const BUMP_DISTANCE: float = 0.8
## Vitesse transmise lors d'une bousculade (× vitesse d'approche) + petit minimum.
const BUMP_GAIN: float = 1.75
const BUMP_MIN: float = 1.2
const BUMP_COOLDOWN: float = 0.3
## Coup de bras : poussée = vitesse du bras à cet endroit × gain (bornée), un peu vers l'extérieur.
const ARM_PUSH_GAIN: float = 0.85
const ARM_PUSH_MIN: float = 3.5
const ARM_PUSH_MAX: float = 9.0
const ARM_PUSH_OUTWARD: float = 0.25
## Contrôle réduit après un coup de bras (s), et délai avant qu'un bras puisse re-toucher.
const ARM_STAGGER: float = 0.45
const ARM_HIT_COOLDOWN: float = 0.6
## Fantômes farceurs (joueurs sans vie) : délai d'apparition et force du souffle.
const GHOST_DELAY: float = 1.2
const GHOST_PUSH: float = 5.5
const TIME_LIMIT: float = 120.0
const START_LIVES: int = 3
## Bras ajoutés au fil de la partie : (instant d'apparition, décalage angulaire, type).
const ARM_SCHEDULE: Array[Vector3] = [
	Vector3(0.0, 0.0, ArmKind.LOW),
	Vector3(16.0, PI, ArmKind.HIGH),
	Vector3(38.0, PI * 0.5, ArmKind.LOW),
	Vector3(38.0, PI * 1.5, ArmKind.HIGH),
]
## Un nouveau bras ne touche personne pendant qu'il apparaît.
const ARM_FADE_IN: float = 1.5
const ARM_COLORS: Array[Color] = [Color(1.0, 0.45, 0.2), Color(0.55, 0.35, 1.0)]
const SYNC_PERIOD: float = 0.2

@export_group("Rotation")
@export var start_speed: float = 1.0
## Gain de vitesse angulaire par seconde.
@export var acceleration: float = 0.022
@export var max_speed: float = 2.9
@export_group("Reversal")
@export var first_reverse: float = 28.0
@export var reverse_min_interval: float = 8.0
@export var reverse_max_interval: float = 14.0
@export var reverse_warning: float = 1.2

## Angle du pivot (radians) et sens de rotation (+1 / -1), sur tous les pairs.
var sweep_angle: float = 0.0
var sweep_direction: float = 1.0

var _rng := RandomNumberGenerator.new()
var _jumpers: Dictionary[int, SweepJumper] = {}
var _arm_count: int = 0
var _arm_birth: Array[float] = []
var _arm_nodes: Array[Node3D] = []
var _next_reverse: float = 0.0
var _reverse_warned: bool = false
var _sync_left: float = 0.0
var _finishing: bool = false
var _life_cards: Dictionary[int, Label] = {}
var _local_airborne: bool = false
## Dernière bousculade entre deux joueurs (clé « a:b »), pour ne pas la répéter chaque image.
var _bump_times: Dictionary[String, float] = {}
## Dernier coup de bras reçu par chaque joueur (temps de la manche).
var _arm_hit_times: Dictionary[int, float] = {}

@onready var _pivot: Node3D = $Pivot
@onready var _jumpers_root: Node3D = $Jumpers
@onready var _spawner: MultiplayerSpawner = $JumperSpawner
@onready var _timer_label: Label = %TimerLabel
@onready var _speed_label: Label = %SpeedLabel
@onready var _feed_label: Label = %FeedLabel
@onready var _lives_row: HBoxContainer = %LivesRow
@onready var _jump_sound: AudioStreamPlayer = $JumpSound
@onready var _hit_sound: AudioStreamPlayer = $HitSound
@onready var _bump_sound: AudioStreamPlayer = $BumpSound
@onready var _splash_sound: AudioStreamPlayer = $SplashSound
@onready var _alert_sound: AudioStreamPlayer = $AlertSound


func _on_setup() -> void:
	_rng.randomize()
	_spawner.spawn_function = _spawn_jumper
	_feed_label.text = ""
	_timer_label.text = str(ceili(TIME_LIMIT))
	_build_lives_row()
	($Camera3D as Camera3D).look_at_from_position(Vector3(0.0, 13.5, 10.5), Vector3(0.0, 0.0, 0.2))
	($Scenery as SpinSweeperScenery).build()
	_add_arm(0)


func _on_server_spawn() -> void:
	var count := players.size()
	for index in count:
		_spawner.spawn({ "peer_id": players[index].peer_id, "index": index, "count": count })


func _on_begin() -> void:
	_set_controls_enabled(true)
	_next_reverse = first_reverse + _rng.randf_range(0.0, 4.0)
	# Le premier bras « apparaît » au départ : quelques instants pour se placer.
	if not _arm_birth.is_empty():
		_arm_birth[0] = 0.0


func _on_stop() -> void:
	_set_controls_enabled(false)


func _on_server_player_left(peer_id: int) -> void:
	var jumper: SweepJumper = _jumpers.get(peer_id)
	if jumper:
		jumper.queue_free()
	_jumpers.erase(peer_id)
	_server_check_end()


func _on_server_despawn() -> void:
	for jumper in _jumpers_root.get_children():
		jumper.queue_free()


func _physics_process(delta: float) -> void:
	super(delta)
	if not is_running:
		return
	sweep_angle = wrapf(sweep_angle + sweep_direction * current_speed() * delta, 0.0, TAU)
	_timer_label.text = str(ceili(maxf(TIME_LIMIT - elapsed, 0.0)))
	if not multiplayer.is_server():
		return
	_server_update_schedule()
	_server_resolve_bumps()
	_server_check_bounds()
	_server_check_hits()
	_sync_left -= delta
	if _sync_left <= 0.0:
		_sync_left = SYNC_PERIOD
		_rpc_sync.rpc(sweep_angle, sweep_direction)
	if elapsed >= TIME_LIMIT:
		_server_finish_by_lives()
	else:
		_server_check_end()


func _process(_delta: float) -> void:
	_pivot.rotation.y = -sweep_angle
	# Son de saut du joueur local.
	var me: SweepJumper = _jumpers.get(multiplayer.get_unique_id())
	if me and is_instance_valid(me):
		var airborne := me.height > 0.05
		if airborne and not _local_airborne:
			_jump_sound.play()
		_local_airborne = airborne
	_speed_label.text = tr(&"SWEEP_SPEED") % (current_speed() / start_speed)
	for i in _arm_nodes.size():
		var active := is_running and elapsed - _arm_birth[i] >= ARM_FADE_IN
		_arm_nodes[i].scale = Vector3.ONE if active or not is_running else Vector3(1.0, 0.35, 0.35)


# --- Requêtes (utilisées aussi par les IA) -----------------------------------------------

func get_jumpers() -> Array[SweepJumper]:
	var result: Array[SweepJumper] = []
	result.assign(_jumpers.values())
	return result


func current_speed() -> float:
	return minf(start_speed + acceleration * elapsed, max_speed)


## Demi-angle (vu du centre) dans lequel un bras touche un joueur situé à [param radius].
func hit_angle(radius: float) -> float:
	return (BAR_RADIUS + BODY_RADIUS) / maxf(radius, HUB_RADIUS)


## Direction (monde, horizontale) d'un bras.
func arm_direction(arm: int) -> Vector3:
	var angle := arm_angle(arm)
	return Vector3(cos(angle), 0.0, sin(angle))


## Angle polaire d'une position, dans la même convention que les bras.
static func polar_angle(point: Vector3) -> float:
	return atan2(point.z, point.x)


func active_arms() -> Array[int]:
	var result: Array[int] = []
	for i in _arm_count:
		if elapsed - _arm_birth[i] >= ARM_FADE_IN:
			result.append(i)
	return result


func arm_angle(arm: int) -> float:
	return sweep_angle + ARM_SCHEDULE[arm].y


func arm_kind(arm: int) -> ArmKind:
	return int(ARM_SCHEDULE[arm].z) as ArmKind


# --- Serveur -----------------------------------------------------------------------------

func _server_update_schedule() -> void:
	while _arm_count < ARM_SCHEDULE.size() and elapsed >= ARM_SCHEDULE[_arm_count].x:
		_rpc_add_arm.rpc(_arm_count)
	if not _reverse_warned and elapsed >= _next_reverse - reverse_warning:
		_reverse_warned = true
		_rpc_reverse_warning.rpc()
	if elapsed >= _next_reverse:
		_reverse_warned = false
		_next_reverse = elapsed + _rng.randf_range(reverse_min_interval, reverse_max_interval)
		_rpc_reverse.rpc(sweep_angle, -sweep_direction)


## Collisions bras / joueurs : distance entre le joueur et le segment du bras.
func _server_check_hits() -> void:
	for jumper: SweepJumper in _jumpers.values():
		if not jumper.can_be_hit():
			continue
		var feet := Vector3(jumper.position.x, 0.0, jumper.position.z)
		for arm in active_arms():
			var direction := arm_direction(arm)
			var along := feet.dot(direction)
			if along < ARM_START - BODY_RADIUS or along > ARM_LENGTH + BODY_RADIUS:
				continue
			var side := feet - direction * along
			if side.length() > BAR_RADIUS + BODY_RADIUS:
				continue
			var touched := jumper.height < LOW_BAR_Y + BAR_RADIUS if arm_kind(arm) == ArmKind.LOW \
					else jumper.head_height() > HIGH_BAR_Y - BAR_RADIUS
			if touched:
				# Le bras ne coûte pas de vie : il balaie le joueur dans le sens de la rotation
				# (un peu vers l'extérieur), d'autant plus fort qu'il est loin du centre.
				# Seule la chute hors de la plateforme fait perdre une vie.
				if elapsed - _arm_hit_times.get(jumper.peer_id, -10.0) < ARM_HIT_COOLDOWN:
					break
				_arm_hit_times[jumper.peer_id] = elapsed
				var sweep := Vector3(-direction.z, 0.0, direction.x) * sweep_direction
				var tip_speed := current_speed() * maxf(along, HUB_RADIUS)
				var strength := clampf(tip_speed * ARM_PUSH_GAIN, ARM_PUSH_MIN, ARM_PUSH_MAX)
				jumper.receive_push((sweep + direction * ARM_PUSH_OUTWARD).normalized() * strength, ARM_STAGGER)
				_rpc_swept.rpc(jumper.peer_id, strength)
				break


func _server_knock(jumper: SweepJumper, direction: Vector3) -> void:
	jumper.server_knock(direction)
	_rpc_hit.rpc(jumper.peer_id, jumper.lives)
	if jumper.lives <= 0:
		# Plus de vie : il revient en fantôme farceur une fois le plouf passé.
		var peer_id := jumper.peer_id
		var at := jumper.position
		get_tree().create_timer(GHOST_DELAY).timeout.connect(server_make_ghost.bind(peer_id, at))


## Bousculades : les joueurs qui se touchent sont séparés, et celui qui fonce sur l'autre
## lui transmet son élan.
func _server_resolve_bumps() -> void:
	var list: Array[SweepJumper] = []
	for jumper: SweepJumper in _jumpers.values():
		if jumper.is_active():
			list.append(jumper)
	for i in list.size():
		for j in range(i + 1, list.size()):
			var a := list[i]
			var b := list[j]
			if absf(a.height - b.height) > 1.0:
				continue # L'un saute par-dessus l'autre.
			var offset := b.position - a.position
			offset.y = 0.0
			var distance := offset.length()
			if distance >= BUMP_DISTANCE:
				continue
			var normal := offset / distance if distance > 0.001 else Vector3.RIGHT
			var overlap := BUMP_DISTANCE - distance
			a.position -= normal * overlap * 0.5
			b.position += normal * overlap * 0.5
			var key := "%d:%d" % [mini(a.peer_id, b.peer_id), maxi(a.peer_id, b.peer_id)]
			if elapsed - _bump_times.get(key, -10.0) < BUMP_COOLDOWN:
				continue
			var a_speed := maxf(a.planar_velocity.dot(normal), 0.0)
			var b_speed := maxf(b.planar_velocity.dot(-normal), 0.0)
			if a_speed + b_speed < 0.5:
				continue
			_bump_times[key] = elapsed
			# Chacun perd son élan vers l'autre et pousse l'autre d'autant (amplifié).
			a.planar_velocity -= normal * a_speed
			b.planar_velocity += normal * b_speed
			b.receive_push(normal * (a_speed * BUMP_GAIN + BUMP_MIN * signf(a_speed)))
			a.receive_push(-normal * (b_speed * BUMP_GAIN + BUMP_MIN * signf(b_speed)))
			_rpc_bump.rpc((a.position + b.position) * 0.5, a_speed + b_speed)


## Pilier central infranchissable ; au-delà du bord, on tombe à l'eau.
func _server_check_bounds() -> void:
	for jumper: SweepJumper in _jumpers.values():
		if not jumper.is_active():
			continue
		var flat := Vector3(jumper.position.x, 0.0, jumper.position.z)
		var radius := flat.length()
		if radius < HUB_RADIUS:
			var outward := flat / radius if radius > 0.001 else Vector3.BACK
			jumper.position = outward * HUB_RADIUS
			jumper.planar_velocity -= outward * minf(jumper.planar_velocity.dot(outward), 0.0)
		elif radius > PLATFORM_RADIUS and jumper.can_be_hit():
			_server_knock(jumper, flat / radius)
		elif radius > PLATFORM_RADIUS:
			# Invulnérable (juste réapparu) : retenu au bord.
			jumper.position = flat / radius * PLATFORM_RADIUS


## Point de réapparition : sur le cercle d'apparition, loin des bras et des autres joueurs.
func _server_pick_respawn(jumper: SweepJumper) -> Vector3:
	var best := Vector3(SPAWN_RADIUS, 0.0, 0.0)
	var best_score := -INF
	for step in 16:
		var angle := TAU * step / 16.0
		var point := Vector3(cos(angle), 0.0, sin(angle)) * SPAWN_RADIUS
		var score := 0.0
		for arm in _arm_count:
			# Temps avant que le bras n'atteigne ce point.
			var ahead := wrapf((angle - arm_angle(arm)) * sweep_direction, 0.0, TAU)
			score -= 3.0 / maxf(ahead, 0.15)
		for other: SweepJumper in _jumpers.values():
			if other != jumper and other.is_active():
				score -= 2.0 / maxf(other.position.distance_to(point), 0.3)
		if score > best_score:
			best_score = score
			best = point
	return best


func _alive() -> Array[int]:
	var alive: Array[int] = []
	for peer_id in _jumpers:
		# Les vies, pas is_out : celui-ci n'arrive qu'après la chute (2 s plus tard).
		if _jumpers[peer_id].lives > 0:
			alive.append(peer_id)
	return alive


func _server_check_end() -> void:
	if not is_running or _finishing:
		return
	var alive := _alive()
	if alive.size() <= 1 and players.size() > 1:
		_finishing = true
		server_finish(alive[0] if alive.size() == 1 else DRAW)


func _server_finish_by_lives() -> void:
	if _finishing:
		return
	_finishing = true
	var best: Array[int] = []
	var best_lives := 0
	for peer_id in _jumpers:
		var lives := _jumpers[peer_id].lives
		if lives > best_lives:
			best_lives = lives
			best = [peer_id]
		elif lives == best_lives:
			best.append(peer_id)
	server_finish(best[0] if best.size() == 1 else DRAW)


# --- Apparition --------------------------------------------------------------------------

func _spawn_jumper(data: Dictionary) -> Node:
	var peer_id: int = data.peer_id
	var info := get_player_info(peer_id)
	var jumper: SweepJumper = JUMPER_SCENE.instantiate()
	jumper.name = "Jumper_%d" % peer_id
	# Le premier bras vient de passer devant chacun : un maximum de marge au départ.
	var angle: float = TAU * (data.index + 0.85) / data.count
	jumper.configure(peer_id, info, Vector3(cos(angle), 0.0, sin(angle)) * SPAWN_RADIUS)
	jumper.lives = START_LIVES
	if multiplayer.is_server():
		jumper.respawn_picker = _server_pick_respawn
	_jumpers[peer_id] = jumper
	jumper.tree_exiting.connect(func() -> void: _jumpers.erase(peer_id))
	if multiplayer.is_server() and info and info.is_bot:
		var brain := SweepBotBrain.new()
		brain.name = "BotBrain"
		brain.setup(jumper, self, info.bot_difficulty)
		jumper.add_child(brain)
	return jumper


func _set_controls_enabled(enabled: bool) -> void:
	for jumper: SweepJumper in _jumpers.values():
		jumper.controls_enabled = enabled


## Crée le bras n° [param index] (visuel, tous les pairs).
func _add_arm(index: int) -> void:
	if index < _arm_count:
		return
	_arm_count = index + 1
	_arm_birth.append(elapsed if is_running else -ARM_FADE_IN)
	var kind := arm_kind(index)
	var holder := Node3D.new()
	holder.rotation.y = -ARM_SCHEDULE[index].y
	var arm := Node3D.new()
	arm.position.y = LOW_BAR_Y if kind == ArmKind.LOW else HIGH_BAR_Y
	holder.add_child(arm)
	var material := StandardMaterial3D.new()
	material.albedo_color = ARM_COLORS[kind]
	material.roughness = 0.6
	var stripe_material := StandardMaterial3D.new()
	stripe_material.albedo_color = Color(1, 1, 1)
	stripe_material.roughness = 0.6
	# Boudin en mousse : capsule allongée sur +X, avec des bandes blanches.
	var capsule := CapsuleMesh.new()
	capsule.radius = BAR_RADIUS
	capsule.height = ARM_LENGTH - ARM_START
	capsule.material = material
	var body := MeshInstance3D.new()
	body.mesh = capsule
	body.rotation.z = PI * 0.5
	body.position.x = (ARM_START + ARM_LENGTH) * 0.5
	arm.add_child(body)
	var stripe := CylinderMesh.new()
	stripe.top_radius = BAR_RADIUS + 0.02
	stripe.bottom_radius = BAR_RADIUS + 0.02
	stripe.height = 0.22
	stripe.material = stripe_material
	var x := ARM_START + 1.0
	while x < ARM_LENGTH - 0.6:
		var ring := MeshInstance3D.new()
		ring.mesh = stripe
		ring.rotation.z = PI * 0.5
		ring.position.x = x
		arm.add_child(ring)
		x += 1.2
	# Montant qui relie le bras haut au pivot.
	if kind == ArmKind.HIGH:
		var post := MeshInstance3D.new()
		var post_mesh := BoxMesh.new()
		post_mesh.size = Vector3(0.3, 0.3, 0.3)
		post_mesh.material = material
		post.mesh = post_mesh
		post.position.x = ARM_START
		arm.add_child(post)
	_pivot.add_child(holder)
	_arm_nodes.append(arm)


# --- Événements (tous les pairs) ---------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _rpc_add_arm(index: int) -> void:
	_add_arm(index)
	if index > 0:
		_show_feed(tr(&"SWEEP_NEW_ARM"), ARM_COLORS[arm_kind(index)].lightened(0.3))
		_alert_sound.play()


@rpc("authority", "call_local", "reliable")
func _rpc_reverse_warning() -> void:
	_show_feed(tr(&"SWEEP_REVERSE"), Color(1.0, 0.85, 0.3))
	_alert_sound.pitch_scale = 1.3
	_alert_sound.play()


@rpc("authority", "call_local", "reliable")
func _rpc_reverse(angle: float, direction: float) -> void:
	sweep_angle = angle
	sweep_direction = direction


## Recalage périodique de la rotation des clients.
@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync(angle: float, direction: float) -> void:
	sweep_direction = direction
	sweep_angle = wrapf(sweep_angle + wrapf(angle - sweep_angle, -PI, PI) * 0.5, 0.0, TAU)


@rpc("authority", "call_local", "reliable")
func _rpc_hit(peer_id: int, lives_left: int) -> void:
	var info := get_player_info(peer_id)
	var player_name := info.display_name if info else "?"
	var key := &"SWEEP_OUT" if lives_left <= 0 else &"SWEEP_HIT"
	_show_feed(tr(key) % player_name, Color(1.0, 0.55, 0.5))
	_hit_sound.pitch_scale = randf_range(0.9, 1.1)
	_hit_sound.volume_db = 0.0
	_hit_sound.play()
	get_tree().create_timer(0.8).timeout.connect(_splash_sound.play)
	if peer_id == multiplayer.get_unique_id():
		Settings.vibrate(0.9, 0.9, 0.35)
	var label: Label = _life_cards.get(peer_id)
	if label:
		label.text = "♥".repeat(lives_left) if lives_left > 0 else "✗"


## Un bras vient de balayer un joueur (pas de vie perdue) : son, secousse et vibration.
@rpc("authority", "call_local", "reliable")
func _rpc_swept(peer_id: int, strength: float) -> void:
	var jumper: SweepJumper = _jumpers.get(peer_id)
	if jumper == null or not is_instance_valid(jumper):
		return
	_hit_sound.pitch_scale = randf_range(1.15, 1.35)
	_hit_sound.volume_db = linear_to_db(clampf(strength / ARM_PUSH_MAX, 0.4, 1.0)) - 3.0
	_hit_sound.play()
	jumper.play_swept_feedback()
	if peer_id == multiplayer.get_unique_id():
		Settings.vibrate(0.5, 0.5, 0.2)


## Petit choc sonore lors d'une bousculade.
@rpc("authority", "call_local", "unreliable")
func _rpc_bump(at: Vector3, strength: float) -> void:
	_bump_sound.pitch_scale = randf_range(1.2, 1.5)
	_bump_sound.volume_db = linear_to_db(clampf(strength / 6.0, 0.25, 1.0)) - 4.0
	_bump_sound.play()
	var me: SweepJumper = _jumpers.get(multiplayer.get_unique_id())
	if me and is_instance_valid(me) and me.position.distance_to(at) < 1.0:
		Settings.vibrate(0.4, 0.2, 0.12)


func _show_feed(text: String, color: Color) -> void:
	_feed_label.text = text
	_feed_label.modulate = color
	_feed_label.pivot_offset = _feed_label.size * 0.5
	_feed_label.scale = Vector2(1.3, 1.3)
	create_tween().tween_property(_feed_label, ^"scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)


func _build_lives_row() -> void:
	for info in players:
		var card := PanelContainer.new()
		var box := StyleBoxFlat.new()
		box.bg_color = Color(0.1, 0.1, 0.18, 0.88)
		box.border_color = info.color
		box.border_width_top = 7
		box.set_corner_radius_all(18)
		box.set_content_margin_all(10)
		box.shadow_color = Color(0, 0, 0, 0.3)
		box.shadow_size = 6
		card.add_theme_stylebox_override(&"panel", box)
		card.custom_minimum_size = Vector2(170, 0)
		var column := VBoxContainer.new()
		column.alignment = BoxContainer.ALIGNMENT_CENTER
		card.add_child(column)
		var name_label := Label.new()
		name_label.text = info.display_name
		name_label.theme_type_variation = &"HeaderSmall"
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		name_label.add_theme_color_override(&"font_color", info.color.lightened(0.3))
		column.add_child(name_label)
		var hearts := Label.new()
		hearts.text = "♥".repeat(START_LIVES)
		hearts.theme_type_variation = &"HeaderMedium"
		hearts.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hearts.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		hearts.add_theme_color_override(&"font_color", Color(1.0, 0.32, 0.42))
		column.add_child(hearts)
		_lives_row.add_child(card)
		_life_cards[info.peer_id] = hearts


# --- Fantômes farceurs ---------------------------------------------------------------------

func ghosts_enabled() -> bool:
	return true


func ghost_bounds() -> Rect2:
	var reach := PLATFORM_RADIUS + 0.5
	return Rect2(-reach, -reach, reach * 2.0, reach * 2.0)


func ghost_blast_radius() -> float:
	return 2.0


func ghost_targets() -> Array[Vector3]:
	var targets: Array[Vector3] = []
	for jumper: SweepJumper in _jumpers.values():
		if jumper.is_active():
			targets.append(jumper.position)
	return targets


## Souffle : les joueurs sous le fantôme sont bousculés (baissés, ils résistent mieux).
func _server_ghost_blast(_ghost_peer_id: int, at: Vector3) -> void:
	for jumper: SweepJumper in _jumpers.values():
		if not jumper.is_active():
			continue
		var flat := Vector2(jumper.position.x - at.x, jumper.position.z - at.z)
		if flat.length() <= ghost_blast_radius():
			jumper.receive_push(ghost_push_direction(at, jumper.position) * GHOST_PUSH, 0.4)
			_rpc_swept.rpc(jumper.peer_id, GHOST_PUSH)
