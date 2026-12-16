class_name RisingTide
extends Minigame
## Mini-jeu « Marée montante ».
##
## Vue de côté : les joueurs grimpent une tour de plateformes (traversables par le dessous)
## pendant que l'eau monte de plus en plus vite. Atterrir sur la tête d'un autre le sonne un
## instant. Englouti = éliminé ; le dernier hors de l'eau gagne.
##
## Le serveur génère la graine de la tour, simule les grimpeurs et fait monter l'eau ;
## les clients construisent la même tour et intègrent la montée de l'eau, recalée par RPC.

const CLIMBER_SCENE: PackedScene = preload("res://src/minigames/rising_tide/climber/tide_climber.tscn")

const WATER_START: float = -3.0
## Délai avant que l'eau ne commence à monter.
const WATER_DELAY: float = 3.0
## Englouti quand l'eau dépasse les pieds de cette hauteur.
const DROWN_DEPTH: float = 0.9
const SYNC_PERIOD: float = 0.2
## Annonce « l'eau accélère » à chaque palier (s).
const SPEED_STEP_TIME: float = 20.0
const STOMP_RANGE_X: float = 0.55
const CAMERA_DISTANCE: float = 21.0
const GHOST_REACH_ABOVE: float = 5.0 ## Les fantômes montent jusqu'à ce niveau au-dessus du premier grimpeur.

@export_group("Water")
@export var base_speed: float = 0.7
## Gain de vitesse de l'eau par seconde.
@export var speed_gain: float = 0.028
@export var max_speed: float = 3.6
## Si tout le monde est loin au-dessus de l'eau, elle accélère pour garder la pression.
@export var catch_up_gap: float = 14.0
@export var catch_up_factor: float = 2.5

## Niveau et vitesse de l'eau, sur tous les pairs.
var water_level: float = WATER_START
var water_speed: float = 0.0

var _rng := RandomNumberGenerator.new()
var _climbers: Dictionary[int, TideClimber] = {}
var _sync_left: float = 0.0
var _speed_step: int = 0
var _finishing: bool = false
var _cards: Dictionary[int, Label] = {}
var _camera_y: float = 6.0
var _local_grounded: bool = true

@onready var tower: TideTower = $Tower
@onready var _water: Node3D = $Water
@onready var _camera: Camera3D = $Camera3D
@onready var _climbers_root: Node3D = $Climbers
@onready var _spawner: MultiplayerSpawner = $ClimberSpawner
@onready var _height_label: Label = %HeightLabel
@onready var _gap_label: Label = %GapLabel
@onready var _height_card: PanelContainer = %HeightCard
@onready var _feed_label: Label = %FeedLabel
@onready var _cards_row: HBoxContainer = %CardsRow
@onready var _gauge: TideGauge = %Gauge
@onready var _jump_sound: AudioStreamPlayer = $JumpSound
@onready var _stomp_sound: AudioStreamPlayer = $StompSound
@onready var _splash_sound: AudioStreamPlayer = $SplashSound
@onready var _alert_sound: AudioStreamPlayer = $AlertSound


func _on_setup() -> void:
	($Scenery as RisingTideScenery).build()
	_rng.randomize()
	_spawner.spawn_function = _spawn_climber
	_feed_label.text = ""
	_style_hud()
	_build_cards()
	# Lumière presque de face : les ombres tombent juste derrière les plateformes.
	($Sun as DirectionalLight3D).look_at_from_position(Vector3.ZERO, Vector3(0.2, -0.4, -0.9))
	_water.position.y = water_level
	_update_camera(1.0)


func _on_server_spawn() -> void:
	_rpc_build_tower.rpc(_rng.randi())
	var count := players.size()
	for index in count:
		_spawner.spawn({ "peer_id": players[index].peer_id, "index": index, "count": count })


func _on_begin() -> void:
	_set_controls_enabled(true)


func _on_stop() -> void:
	_set_controls_enabled(false)


func _on_server_player_left(peer_id: int) -> void:
	var climber: TideClimber = _climbers.get(peer_id)
	if climber:
		climber.queue_free()
	_climbers.erase(peer_id)
	_server_check_end([])


func _on_server_despawn() -> void:
	for climber in _climbers_root.get_children():
		climber.queue_free()


func _physics_process(delta: float) -> void:
	super(delta)
	if not is_running:
		return
	water_level += water_speed * delta
	if not multiplayer.is_server():
		return
	_server_update_water()
	_server_resolve_contacts()
	var drowned: Array[TideClimber] = []
	for climber: TideClimber in _climbers.values():
		if climber.is_active() and climber.position.y + DROWN_DEPTH < water_level:
			drowned.append(climber)
	for climber in drowned:
		climber.drown()
		_rpc_drowned.rpc(climber.peer_id)
		server_make_ghost(climber.peer_id, climber.global_position)
	_sync_left -= delta
	if _sync_left <= 0.0:
		_sync_left = SYNC_PERIOD
		_rpc_sync_water.rpc(water_level, water_speed)
	_server_check_end(drowned)


func _process(delta: float) -> void:
	_water.position.y = water_level
	_update_camera(minf(delta * 4.0, 1.0))
	_update_hud()


# --- Requêtes (utilisées aussi par les IA) -----------------------------------------------

func get_climbers() -> Array[TideClimber]:
	var result: Array[TideClimber] = []
	result.assign(_climbers.values())
	return result


# --- Serveur -----------------------------------------------------------------------------

func _server_update_water() -> void:
	if elapsed < WATER_DELAY:
		water_speed = 0.0
		return
	var rising := elapsed - WATER_DELAY
	var speed := minf(base_speed + speed_gain * rising, max_speed)
	var lowest := INF
	for climber: TideClimber in _climbers.values():
		if climber.is_active():
			lowest = minf(lowest, climber.position.y)
	if lowest < INF and lowest - water_level > catch_up_gap:
		speed *= catch_up_factor
	water_speed = speed
	var step := int(rising / SPEED_STEP_TIME)
	if step > _speed_step:
		_speed_step = step
		_rpc_announce.rpc(&"TIDE_FASTER")


## Contacts entre grimpeurs : on ne se traverse pas, et atterrir sur une tête fait rebondir.
func _server_resolve_contacts() -> void:
	var list: Array[TideClimber] = []
	for climber: TideClimber in _climbers.values():
		if climber.is_active():
			list.append(climber)
	for a in list:
		for b in list:
			if a == b:
				continue
			var dx := b.position.x - a.position.x
			var dy := a.position.y - b.position.y
			# a tombe sur la tête de b.
			# (Un joueur déjà sonné ne peut pas être ré-écrasé : pas de rebonds en boucle.)
			if a.velocity.y < 0.0 and not b.stunned and absf(dx) < STOMP_RANGE_X \
					and dy > TideClimber.HEAD_HEIGHT - 0.35 and dy < TideClimber.HEAD_HEIGHT + 0.15:
				a.position.y = b.position.y + TideClimber.HEAD_HEIGHT
				a.bounce()
				b.get_stomped()
				_rpc_stomp.rpc(a.peer_id, b.peer_id)
			elif absf(dy) < TideClimber.HEAD_HEIGHT - 0.4 and absf(dx) < TideClimber.BODY_HALF_WIDTH * 2.0:
				var push := (TideClimber.BODY_HALF_WIDTH * 2.0 - absf(dx)) * 0.5
				var direction := signf(dx) if dx != 0.0 else 1.0
				a.position.x -= direction * push
				b.position.x += direction * push


func _server_check_end(drowned: Array[TideClimber]) -> void:
	if not is_running or _finishing:
		return
	var alive := _alive()
	if alive.size() > 1 or players.size() <= 1:
		return
	_finishing = true
	if alive.size() == 1:
		server_finish(alive[0])
		return
	# Tous engloutis en même temps : le plus haut l'emporte.
	var best: TideClimber = null
	for climber in drowned:
		if best == null or climber.position.y > best.position.y:
			best = climber
	server_finish(best.peer_id if best else DRAW)


func _alive() -> Array[int]:
	var alive: Array[int] = []
	for peer_id in _climbers:
		if _climbers[peer_id].is_active():
			alive.append(peer_id)
	return alive


# --- Apparition --------------------------------------------------------------------------

func _spawn_climber(data: Dictionary) -> Node:
	var peer_id: int = data.peer_id
	var info := get_player_info(peer_id)
	var climber: TideClimber = CLIMBER_SCENE.instantiate()
	climber.name = "Climber_%d" % peer_id
	var count: int = data.count
	var spacing := minf(1.4, (TideTower.HALF_WIDTH * 2.0 - 1.0) / maxf(count, 1))
	var x: float = (data.index - (count - 1) * 0.5) * spacing
	climber.configure(peer_id, info, Vector3(x, 0.0, 0.0))
	climber.tower = tower
	climber.game = self
	_climbers[peer_id] = climber
	climber.tree_exiting.connect(func() -> void: _climbers.erase(peer_id))
	if multiplayer.is_server() and info and info.is_bot:
		var brain := TideBotBrain.new()
		brain.name = "BotBrain"
		brain.setup(climber, info.bot_difficulty)
		climber.add_child(brain)
	return climber


func _set_controls_enabled(enabled: bool) -> void:
	for climber: TideClimber in _climbers.values():
		climber.controls_enabled = enabled and climber.is_active()


# --- Événements (tous les pairs) ---------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _rpc_build_tower(seed_value: int) -> void:
	if not tower.is_built():
		tower.generate(seed_value)


## Recalage périodique de l'eau des clients.
@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync_water(level: float, speed: float) -> void:
	water_speed = speed
	water_level = lerpf(water_level, level, 0.5)


@rpc("authority", "call_local", "reliable")
func _rpc_announce(key: StringName) -> void:
	_show_feed(tr(key), Color(0.55, 0.85, 1.0))
	_alert_sound.play()


@rpc("authority", "call_local", "unreliable")
func _rpc_stomp(_from_peer: int, victim_peer: int) -> void:
	_stomp_sound.pitch_scale = randf_range(1.1, 1.3)
	_stomp_sound.play()
	if victim_peer == multiplayer.get_unique_id():
		Settings.vibrate(0.5, 0.3, 0.15)


@rpc("authority", "call_local", "reliable")
func _rpc_drowned(peer_id: int) -> void:
	var info := get_player_info(peer_id)
	_show_feed(tr(&"TIDE_DROWNED") % (info.display_name if info else "?"), Color(1.0, 0.55, 0.5))
	_splash_sound.play()
	if peer_id == multiplayer.get_unique_id():
		Settings.vibrate(0.9, 0.9, 0.35)
	var label: Label = _cards.get(peer_id)
	if label:
		label.text = "✗"


# --- Caméra et HUD (local) ---------------------------------------------------------------

## Suit son propre grimpeur ; une fois englouti, le plus haut encore en lice.
func _followed() -> TideClimber:
	var me: TideClimber = _climbers.get(multiplayer.get_unique_id())
	if me and is_instance_valid(me) and me.is_active():
		return me
	var best: TideClimber = null
	for climber: TideClimber in _climbers.values():
		if climber.is_active() and (best == null or climber.position.y > best.position.y):
			best = climber
	return best


func _update_camera(weight: float) -> void:
	var followed := _followed()
	var target := 6.0
	var ghost := get_node_or_null("Ghosts/Ghost_%d" % multiplayer.get_unique_id()) as Node3D
	if ghost:
		target = maxf(ghost.position.y, 6.0)
	elif followed:
		target = maxf(followed.position.y + 1.5, 6.0)
	_camera_y = lerpf(_camera_y, target, weight)
	_camera.look_at_from_position(Vector3(0.0, _camera_y + 2.5, CAMERA_DISTANCE), Vector3(0.0, _camera_y, 0.0))
	($Scenery as RisingTideScenery).follow(_camera_y, water_level)


func _update_hud() -> void:
	var me: TideClimber = _climbers.get(multiplayer.get_unique_id())
	if me and is_instance_valid(me):
		_height_label.text = "%d m" % maxi(int(me.position.y), 0)
		if not me.is_out and me.position.y >= Achievements.TIDE_CLIMBER_HEIGHT:
			Achievements.unlock(Achievements.TIDE_CLIMBER)
		var gap := me.position.y - water_level
		if me.is_out:
			_gap_label.text = tr(&"TIDE_SPECTATOR")
		else:
			_gap_label.text = tr(&"TIDE_WATER_GAP") % maxf(gap, 0.0)
		var danger := clampf(1.0 - gap / 6.0, 0.0, 1.0)
		_gap_label.modulate = Color(0.7, 0.9, 1.0).lerp(Color(1.0, 0.4, 0.4), danger)
		# Son de saut local.
		if _local_grounded and not me.grounded and me.velocity.y > 1.0:
			_jump_sound.play()
		_local_grounded = me.grounded
	var entries: Array[Dictionary] = []
	for peer_id in _climbers:
		var climber := _climbers[peer_id]
		if not is_instance_valid(climber):
			continue
		var info := get_player_info(peer_id)
		entries.append({
			"y": climber.position.y,
			"color": info.color if info else Color.WHITE,
			"local": peer_id == multiplayer.get_unique_id(),
			"out": climber.is_out,
		})
		var label: Label = _cards.get(peer_id)
		if label and not climber.is_out:
			label.text = "%d m" % maxi(int(climber.position.y), 0)
	_gauge.set_data(entries, water_level)


func _show_feed(text: String, color: Color) -> void:
	_feed_label.text = text
	_feed_label.modulate = color
	_feed_label.pivot_offset = _feed_label.size * 0.5
	_feed_label.scale = Vector2(1.3, 1.3)
	create_tween().tween_property(_feed_label, ^"scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)


func _card_box(border: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.1, 0.1, 0.18, 0.88)
	box.border_color = border
	box.border_width_top = 7
	box.set_corner_radius_all(18)
	box.set_content_margin_all(12)
	box.shadow_color = Color(0, 0, 0, 0.3)
	box.shadow_size = 6
	return box


func _style_hud() -> void:
	var box := _card_box(Color(0.3, 0.7, 1.0))
	box.content_margin_left = 28
	box.content_margin_right = 28
	_height_card.add_theme_stylebox_override(&"panel", box)
	_height_label.add_theme_color_override(&"font_color", Color(1.0, 0.95, 0.7))


func _build_cards() -> void:
	for info in players:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override(&"panel", _card_box(info.color))
		card.custom_minimum_size = Vector2(160, 0)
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
		var height := Label.new()
		height.text = "0 m"
		height.theme_type_variation = &"HeaderSmall"
		height.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		height.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		column.add_child(height)
		_cards_row.add_child(card)
		_cards[info.peer_id] = height


# --- Fantômes farceurs (vue de côté) -------------------------------------------------------

func ghosts_enabled() -> bool:
	return true


func ghost_side_view() -> bool:
	return true


## Zone (x, y) : de juste au-dessus de l'eau jusqu'un peu au-dessus du premier grimpeur.
func ghost_bounds() -> Rect2:
	var bottom := water_level + 1.0
	var top := bottom + 8.0
	for climber: TideClimber in _climbers.values():
		if climber.is_active():
			top = maxf(top, climber.position.y + GHOST_REACH_ABOVE)
	return Rect2(-TideTower.HALF_WIDTH, bottom, TideTower.HALF_WIDTH * 2.0, top - bottom)


func ghost_blast_radius() -> float:
	return 1.7


func ghost_targets() -> Array[Vector3]:
	var targets: Array[Vector3] = []
	for climber: TideClimber in _climbers.values():
		if climber.is_active():
			targets.append(climber.global_position + Vector3.UP * 0.8)
	return targets


## Souffle : les grimpeurs proches sont sonnés (et plaqués vers le bas s'ils sautaient).
func _server_ghost_blast(_ghost_peer_id: int, at: Vector3) -> void:
	for climber: TideClimber in _climbers.values():
		if not climber.is_active():
			continue
		var body := climber.global_position + Vector3.UP * 0.8
		if Vector2(body.x - at.x, body.y - at.y).length() <= ghost_blast_radius():
			climber.get_stomped()
