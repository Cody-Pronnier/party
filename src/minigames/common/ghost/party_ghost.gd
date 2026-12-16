class_name PartyGhost
extends Node3D
## Fantôme farceur : ce que devient un joueur éliminé dans les mini-jeux qui le permettent
## (voir [method Minigame.ghosts_enabled]). Il flotte au-dessus de l'arène, se déplace avec
## les mêmes commandes, et « souffle » (action principale, avec recharge) sur la zone sous lui :
## l'effet dépend du mini-jeu ([method Minigame._server_ghost_blast]).
##
## Simulé par le serveur ; position et recharge répliquées. Les bots éliminés deviennent aussi
## des fantômes, guidés par une petite IA.

const SPEED: float = 7.5
const COOLDOWN: float = 4.5
## Taille du fantôme (lisible de loin, vu par la caméra haute des mini-jeux).
const VISUAL_SCALE: float = 1.35
## IA : temps de réaction avant de souffler sur une cible à portée.
const BOT_AIM_TIME: Vector2 = Vector2(0.3, 1.0)
## Vue de côté : décalage vers la caméra (devant le décor).
const SIDE_DEPTH: float = 1.5

## 0 → 1 : recharge du souffle (1 = prêt). Répliqué pour l'interface et le visuel.
@export var charge: float = 1.0

var peer_id: int = 0
var player_name: String = ""
var player_color: Color = Color.WHITE
var is_bot: bool = false

var _side_view: bool = false
var _minigame: Minigame
var _visual: Node3D
var _target_ring: MeshInstance3D
var _ring_material: StandardMaterial3D
var _time: float = 0.0
var _bot_target := Vector3.INF
var _bot_retarget: float = 0.0
var _bot_aim: float = -1.0
var _rng := RandomNumberGenerator.new()
var _hud: CanvasLayer
var _hud_bar: ProgressBar
var _hud_state: Label

@onready var input: PlayerInput = $Input
@onready var _blast_sound: AudioStreamPlayer3D = $BlastSound


## Appelée par la fonction de spawn, sur TOUS les pairs, avant l'entrée dans l'arbre.
func configure(owner_peer_id: int, info: PlayerInfo, minigame: Minigame, at: Vector3) -> void:
	peer_id = owner_peer_id
	_minigame = minigame
	player_name = info.display_name if info else "?"
	player_color = info.color if info else Color.WHITE
	is_bot = info != null and info.is_bot
	_side_view = minigame.ghost_side_view()
	if _side_view:
		position = Vector3(at.x, at.y + 1.2, at.z + SIDE_DEPTH)
	else:
		position = Vector3(at.x, minigame.ghost_height(), at.z)
	var player_input: PlayerInput = get_node(^"Input")
	player_input.is_bot = is_bot
	player_input.set_multiplayer_authority(Network.SERVER_ID if is_bot else owner_peer_id)


func _ready() -> void:
	_rng.randomize()
	_build_visual()
	if multiplayer.is_server():
		charge = 0.4 # Un court répit après l'élimination.
		input.action_pressed.connect(_on_action_pressed)
	if _is_local():
		_build_hud()
	# Apparition : le fantôme « gonfle » depuis le point de chute.
	_visual.scale = Vector3.ONE * 0.1
	create_tween().tween_property(_visual, ^"scale", Vector3.ONE, 0.5) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _is_local() -> bool:
	return not is_bot and peer_id == multiplayer.get_unique_id()


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server() or not is_instance_valid(_minigame) or not _minigame.is_running:
		return
	charge = minf(charge + delta / COOLDOWN, 1.0)
	var stick := input.move_direction.limit_length(1.0)
	var direction := Vector3(stick.x, -stick.y, 0.0) if _side_view else Vector3(stick.x, 0.0, stick.y)
	if is_bot:
		direction = _bot_steer(delta)
	position += direction * SPEED * delta
	var bounds := _minigame.ghost_bounds()
	position.x = clampf(position.x, bounds.position.x, bounds.end.x)
	if _side_view:
		position.y = clampf(position.y, bounds.position.y, bounds.end.y)
	else:
		position.z = clampf(position.z, bounds.position.y, bounds.end.y)


func _process(delta: float) -> void:
	_time += delta
	# Flotte doucement et penche dans le sens du déplacement.
	_visual.position.y = sin(_time * 2.4) * 0.15
	_visual.rotation.z = lerpf(_visual.rotation.z, -input.move_direction.x * 0.3, minf(delta * 6.0, 1.0))
	_visual.rotation.x = lerpf(_visual.rotation.x, input.move_direction.y * 0.25, minf(delta * 6.0, 1.0))
	if is_instance_valid(_minigame):
		if _side_view:
			_target_ring.global_position = global_position
		else:
			_target_ring.global_position = Vector3(global_position.x, _minigame.ghost_ground_y() + 0.06, global_position.z)
	var is_charged := charge >= 1.0
	_ring_material.albedo_color = Color(player_color.lightened(0.4), 0.85 if is_charged else 0.25)
	_target_ring.scale = Vector3.ONE * (1.0 + (sin(_time * 6.0) * 0.05 if is_charged else 0.0))
	if _hud:
		_hud_bar.value = charge
		_hud_state.text = tr(&"GHOST_READY") if is_charged else tr(&"GHOST_RECHARGING")
		_hud_state.modulate = Color("#7dff9a") if is_charged else Color(1.0, 1.0, 1.0, 0.7)


func _on_action_pressed(action: StringName) -> void:
	if action != &"action_primary" or charge < 1.0:
		return
	if not is_instance_valid(_minigame) or not _minigame.is_running:
		return
	charge = 0.0
	var at := position if _side_view else Vector3(position.x, _minigame.ghost_ground_y(), position.z)
	_minigame._server_ghost_blast(peer_id, at)
	_rpc_blast.rpc(at)


## (Tous les pairs) Souffle : onde qui s'élargit au sol et petites bouffées.
@rpc("authority", "call_local", "reliable")
func _rpc_blast(at: Vector3) -> void:
	_blast_sound.pitch_scale = randf_range(0.5, 0.6)
	_blast_sound.play()
	var radius := _minigame.ghost_blast_radius() if is_instance_valid(_minigame) else 2.4
	var wave := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.85
	torus.outer_radius = 1.0
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(player_color.lightened(0.5), 0.9)
	torus.material = material
	wave.mesh = torus
	wave.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wave.top_level = true
	add_child(wave)
	if _side_view:
		wave.rotation.x = PI * 0.5
		wave.global_position = at
	else:
		wave.global_position = at + Vector3.UP * 0.1
	wave.scale = Vector3(0.3, 1.0, 0.3)
	var tween := wave.create_tween()
	tween.tween_property(wave, ^"scale", Vector3(radius, 1.0, radius), 0.35).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tween.parallel().tween_property(material, ^"albedo_color:a", 0.0, 0.45)
	tween.tween_callback(wave.queue_free)
	# Le fantôme se gonfle en soufflant.
	var puff := create_tween()
	puff.tween_property(_visual, ^"scale", Vector3(1.25, 0.8, 1.25), 0.08)
	puff.tween_property(_visual, ^"scale", Vector3.ONE, 0.4).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	if _is_local():
		Settings.vibrate(0.3, 0.3, 0.12)
		Achievements.add_progress("ghost_blasts", 1, Achievements.POLTERGEIST_BLASTS, Achievements.POLTERGEIST)


# --- IA (fantôme d'un bot) ------------------------------------------------------------------

func _bot_steer(delta: float) -> Vector3:
	_bot_retarget -= delta
	var targets := _minigame.ghost_targets()
	if targets.is_empty():
		return Vector3.ZERO
	if _bot_retarget <= 0.0 or not _bot_target.is_finite():
		_bot_retarget = _rng.randf_range(2.0, 4.0)
		_bot_target = targets[_rng.randi_range(0, targets.size() - 1)]
	# Suit la cible la plus proche du point choisi (les cibles bougent).
	var best := targets[0]
	for target in targets:
		if target.distance_squared_to(_bot_target) < best.distance_squared_to(_bot_target):
			best = target
	_bot_target = best
	var offset := Vector3(best.x - position.x, best.y - position.y, 0.0) if _side_view \
			else Vector3(best.x - position.x, 0.0, best.z - position.z)
	if _any_in_reach(targets) and charge >= 1.0:
		if _bot_aim < 0.0:
			_bot_aim = _rng.randf_range(BOT_AIM_TIME.x, BOT_AIM_TIME.y)
		_bot_aim -= delta
		if _bot_aim <= 0.0:
			_bot_aim = -1.0
			_bot_retarget = 0.0
			input.press_action(&"action_primary")
	return offset.normalized() * clampf(offset.length() / 1.5, 0.0, 0.8) if offset.length() > 0.2 else Vector3.ZERO


## Une cible passe-t-elle sous le fantôme (dans une bonne part du rayon du souffle) ?
func _any_in_reach(targets: Array[Vector3]) -> bool:
	var reach := maxf(0.9, _minigame.ghost_blast_radius() * 0.6)
	for target in targets:
		var gap := Vector2(target.x - position.x, (target.y - position.y) if _side_view else (target.z - position.z))
		if gap.length() < reach:
			return true
	return false


# --- Visuel -----------------------------------------------------------------------------------

func _build_visual() -> void:
	var holder := Node3D.new()
	holder.scale = Vector3.ONE * VISUAL_SCALE
	add_child(holder)
	_visual = Node3D.new()
	_visual.name = "Visual"
	holder.add_child(_visual)
	var sheet := StandardMaterial3D.new()
	sheet.albedo_color = Color(player_color.lerp(Color.WHITE, 0.35), 0.82)
	sheet.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sheet.emission_enabled = true
	sheet.emission = player_color.lerp(Color.WHITE, 0.2)
	sheet.emission_energy_multiplier = 0.35
	sheet.rim_enabled = true
	sheet.rim = 0.6
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.1, 0.08, 0.16)
	# Tête ronde, drap qui s'évase, ourlet ondulé, petits bras.
	_add_sphere(0.55, Vector3(0.0, 0.3, 0.0), Vector3.ONE, sheet)
	var body := CylinderMesh.new()
	body.top_radius = 0.55
	body.bottom_radius = 0.72
	body.height = 0.75
	body.material = sheet
	_add_mesh(body, Vector3(0.0, -0.08, 0.0))
	for i in 8:
		var angle := i * TAU / 8.0
		_add_sphere(0.17, Vector3(cos(angle) * 0.6, -0.46, sin(angle) * 0.6), Vector3(1.0, 1.3, 1.0), sheet)
	for side in [-1.0, 1.0]:
		_add_sphere(0.16, Vector3(side * 0.68, 0.02, 0.1), Vector3(1.0, 0.8, 1.0), sheet)
		_add_sphere(0.09, Vector3(side * 0.2, 0.38, 0.47), Vector3(0.8, 1.3, 0.5), dark)
	_add_sphere(0.08, Vector3(0.0, 0.16, 0.52), Vector3(1.0, 1.2, 0.5), dark)
	for child in _visual.get_children():
		(child as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var label := Label3D.new()
	label.text = player_name
	label.position = Vector3.UP * 1.6
	label.pixel_size = 0.012
	label.font_size = 36
	label.outline_size = 10
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.modulate = player_color.lightened(0.4)
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	add_child(label)

	# Zone visée au sol (rayon du souffle).
	_target_ring = MeshInstance3D.new()
	var ring := TorusMesh.new()
	var radius := _minigame.ghost_blast_radius() if is_instance_valid(_minigame) else 2.4
	ring.inner_radius = radius - 0.12
	ring.outer_radius = radius
	_ring_material = StandardMaterial3D.new()
	_ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material = _ring_material
	_target_ring.mesh = ring
	_target_ring.top_level = true
	if _side_view:
		_target_ring.rotation.x = PI * 0.5
	_target_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_target_ring)


func _add_sphere(radius: float, at: Vector3, squash: Vector3, material: Material) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.material = material
	_add_mesh(mesh, at).scale = squash


func _add_mesh(mesh: Mesh, at: Vector3) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	_visual.add_child(instance)
	return instance


## Panneau du joueur local devenu fantôme (à gauche, à mi-hauteur).
func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.layer = 2
	add_child(_hud)
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"CardPanel"
	panel.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	panel.offset_left = 24.0
	panel.offset_top = -90.0
	panel.custom_minimum_size = Vector2(330, 0)
	_hud.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 8)
	panel.add_child(box)
	var title := Label.new()
	title.text = "GHOST_TITLE"
	title.theme_type_variation = &"HeaderSmall"
	title.add_theme_color_override(&"font_color", player_color.lerp(Color.WHITE, 0.55))
	box.add_child(title)
	var hint := Label.new()
	hint.text = _minigame.ghost_hint_key() if is_instance_valid(_minigame) else &"GHOST_HINT"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override(&"font_size", 17)
	hint.modulate = Color(1.0, 1.0, 1.0, 0.85)
	box.add_child(hint)
	_hud_bar = ProgressBar.new()
	_hud_bar.custom_minimum_size = Vector2(0, 16)
	_hud_bar.max_value = 1.0
	_hud_bar.step = 0.0
	_hud_bar.show_percentage = false
	var fill := StyleBoxFlat.new()
	fill.bg_color = player_color.lerp(Color.WHITE, 0.3)
	fill.set_corner_radius_all(8)
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.1, 0.07, 0.2, 0.9)
	back.set_corner_radius_all(8)
	_hud_bar.add_theme_stylebox_override(&"fill", fill)
	_hud_bar.add_theme_stylebox_override(&"background", back)
	box.add_child(_hud_bar)
	_hud_state = Label.new()
	_hud_state.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_hud_state.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud_state.add_theme_font_size_override(&"font_size", 18)
	box.add_child(_hud_state)
	panel.scale = Vector2.ZERO
	create_tween().tween_property(panel, ^"scale", Vector2.ONE, 0.35).set_delay(0.6) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
