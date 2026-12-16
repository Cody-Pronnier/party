class_name PaintHop
extends Minigame
## Mini-jeu « Saute-Peinture ».
##
## Chaque joueur bondit de case en case et peint à sa couleur les cases où il atterrit (y compris
## celles des autres). Des pots d'or apparaissent : en ramasser un « encaisse » toutes ses cases
## (elles rapportent un point chacune et redeviennent neutres, donc à l'abri des voleurs).
## L'éclaboussure (bouton d'action) peint les 3 × 3 cases autour de soi et sonne les voisins.
## À la fin du temps : points encaissés + cases encore à sa couleur ; le plus haut total gagne.
##
## Le serveur simule tout ; les cases et les pots sont transmis aux clients par RPC.

const HOPPER_SCENE: PackedScene = preload("res://src/minigames/paint_hop/hopper/paint_hopper.tscn")

const TIME_LIMIT: float = 60.0
const HURRY_TIME: float = 10.0
## Cases de départ (dans l'ordre : les deux premiers joueurs sont face à face).
const START_CELLS: Array[Vector2i] = [
	Vector2i(1, 1), Vector2i(9, 9), Vector2i(9, 1), Vector2i(1, 9),
	Vector2i(5, 1), Vector2i(5, 9), Vector2i(1, 5), Vector2i(9, 5),
]
const SPLASH_RADIUS: int = 1
const PICKUP_COLOR: Color = Color(1.0, 0.78, 0.15)
const PICKUP_SCALE: float = 1.5

@export_group("Pickups")
@export var first_pickup: float = 6.0
@export var pickup_delay_min: float = 2.5
@export var pickup_delay_max: float = 5.0
## Les pots n'apparaissent pas à moins de cette distance (en cases) d'un joueur.
@export var pickup_min_distance: int = 3

var _rng := RandomNumberGenerator.new()
var _hoppers: Dictionary[int, PaintHopper] = {}
## Points encaissés (identifiant de pair → points), sur tous les pairs.
var _banked: Dictionary[int, int] = {}
## Pots présents : identifiant → case.
var _pickups: Dictionary[int, Vector2i] = {}
var _pickup_nodes: Dictionary[int, Node3D] = {}
var _next_pickup_id: int = 1
var _next_pickup_at: float = 0.0
var _hurried: bool = false
var _finishing: bool = false
var _score_cards: Dictionary[int, Dictionary] = {}
var _local_was_airborne: bool = false

@onready var _board: PaintBoard = $Board
@onready var _hoppers_root: Node3D = $Hoppers
@onready var _pickups_root: Node3D = $Pickups
@onready var _spawner: MultiplayerSpawner = $HopperSpawner
@onready var _timer_label: Label = %TimerLabel
@onready var _timer_card: PanelContainer = %TimerCard
@onready var _feed_label: Label = %FeedLabel
@onready var _score_row: HBoxContainer = %ScoreRow
@onready var _splash_card: PanelContainer = %SplashCard
@onready var _splash_label: Label = %SplashLabel
@onready var _hop_sound: AudioStreamPlayer = $HopSound
@onready var _splash_sound: AudioStreamPlayer = $SplashSound
@onready var _bank_sound: AudioStreamPlayer = $BankSound
@onready var _alert_sound: AudioStreamPlayer = $AlertSound


func _on_setup() -> void:
	_rng.randomize()
	_spawner.spawn_function = _spawn_hopper
	var palette: Dictionary[int, Color] = {}
	for info in players:
		palette[info.peer_id] = info.color
		_banked[info.peer_id] = 0
	_board.set_palette(palette)
	_feed_label.text = ""
	_timer_label.text = str(ceili(TIME_LIMIT))
	_splash_card.visible = false
	_style_timer_card()
	_build_score_row()
	($Camera3D as Camera3D).look_at_from_position(Vector3(0.0, 20.5, 12.0), Vector3(0.0, 0.0, 1.1))
	($Scenery as PaintHopScenery).build()


func _on_server_spawn() -> void:
	for index in players.size():
		_spawner.spawn({ "peer_id": players[index].peer_id, "index": index })


func _on_begin() -> void:
	_set_controls_enabled(true)
	_splash_card.visible = _hoppers.has(multiplayer.get_unique_id())
	if multiplayer.is_server():
		_next_pickup_at = first_pickup
		# Chacun commence avec sa case de départ.
		for hopper: PaintHopper in _hoppers.values():
			_rpc_paint.rpc(hopper.peer_id, PackedInt32Array([PaintBoard.index_of(hopper.cell)]))


func _on_stop() -> void:
	_set_controls_enabled(false)


func _on_server_player_left(peer_id: int) -> void:
	var hopper: PaintHopper = _hoppers.get(peer_id)
	if hopper:
		hopper.queue_free()
	_hoppers.erase(peer_id)
	if players.size() <= 1 and not _finishing and is_running:
		_finishing = true
		server_finish(players[0].peer_id if players.size() == 1 else DRAW)


func _on_server_despawn() -> void:
	for hopper in _hoppers_root.get_children():
		hopper.queue_free()


func _physics_process(delta: float) -> void:
	super(delta)
	if not is_running:
		return
	if not multiplayer.is_server():
		return
	if not _hurried and elapsed >= TIME_LIMIT - HURRY_TIME:
		_hurried = true
		_rpc_hurry.rpc()
	if elapsed >= _next_pickup_at and _pickups.size() < max_pickups():
		_server_spawn_pickup()
	if elapsed >= TIME_LIMIT:
		_server_finish_by_score()


func _process(delta: float) -> void:
	var left := maxf(TIME_LIMIT - elapsed, 0.0)
	_timer_label.text = str(ceili(left))
	# Les pots tournent et flottent.
	for node: Node3D in _pickup_nodes.values():
		node.rotation.y += delta * 2.0
		node.position.y = 0.35 + sin(Time.get_ticks_msec() * 0.004 + node.position.x) * 0.1
	var me: PaintHopper = _hoppers.get(multiplayer.get_unique_id())
	if me and is_instance_valid(me):
		var airborne := me.position.y > 0.04
		if airborne and not _local_was_airborne:
			_hop_sound.pitch_scale = randf_range(1.05, 1.25)
			_hop_sound.play()
		_local_was_airborne = airborne
		_splash_label.text = tr(&"PAINT_SPLASH_READY") if me.splash_ready else tr(&"PAINT_SPLASH_WAIT")
		_splash_card.modulate.a = 1.0 if me.splash_ready else 0.55
	_refresh_scores()


# --- Requêtes (utilisées aussi par les IA) -----------------------------------------------

var board: PaintBoard:
	get:
		return _board


func get_hoppers() -> Array[PaintHopper]:
	var result: Array[PaintHopper] = []
	result.assign(_hoppers.values())
	return result


func pickup_cells() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	result.assign(_pickups.values())
	return result


func banked_points(peer_id: int) -> int:
	return _banked.get(peer_id, 0)


func total_score(peer_id: int) -> int:
	return banked_points(peer_id) + _board.count_for(peer_id)


func max_pickups() -> int:
	return 1 if players.size() <= 3 else 2


## Case dans la grille et libre de tout autre joueur.
func is_cell_free(cell: Vector2i, except: PaintHopper = null) -> bool:
	if not PaintBoard.in_bounds(cell):
		return false
	for hopper: PaintHopper in _hoppers.values():
		if hopper != except and hopper.occupies(cell):
			return false
	return true


# --- Serveur -----------------------------------------------------------------------------

## Atterrissage : peint la case et ramasse un éventuel pot.
func server_landed(hopper: PaintHopper) -> void:
	var index := PaintBoard.index_of(hopper.cell)
	if _board.owners[index] != hopper.peer_id:
		_rpc_paint.rpc(hopper.peer_id, PackedInt32Array([index]))
	for pickup_id: int in _pickups.keys():
		if _pickups[pickup_id] == hopper.cell:
			_server_bank(hopper, pickup_id)
			break


## Éclaboussure : peint le carré autour du joueur et sonne ceux qui s'y trouvent.
func server_splash(hopper: PaintHopper) -> void:
	var cells := PackedInt32Array()
	for dy in range(-SPLASH_RADIUS, SPLASH_RADIUS + 1):
		for dx in range(-SPLASH_RADIUS, SPLASH_RADIUS + 1):
			var cell := hopper.cell + Vector2i(dx, dy)
			if PaintBoard.in_bounds(cell) and _board.owner_at(cell) != hopper.peer_id:
				cells.append(PaintBoard.index_of(cell))
	var victims := PackedInt32Array()
	for other: PaintHopper in _hoppers.values():
		if other == hopper or other.stun_left > 0.0:
			continue
		var gap := (other.target_cell if other.is_hopping() else other.cell) - hopper.cell
		if maxi(absi(gap.x), absi(gap.y)) <= SPLASH_RADIUS:
			other.get_stunned()
			victims.append(other.peer_id)
	_rpc_splash.rpc(hopper.peer_id, PaintBoard.index_of(hopper.cell), victims)
	if not cells.is_empty():
		_rpc_paint.rpc(hopper.peer_id, cells)


func _server_bank(hopper: PaintHopper, pickup_id: int) -> void:
	var cells := _board.cells_of(hopper.peer_id)
	var total := banked_points(hopper.peer_id) + cells.size()
	_rpc_bank.rpc(hopper.peer_id, pickup_id, cells, total)
	_next_pickup_at = elapsed + _rng.randf_range(pickup_delay_min, pickup_delay_max)


func _server_spawn_pickup() -> void:
	var candidates: Array[Vector2i] = []
	var fallback: Array[Vector2i] = []
	for y in PaintBoard.SIZE:
		for x in PaintBoard.SIZE:
			var cell := Vector2i(x, y)
			if not is_cell_free(cell) or cell in _pickups.values():
				continue
			fallback.append(cell)
			var nearest := 99
			for hopper: PaintHopper in _hoppers.values():
				var gap := hopper.cell - cell
				nearest = mini(nearest, absi(gap.x) + absi(gap.y))
			if nearest >= pickup_min_distance:
				candidates.append(cell)
	var pool := candidates if not candidates.is_empty() else fallback
	if pool.is_empty():
		return
	var cell := pool[_rng.randi_range(0, pool.size() - 1)]
	_rpc_spawn_pickup.rpc(_next_pickup_id, cell)
	_next_pickup_id += 1
	_next_pickup_at = elapsed + _rng.randf_range(pickup_delay_min, pickup_delay_max)


func _server_finish_by_score() -> void:
	if _finishing:
		return
	_finishing = true
	var best: Array[int] = []
	var best_score := -1
	for info in players:
		var score := total_score(info.peer_id)
		if score > best_score:
			best_score = score
			best = [info.peer_id]
		elif score == best_score:
			best.append(info.peer_id)
	server_finish(best[0] if best.size() == 1 else DRAW)


# --- Apparition --------------------------------------------------------------------------

func _spawn_hopper(data: Dictionary) -> Node:
	var peer_id: int = data.peer_id
	var info := get_player_info(peer_id)
	var hopper: PaintHopper = HOPPER_SCENE.instantiate()
	hopper.name = "Hopper_%d" % peer_id
	hopper.configure(peer_id, info, START_CELLS[int(data.index) % START_CELLS.size()])
	hopper.game = self
	_hoppers[peer_id] = hopper
	hopper.tree_exiting.connect(func() -> void: _hoppers.erase(peer_id))
	if multiplayer.is_server() and info and info.is_bot:
		var brain := PaintBotBrain.new()
		brain.name = "BotBrain"
		brain.setup(hopper, self, info.bot_difficulty)
		hopper.add_child(brain)
	return hopper


func _set_controls_enabled(enabled: bool) -> void:
	for hopper: PaintHopper in _hoppers.values():
		hopper.controls_enabled = enabled


# --- Événements (tous les pairs) ---------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _rpc_paint(peer_id: int, cells: PackedInt32Array) -> void:
	for index in cells:
		_board.paint_cell(index, peer_id)


@rpc("authority", "call_local", "reliable")
func _rpc_splash(peer_id: int, center: int, victims: PackedInt32Array) -> void:
	var info := get_player_info(peer_id)
	var color := info.color if info else Color.WHITE
	_spawn_splash_fx(PaintBoard.cell_to_world(PaintBoard.cell_of(center)), color)
	_splash_sound.pitch_scale = randf_range(0.9, 1.1)
	_splash_sound.play()
	var me := multiplayer.get_unique_id()
	if peer_id == me:
		Settings.vibrate(0.3, 0.5, 0.15)
	if me in victims:
		Settings.vibrate(0.8, 0.8, 0.3)
	if not victims.is_empty():
		var names: PackedStringArray = []
		for victim in victims:
			var victim_info := get_player_info(victim)
			names.append(victim_info.display_name if victim_info else "?")
		_show_feed(tr(&"PAINT_STUNNED") % ", ".join(names), color.lightened(0.35))


@rpc("authority", "call_local", "reliable")
func _rpc_spawn_pickup(pickup_id: int, cell: Vector2i) -> void:
	_pickups[pickup_id] = cell
	var node := _make_pickup_node()
	node.position = PaintBoard.cell_to_world(cell) + Vector3(0, 0.35, 0)
	node.scale = Vector3.ONE * 0.01
	_pickups_root.add_child(node)
	_pickup_nodes[pickup_id] = node
	create_tween().tween_property(node, ^"scale", Vector3.ONE * PICKUP_SCALE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_alert_sound.pitch_scale = 1.4
	_alert_sound.play()


@rpc("authority", "call_local", "reliable")
func _rpc_bank(peer_id: int, pickup_id: int, cells: PackedInt32Array, total: int) -> void:
	_pickups.erase(pickup_id)
	var node: Node3D = _pickup_nodes.get(pickup_id)
	_pickup_nodes.erase(pickup_id)
	if node:
		var tween := create_tween()
		tween.tween_property(node, ^"scale", Vector3.ONE * PICKUP_SCALE * 1.6, 0.15)
		tween.tween_property(node, ^"scale", Vector3.ONE * 0.01, 0.15)
		tween.tween_callback(node.queue_free)
	var gained := total - banked_points(peer_id)
	_banked[peer_id] = total
	for index in cells:
		_board.paint_cell(index, PaintBoard.NEUTRAL)
	var info := get_player_info(peer_id)
	var player_name := info.display_name if info else "?"
	var color := info.color if info else Color.WHITE
	_show_feed(tr(&"PAINT_BANKED") % [player_name, gained], color.lightened(0.35))
	_bank_sound.pitch_scale = 1.0 + clampf(gained / 40.0, 0.0, 0.4)
	_bank_sound.play()
	if peer_id == multiplayer.get_unique_id():
		Settings.vibrate(0.4, 0.4, 0.2)
	_pulse_card(peer_id)


@rpc("authority", "call_local", "reliable")
func _rpc_hurry() -> void:
	_show_feed(tr(&"PAINT_HURRY"), Color(1.0, 0.5, 0.45))
	_alert_sound.pitch_scale = 0.8
	_alert_sound.play()
	var box: StyleBoxFlat = _timer_card.get_theme_stylebox(&"panel")
	box.border_color = Color(1.0, 0.35, 0.35)
	_timer_label.add_theme_color_override(&"font_color", Color(1.0, 0.55, 0.5))
	var pulse := create_tween().set_loops(int(HURRY_TIME))
	pulse.tween_property(_timer_card, ^"scale", Vector2(1.12, 1.12), 0.15)
	pulse.tween_property(_timer_card, ^"scale", Vector2.ONE, 0.85)


# --- Visuels -----------------------------------------------------------------------------

## Pot d'or : seau doré rempli de peinture dorée, avec une anse.
func _make_pickup_node() -> Node3D:
	var root := Node3D.new()
	var gold := StandardMaterial3D.new()
	gold.albedo_color = PICKUP_COLOR
	gold.metallic = 0.7
	gold.roughness = 0.25
	gold.emission_enabled = true
	gold.emission = PICKUP_COLOR
	gold.emission_energy_multiplier = 0.35
	var body := CylinderMesh.new()
	body.top_radius = 0.36
	body.bottom_radius = 0.28
	body.height = 0.5
	body.material = gold
	var bucket := MeshInstance3D.new()
	bucket.mesh = body
	bucket.position.y = 0.25
	root.add_child(bucket)
	var paint_material := StandardMaterial3D.new()
	paint_material.albedo_color = Color(1.0, 0.95, 0.6)
	paint_material.emission_enabled = true
	paint_material.emission = Color(1.0, 0.9, 0.4)
	var paint := CylinderMesh.new()
	paint.top_radius = 0.32
	paint.bottom_radius = 0.32
	paint.height = 0.04
	paint.material = paint_material
	var surface := MeshInstance3D.new()
	surface.mesh = paint
	surface.position.y = 0.49
	root.add_child(surface)
	var handle_mesh := TorusMesh.new()
	handle_mesh.inner_radius = 0.3
	handle_mesh.outer_radius = 0.36
	handle_mesh.material = gold
	var handle := MeshInstance3D.new()
	handle.mesh = handle_mesh
	handle.rotation.x = PI * 0.5
	handle.position.y = 0.5
	root.add_child(handle)
	var glow := OmniLight3D.new()
	glow.light_color = PICKUP_COLOR
	glow.light_energy = 1.2
	glow.omni_range = 2.0
	glow.position.y = 0.6
	root.add_child(glow)
	# Colonne de lumière pour repérer le pot de loin.
	var beam_material := StandardMaterial3D.new()
	beam_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	beam_material.albedo_color = Color(PICKUP_COLOR, 0.28)
	beam_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var beam_mesh := CylinderMesh.new()
	beam_mesh.top_radius = 0.3
	beam_mesh.bottom_radius = 0.45
	beam_mesh.height = 3.5
	beam_mesh.cap_top = false
	beam_mesh.cap_bottom = false
	beam_mesh.material = beam_material
	var beam := MeshInstance3D.new()
	beam.mesh = beam_mesh
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.position.y = 1.75
	root.add_child(beam)
	root.scale = Vector3.ONE * PICKUP_SCALE
	return root


## Gerbe de peinture : quelques gouttes qui jaillissent puis retombent.
func _spawn_splash_fx(center: Vector3, color: Color) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.2
	var drop := SphereMesh.new()
	drop.radius = 0.16
	drop.height = 0.32
	drop.radial_segments = 8
	drop.rings = 4
	drop.material = material
	for i in 12:
		var instance := MeshInstance3D.new()
		instance.mesh = drop
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.position = center + Vector3(0, 0.4, 0)
		add_child(instance)
		var angle := TAU * i / 12.0 + randf_range(-0.2, 0.2)
		var reach := randf_range(1.0, PaintBoard.TILE * 1.4)
		var land := center + Vector3(cos(angle) * reach, 0.05, sin(angle) * reach)
		var peak := (instance.position + land) * 0.5 + Vector3(0, randf_range(0.9, 1.4), 0)
		var tween := create_tween()
		tween.tween_property(instance, ^"position", peak, 0.16).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		tween.tween_property(instance, ^"position", land, 0.16).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		tween.tween_property(instance, ^"scale", Vector3(1.6, 0.15, 1.6), 0.08)
		tween.tween_interval(0.25)
		tween.tween_property(instance, ^"scale", Vector3.ZERO, 0.2)
		tween.tween_callback(instance.queue_free)


func _show_feed(text: String, color: Color) -> void:
	_feed_label.text = text
	_feed_label.modulate = color
	_feed_label.pivot_offset = _feed_label.size * 0.5
	_feed_label.scale = Vector2(1.3, 1.3)
	create_tween().tween_property(_feed_label, ^"scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)


func _style_timer_card() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.1, 0.1, 0.18, 0.88)
	box.border_color = PICKUP_COLOR
	box.set_border_width_all(4)
	box.set_corner_radius_all(22)
	box.set_content_margin_all(10)
	box.content_margin_left = 28
	box.content_margin_right = 28
	box.shadow_color = Color(0, 0, 0, 0.3)
	box.shadow_size = 6
	_timer_card.add_theme_stylebox_override(&"panel", box)
	_timer_card.resized.connect(func() -> void: _timer_card.pivot_offset = _timer_card.size * 0.5)
	var splash_box := box.duplicate() as StyleBoxFlat
	splash_box.border_color = Color(0.5, 0.85, 1.0)
	splash_box.set_corner_radius_all(16)
	splash_box.content_margin_left = 18
	splash_box.content_margin_right = 18
	_splash_card.add_theme_stylebox_override(&"panel", splash_box)


func _build_score_row() -> void:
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
		card.custom_minimum_size = Vector2(160, 0)
		card.resized.connect(func() -> void: card.pivot_offset = card.size * 0.5)
		var column := VBoxContainer.new()
		column.alignment = BoxContainer.ALIGNMENT_CENTER
		column.add_theme_constant_override(&"separation", 0)
		card.add_child(column)
		var name_label := Label.new()
		name_label.text = info.display_name
		name_label.theme_type_variation = &"HeaderSmall"
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		name_label.add_theme_color_override(&"font_color", info.color.lightened(0.3))
		column.add_child(name_label)
		var banked := Label.new()
		banked.text = "0"
		banked.theme_type_variation = &"HeaderMedium"
		banked.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		banked.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		banked.add_theme_color_override(&"font_color", PICKUP_COLOR)
		column.add_child(banked)
		var on_board := Label.new()
		on_board.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		on_board.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		on_board.add_theme_color_override(&"font_color", info.color.lightened(0.45))
		column.add_child(on_board)
		_score_row.add_child(card)
		_score_cards[info.peer_id] = { "card": card, "banked": banked, "board": on_board, "box": box }


func _refresh_scores() -> void:
	var leader := DRAW
	var best := 0
	for peer_id: int in _score_cards:
		var score := total_score(peer_id)
		if score > best:
			best = score
			leader = peer_id
		elif score == best:
			leader = DRAW
	for peer_id: int in _score_cards:
		var entry := _score_cards[peer_id]
		(entry.banked as Label).text = str(banked_points(peer_id))
		(entry.board as Label).text = tr(&"PAINT_ON_BOARD") % _board.count_for(peer_id)
		var box: StyleBoxFlat = entry.box
		box.set_border_width_all(4 if peer_id == leader else 0)
		box.border_width_top = 7
		box.border_color = PICKUP_COLOR if peer_id == leader else _color_of(peer_id)


func _color_of(peer_id: int) -> Color:
	var info := get_player_info(peer_id)
	return info.color if info else Color.WHITE


func _pulse_card(peer_id: int) -> void:
	var entry: Dictionary = _score_cards.get(peer_id, {})
	if entry.is_empty():
		return
	var card: PanelContainer = entry.card
	var tween := create_tween()
	tween.tween_property(card, ^"scale", Vector2(1.15, 1.15), 0.1)
	tween.tween_property(card, ^"scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)
