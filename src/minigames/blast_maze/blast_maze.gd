class_name BlastMaze
extends Minigame
## Mini-jeu « Labyrinthe explosif ».
##
## Les joueurs courent dans un labyrinthe de piliers et de caisses et posent des bombes qui
## explosent en croix (les flammes s'arrêtent sur les piliers et cassent la première caisse).
## Les bombes touchées par une flamme explosent en chaîne. Les caisses cachent des bonus :
## une bombe de plus, plus de portée, plus de vitesse. Soufflé = éliminé ; dernier debout gagnant.
## Après [constant SUDDEN_DEATH_AT] s, l'arène se referme anneau par anneau (mort subite).
##
## Le serveur simule tout ; la grille est générée à partir d'une graine commune, et bombes,
## explosions, bonus et murs sont transmis par RPC fiables.

const RUNNER_SCENE: PackedScene = preload("res://src/minigames/blast_maze/runner/blast_runner.tscn")

const FUSE_TIME: float = 2.4
const FLAME_TIME: float = 0.55
const BONUS_CHANCE: float = 0.38
## Poids de tirage des bonus (bombe, portée, vitesse).
const BONUS_WEIGHTS: Array[float] = [0.4, 0.4, 0.2]
const SUDDEN_DEATH_AT: float = 60.0
const RING_INTERVAL: float = 6.0
const RING_WARNING: float = 2.0
const GHOST_STUN: float = 0.9
const GHOST_FUSE: float = 0.7 ## Mèche restante des bombes soufflées par un fantôme.
const DIRECTIONS: Array[Vector2i] = [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]

var _rng := RandomNumberGenerator.new()
var _runners: Dictionary[int, BlastRunner] = {}
var _finishing: bool = false

# Serveur.
var _bombs: Dictionary[int, Dictionary] = {} ## id → { cell, owner, range, time }
var _bomb_at: Dictionary[Vector2i, int] = {}
var _flames: Dictionary[Vector2i, Dictionary] = {} ## case → { time, owner }
var _next_bomb_id: int = 1
var _next_ring: int = 0
var _ring_warned: bool = false

# Tous les pairs.
var _bonuses: Dictionary[Vector2i, int] = {} ## case → BlastProps.Bonus
var _bonus_nodes: Dictionary[Vector2i, Node3D] = {}
var _bomb_nodes: Dictionary[int, Node3D] = {}
var _cards: Dictionary[int, Dictionary] = {}
var _sudden_death: bool = false
var _camera_origin: Vector3
var _shake_tween: Tween

@onready var grid: BlastGrid = $Grid
@onready var _props: Node3D = $Props
@onready var _runners_root: Node3D = $Runners
@onready var _spawner: MultiplayerSpawner = $RunnerSpawner
@onready var _camera: Camera3D = $Camera3D
@onready var _timer_card: PanelContainer = %TimerCard
@onready var _timer_label: Label = %TimerLabel
@onready var _timer_caption: Label = %TimerCaption
@onready var _feed_label: Label = %FeedLabel
@onready var _cards_row: HBoxContainer = %CardsRow
@onready var _place_sound: AudioStreamPlayer = $PlaceSound
@onready var _boom_sound: AudioStreamPlayer = $BoomSound
@onready var _bonus_sound: AudioStreamPlayer = $BonusSound
@onready var _out_sound: AudioStreamPlayer = $OutSound
@onready var _alert_sound: AudioStreamPlayer = $AlertSound


func _on_setup() -> void:
	_rng.randomize()
	_spawner.spawn_function = _spawn_runner
	_feed_label.text = ""
	_camera.look_at_from_position(Vector3(0.0, 17.5, 10.5), Vector3(0.0, 0.0, 1.0))
	($Scenery as BlastMazeScenery).build(Vector2(12.9, 10.0))
	_style_timer_card()
	_build_cards()
	_update_timer()


func _on_server_spawn() -> void:
	# La grille d'abord (même graine partout), puis les joueurs.
	_rpc_build.rpc(_rng.randi(), players.size())
	for index in players.size():
		_spawner.spawn({ "peer_id": players[index].peer_id, "index": index })


func _on_begin() -> void:
	_set_controls_enabled(true)


func _on_stop() -> void:
	_set_controls_enabled(false)


func _on_server_player_left(peer_id: int) -> void:
	var runner: BlastRunner = _runners.get(peer_id)
	if runner:
		runner.queue_free()
	_runners.erase(peer_id)
	_server_check_end()


func _on_server_despawn() -> void:
	for runner in _runners_root.get_children():
		runner.queue_free()


func _physics_process(delta: float) -> void:
	super(delta)
	if not is_running or not multiplayer.is_server():
		return
	_server_tick_bombs(delta)
	_server_tick_flames(delta)
	_server_collect_bonuses()
	_server_sudden_death()
	_server_check_end()


func _process(_delta: float) -> void:
	_update_timer()
	_refresh_cards()


# --- Requêtes (utilisées aussi par les IA) -----------------------------------------------

func get_runners() -> Array[BlastRunner]:
	var result: Array[BlastRunner] = []
	result.assign(_runners.values())
	return result


## Case praticable : vide et sans bombe.
func is_walkable(cell: Vector2i, _runner: BlastRunner = null) -> bool:
	return grid.is_open(cell) and not _bomb_at.has(cell)


func has_bomb(cell: Vector2i) -> bool:
	return _bomb_at.has(cell)


func bonus_at(cell: Vector2i) -> int:
	return _bonuses.get(cell, -1)


func bonus_cells() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	result.assign(_bonuses.keys())
	return result


## Cases touchées par une explosion en [param cell] de portée [param reach] : croix arrêtée
## par les piliers, la première caisse de chaque branche est incluse (et arrête la flamme).
func blast_cells(cell: Vector2i, reach: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = [cell]
	for direction in DIRECTIONS:
		for step in range(1, reach + 1):
			var target := cell + direction * step
			var content := grid.cell_at(target)
			if content == BlastGrid.Cell.WALL:
				break
			result.append(target)
			if content == BlastGrid.Cell.CRATE:
				break
	return result


## Instant (en s) où chaque case menacée va brûler, réactions en chaîne comprises.
## Les cases déjà en flammes valent -durée restante.
func danger_times(extra_bomb_cell: Vector2i = Vector2i(-1, -1), extra_range: int = 0) -> Dictionary[Vector2i, float]:
	var times: Dictionary[int, float] = {}
	var cells_of: Dictionary[int, Array] = {}
	for id: int in _bombs:
		var bomb := _bombs[id]
		times[id] = bomb.time
		cells_of[id] = blast_cells(bomb.cell, bomb.range)
	if extra_bomb_cell.x >= 0:
		times[0] = FUSE_TIME
		cells_of[0] = blast_cells(extra_bomb_cell, extra_range)
	# Propagation des chaînes : une bombe dans le souffle d'une autre explose au plus tard avec elle.
	var changed := true
	while changed:
		changed = false
		for a: int in cells_of:
			for b: int in cells_of:
				if a == b or times[b] <= times[a]:
					continue
				var b_cell: Vector2i = extra_bomb_cell if b == 0 else _bombs[b].cell
				if b_cell in cells_of[a]:
					times[b] = times[a]
					changed = true
	var result: Dictionary[Vector2i, float] = {}
	for id: int in cells_of:
		for cell: Vector2i in cells_of[id]:
			result[cell] = minf(result.get(cell, INF), times[id])
	# Mort subite : l'anneau annoncé (ou sur le point de l'être) va être muré.
	var ring_count := mini(BlastGrid.WIDTH, BlastGrid.HEIGHT) / 2 + 1
	if _next_ring < ring_count:
		var close_in := SUDDEN_DEATH_AT + _next_ring * RING_INTERVAL - elapsed
		if close_in < RING_WARNING + 2.0:
			for y in BlastGrid.HEIGHT:
				for x in BlastGrid.WIDTH:
					var cell := Vector2i(x, y)
					if BlastGrid.ring_of(cell) == _next_ring:
						result[cell] = minf(result.get(cell, INF), maxf(close_in, 0.0))
	for cell: Vector2i in _flames:
		result[cell] = -float(_flames[cell].time)
	return result


# --- Serveur -----------------------------------------------------------------------------

func server_place_bomb(runner: BlastRunner) -> void:
	if not is_running or not runner.controls_enabled or runner.is_out:
		return
	var cell := runner.cell()
	if runner.bombs_down >= runner.bomb_capacity or _bomb_at.has(cell) or not grid.is_open(cell):
		return
	var id := _next_bomb_id
	_next_bomb_id += 1
	runner.bombs_down += 1
	_bombs[id] = { "cell": cell, "owner": runner.peer_id, "range": runner.blast_range, "time": FUSE_TIME }
	_bomb_at[cell] = id
	_rpc_bomb.rpc(id, cell, runner.peer_id)


func _server_tick_bombs(delta: float) -> void:
	var due: Array[int] = []
	for id: int in _bombs:
		_bombs[id].time -= delta
		if _bombs[id].time <= 0.0:
			due.append(id)
	for id in due:
		if _bombs.has(id):
			_server_explode(id)


## Fait exploser une bombe et toutes celles prises dans ses flammes.
func _server_explode(first_id: int) -> void:
	var queue: Array[int] = [first_id]
	var exploded := PackedInt32Array()
	var flame_cells: Dictionary[Vector2i, int] = {} ## case → poseur
	var crates: Dictionary[Vector2i, bool] = {}
	while not queue.is_empty():
		var id: int = queue.pop_front()
		if not _bombs.has(id):
			continue
		var bomb: Dictionary = _bombs[id]
		_bombs.erase(id)
		_bomb_at.erase(bomb.cell)
		exploded.append(id)
		var owner_runner: BlastRunner = _runners.get(bomb.owner)
		if owner_runner:
			owner_runner.bombs_down = maxi(owner_runner.bombs_down - 1, 0)
		for cell in blast_cells(bomb.cell, bomb.range):
			if not flame_cells.has(cell):
				flame_cells[cell] = bomb.owner
			if grid.cell_at(cell) == BlastGrid.Cell.CRATE:
				crates[cell] = true
			elif _bomb_at.has(cell):
				queue.append(_bomb_at[cell])
	for cell: Vector2i in flame_cells:
		if not crates.has(cell):
			_flames[cell] = { "time": FLAME_TIME, "owner": flame_cells[cell] }
	# Bonus déjà au sol : brûlés. Caisses : peuvent libérer un bonus.
	var burnt := PackedInt32Array()
	for cell: Vector2i in flame_cells:
		if _bonuses.has(cell) and not crates.has(cell):
			burnt.append(BlastGrid.index_of(cell))
	var drops := PackedInt32Array()
	var drop_kinds := PackedInt32Array()
	for cell: Vector2i in crates:
		if _rng.randf() < BONUS_CHANCE:
			drops.append(BlastGrid.index_of(cell))
			drop_kinds.append(_rng.rand_weighted(PackedFloat32Array(BONUS_WEIGHTS)))
	var flame_indices := PackedInt32Array()
	for cell: Vector2i in flame_cells:
		if not crates.has(cell):
			flame_indices.append(BlastGrid.index_of(cell))
	var crate_indices := PackedInt32Array()
	for cell: Vector2i in crates:
		crate_indices.append(BlastGrid.index_of(cell))
	_rpc_explode.rpc(exploded, flame_indices, crate_indices, burnt, drops, drop_kinds)


func _server_tick_flames(delta: float) -> void:
	for cell: Vector2i in _flames.keys():
		_flames[cell].time -= delta
		if _flames[cell].time <= 0.0:
			_flames.erase(cell)
	for runner: BlastRunner in _runners.values():
		if runner.is_out:
			continue
		var flame: Dictionary = _flames.get(runner.cell(), {})
		if not flame.is_empty():
			_server_eliminate(runner, flame.owner)


func _server_collect_bonuses() -> void:
	for runner: BlastRunner in _runners.values():
		if runner.is_out:
			continue
		var cell := runner.cell()
		if not _bonuses.has(cell):
			continue
		match _bonuses[cell]:
			BlastProps.Bonus.BOMB:
				runner.bomb_capacity = mini(runner.bomb_capacity + 1, runner.max_bombs)
			BlastProps.Bonus.RANGE:
				runner.blast_range = mini(runner.blast_range + 1, runner.max_range)
			BlastProps.Bonus.SPEED:
				runner.speed_level = mini(runner.speed_level + 1, runner.max_speed_level)
		_rpc_take_bonus.rpc(BlastGrid.index_of(cell), runner.peer_id)


## Mort subite : un anneau annoncé puis muré toutes les [constant RING_INTERVAL] s.
func _server_sudden_death() -> void:
	var ring_count := mini(BlastGrid.WIDTH, BlastGrid.HEIGHT) / 2 + 1
	if _next_ring >= ring_count:
		return
	var close_at := SUDDEN_DEATH_AT + _next_ring * RING_INTERVAL
	if not _ring_warned and elapsed >= close_at - RING_WARNING:
		_ring_warned = true
		_rpc_warn_ring.rpc(_next_ring)
	if elapsed < close_at:
		return
	var ring := _next_ring
	_next_ring += 1
	_ring_warned = false
	for id: int in _bombs.keys():
		if BlastGrid.ring_of(_bombs[id].cell) <= ring:
			var bomb: Dictionary = _bombs[id]
			_bombs.erase(id)
			_bomb_at.erase(bomb.cell)
			var owner_runner: BlastRunner = _runners.get(bomb.owner)
			if owner_runner:
				owner_runner.bombs_down = maxi(owner_runner.bombs_down - 1, 0)
			_rpc_remove_bomb.rpc(id)
	_rpc_close_ring.rpc(ring)
	for runner: BlastRunner in _runners.values():
		if not runner.is_out and BlastGrid.ring_of(runner.cell()) <= ring:
			_server_eliminate(runner, 0)


func _server_eliminate(runner: BlastRunner, by_peer: int) -> void:
	runner.eliminate()
	_rpc_eliminated.rpc(runner.peer_id, by_peer)
	server_make_ghost(runner.peer_id, runner.global_position)


func _alive() -> Array[int]:
	var alive: Array[int] = []
	for peer_id: int in _runners:
		if not _runners[peer_id].is_out:
			alive.append(peer_id)
	return alive


func _server_check_end() -> void:
	if not is_running or _finishing:
		return
	var alive := _alive()
	if alive.size() <= 1 and players.size() > 1:
		_finishing = true
		# Laisse voir l'explosion finale avant de conclure.
		var winner := alive[0] if alive.size() == 1 else DRAW
		get_tree().create_timer(0.8).timeout.connect(server_finish.bind(winner))


# --- Apparition --------------------------------------------------------------------------

func _spawn_runner(data: Dictionary) -> Node:
	var peer_id: int = data.peer_id
	var info := get_player_info(peer_id)
	var runner: BlastRunner = RUNNER_SCENE.instantiate()
	runner.name = "Runner_%d" % peer_id
	runner.configure(peer_id, info, BlastGrid.START_CELLS[int(data.index) % BlastGrid.START_CELLS.size()])
	runner.game = self
	_runners[peer_id] = runner
	runner.tree_exiting.connect(func() -> void: _runners.erase(peer_id))
	if multiplayer.is_server() and info and info.is_bot:
		var brain := BlastBotBrain.new()
		brain.name = "BotBrain"
		brain.setup(runner, self, info.bot_difficulty)
		runner.add_child(brain)
	return runner


func _set_controls_enabled(enabled: bool) -> void:
	for runner: BlastRunner in _runners.values():
		if not runner.is_out:
			runner.controls_enabled = enabled


# --- Événements (tous les pairs) ---------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _rpc_build(seed_value: int, player_count: int) -> void:
	grid.generate(seed_value, player_count)


@rpc("authority", "call_local", "reliable")
func _rpc_bomb(id: int, cell: Vector2i, owner_peer: int) -> void:
	var info := get_player_info(owner_peer)
	var node := BlastProps.make_bomb(info.color if info else Color.WHITE, FUSE_TIME)
	node.position = BlastGrid.cell_to_world(cell)
	_props.add_child(node)
	_bomb_nodes[id] = node
	_place_sound.pitch_scale = randf_range(0.9, 1.1)
	_place_sound.play()


@rpc("authority", "call_local", "reliable")
func _rpc_remove_bomb(id: int) -> void:
	var node: Node3D = _bomb_nodes.get(id)
	_bomb_nodes.erase(id)
	if node:
		node.queue_free()


@rpc("authority", "call_local", "reliable")
func _rpc_explode(bomb_ids: PackedInt32Array, flames: PackedInt32Array, crates: PackedInt32Array,
		burnt: PackedInt32Array, drops: PackedInt32Array, drop_kinds: PackedInt32Array) -> void:
	for id in bomb_ids:
		_rpc_remove_bomb(id)
	for index in flames:
		var flame := BlastProps.make_flame(FLAME_TIME, false)
		flame.position = BlastGrid.cell_to_world(BlastGrid.cell_of(index))
		_props.add_child(flame)
	for index in crates:
		var cell := BlastGrid.cell_of(index)
		grid.break_crate(cell)
		var flame := BlastProps.make_flame(FLAME_TIME * 0.7, true)
		flame.position = BlastGrid.cell_to_world(cell)
		_props.add_child(flame)
	for index in burnt:
		_remove_bonus(BlastGrid.cell_of(index))
	for i in drops.size():
		var cell := BlastGrid.cell_of(drops[i])
		_bonuses[cell] = drop_kinds[i]
		var node := BlastProps.make_bonus(drop_kinds[i] as BlastProps.Bonus)
		node.position = BlastGrid.cell_to_world(cell)
		_props.add_child(node)
		_bonus_nodes[cell] = node
	_boom_sound.pitch_scale = randf_range(0.8, 1.0) - 0.05 * mini(bomb_ids.size() - 1, 3)
	_boom_sound.play()
	Settings.vibrate(0.25, 0.45, 0.15)
	_shake(0.12 + 0.05 * mini(bomb_ids.size(), 4))


@rpc("authority", "call_local", "reliable")
func _rpc_take_bonus(index: int, peer_id: int) -> void:
	var cell := BlastGrid.cell_of(index)
	var kind: int = _bonuses.get(cell, 0)
	_remove_bonus(cell)
	if peer_id == multiplayer.get_unique_id():
		_bonus_sound.play()
		_show_feed(tr([&"BLAST_BONUS_BOMB", &"BLAST_BONUS_RANGE", &"BLAST_BONUS_SPEED"][kind]), BlastProps.BONUS_COLORS[kind].lightened(0.3))
	_pulse_card(peer_id)


@rpc("authority", "call_local", "reliable")
func _rpc_warn_ring(ring: int) -> void:
	for y in BlastGrid.HEIGHT:
		for x in BlastGrid.WIDTH:
			var cell := Vector2i(x, y)
			if BlastGrid.ring_of(cell) == ring and grid.cell_at(cell) != BlastGrid.Cell.WALL:
				grid.set_warning(cell, true)
	if not _sudden_death:
		_sudden_death = true
		_show_feed(tr(&"BLAST_SUDDEN_DEATH"), Color(1.0, 0.5, 0.45))
	_alert_sound.play()


@rpc("authority", "call_local", "reliable")
func _rpc_close_ring(ring: int) -> void:
	for y in BlastGrid.HEIGHT:
		for x in BlastGrid.WIDTH:
			var cell := Vector2i(x, y)
			if BlastGrid.ring_of(cell) == ring and grid.cell_at(cell) != BlastGrid.Cell.WALL:
				grid.set_warning(cell, false)
				grid.drop_wall(cell)
				_remove_bonus(cell)
	_shake(0.25)
	_boom_sound.pitch_scale = 0.6
	_boom_sound.play()


@rpc("authority", "call_local", "reliable")
func _rpc_eliminated(peer_id: int, by_peer: int) -> void:
	var local_id := Network.local_peer_id()
	if by_peer == local_id and peer_id != local_id and Achievements.bump_round(&"bomb_kills") >= Achievements.BOMBER_KILLS:
		Achievements.unlock(Achievements.BOMBER)
	var info := get_player_info(peer_id)
	var victim := info.display_name if info else "?"
	var text: String
	if by_peer == 0:
		text = tr(&"BLAST_CRUSHED") % victim
	elif by_peer == peer_id:
		text = tr(&"BLAST_SELF_OUT") % victim
	else:
		var killer := get_player_info(by_peer)
		text = tr(&"BLAST_OUT") % [victim, killer.display_name if killer else "?"]
	_show_feed(text, Color(1.0, 0.6, 0.5))
	_out_sound.play()
	if peer_id == multiplayer.get_unique_id():
		Settings.vibrate(0.9, 0.9, 0.4)


# --- Visuels -----------------------------------------------------------------------------

func _remove_bonus(cell: Vector2i) -> void:
	_bonuses.erase(cell)
	var node: Node3D = _bonus_nodes.get(cell)
	_bonus_nodes.erase(cell)
	if node:
		var tween := node.create_tween()
		tween.tween_property(node, ^"scale", Vector3.ONE * 1.5, 0.08)
		tween.tween_property(node, ^"scale", Vector3.ZERO, 0.12)
		tween.tween_callback(node.queue_free)




func _shake(strength: float) -> void:
	if _camera_origin == Vector3.ZERO:
		_camera_origin = _camera.position
	if _shake_tween and _shake_tween.is_valid():
		_shake_tween.kill()
	_shake_tween = create_tween()
	for i in 5:
		var offset := Vector3(randf_range(-1, 1), randf_range(-1, 1), 0.0) * strength * (1.0 - i / 5.0)
		_shake_tween.tween_property(_camera, ^"position", _camera_origin + offset, 0.035)
	_shake_tween.tween_property(_camera, ^"position", _camera_origin, 0.05)


func _update_timer() -> void:
	var left := SUDDEN_DEATH_AT - elapsed
	if left > 0.0:
		_timer_label.text = str(ceili(left))
		_timer_caption.text = tr(&"BLAST_TIMER_CAPTION")
	else:
		_timer_label.text = "!"
		_timer_caption.text = tr(&"BLAST_SUDDEN_DEATH_SHORT")


func _show_feed(text: String, color: Color) -> void:
	_feed_label.text = text
	_feed_label.modulate = color
	_feed_label.pivot_offset = _feed_label.size * 0.5
	_feed_label.scale = Vector2(1.3, 1.3)
	create_tween().tween_property(_feed_label, ^"scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)


func _style_timer_card() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.1, 0.1, 0.18, 0.88)
	box.border_color = Color(1.0, 0.55, 0.2)
	box.set_border_width_all(4)
	box.set_corner_radius_all(22)
	box.set_content_margin_all(8)
	box.content_margin_left = 24
	box.content_margin_right = 24
	box.shadow_color = Color(0, 0, 0, 0.3)
	box.shadow_size = 6
	_timer_card.add_theme_stylebox_override(&"panel", box)


func _build_cards() -> void:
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
		card.custom_minimum_size = Vector2(190, 0)
		card.resized.connect(func() -> void: card.pivot_offset = card.size * 0.5)
		var column := VBoxContainer.new()
		column.alignment = BoxContainer.ALIGNMENT_CENTER
		column.add_theme_constant_override(&"separation", 2)
		card.add_child(column)
		var name_label := Label.new()
		name_label.text = info.display_name
		name_label.theme_type_variation = &"HeaderSmall"
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		name_label.add_theme_color_override(&"font_color", info.color.lightened(0.3))
		column.add_child(name_label)
		var stats := HBoxContainer.new()
		stats.alignment = BoxContainer.ALIGNMENT_CENTER
		stats.add_theme_constant_override(&"separation", 6)
		column.add_child(stats)
		var stat_labels: Array[Label] = []
		for kind in 3:
			var chip := Label.new()
			chip.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			chip.add_theme_font_size_override(&"font_size", 20)
			chip.add_theme_constant_override(&"outline_size", 5)
			var chip_box := StyleBoxFlat.new()
			chip_box.bg_color = BlastProps.BONUS_COLORS[kind].darkened(0.15)
			chip_box.set_corner_radius_all(999)
			chip_box.content_margin_left = 10
			chip_box.content_margin_right = 10
			chip_box.content_margin_top = 1
			chip_box.content_margin_bottom = 2
			chip.add_theme_stylebox_override(&"normal", chip_box)
			stats.add_child(chip)
			stat_labels.append(chip)
		_cards_row.add_child(card)
		_cards[info.peer_id] = { "card": card, "stats": stat_labels, "box": box }


func _refresh_cards() -> void:
	var prefixes := [tr(&"BLAST_STAT_BOMBS"), tr(&"BLAST_STAT_RANGE"), tr(&"BLAST_STAT_SPEED")]
	for peer_id: int in _cards:
		var entry: Dictionary = _cards[peer_id]
		var runner: BlastRunner = _runners.get(peer_id)
		if runner == null or not is_instance_valid(runner):
			continue
		var values := [runner.bomb_capacity, runner.blast_range, runner.speed_level + 1]
		var labels: Array[Label] = entry.stats
		for i in 3:
			labels[i].text = "%s %d" % [prefixes[i], values[i]]
		(entry.card as Control).modulate = Color(1, 1, 1, 0.4) if runner.is_out else Color.WHITE


func _pulse_card(peer_id: int) -> void:
	var entry: Dictionary = _cards.get(peer_id, {})
	if entry.is_empty():
		return
	var card: PanelContainer = entry.card
	var tween := create_tween()
	tween.tween_property(card, ^"scale", Vector2(1.12, 1.12), 0.1)
	tween.tween_property(card, ^"scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK)


# --- Fantômes farceurs ---------------------------------------------------------------------

func ghosts_enabled() -> bool:
	return true


func ghost_bounds() -> Rect2:
	var corner := BlastGrid.cell_to_world(Vector2i.ZERO)
	return Rect2(corner.x, corner.z, -corner.x * 2.0, -corner.z * 2.0)


func ghost_blast_radius() -> float:
	return BlastGrid.TILE * 1.6


func ghost_targets() -> Array[Vector3]:
	var targets: Array[Vector3] = []
	for runner: BlastRunner in _runners.values():
		if not runner.is_out:
			targets.append(runner.global_position)
	return targets


## Souffle : étourdit les coureurs proches et attise la mèche des bombes voisines.
func _server_ghost_blast(_ghost_peer_id: int, at: Vector3) -> void:
	var radius := ghost_blast_radius()
	for runner: BlastRunner in _runners.values():
		var flat := Vector2(runner.global_position.x - at.x, runner.global_position.z - at.z)
		if not runner.is_out and flat.length() <= radius:
			runner.stun_left = GHOST_STUN
	for id: int in _bombs:
		var spot := BlastGrid.cell_to_world(_bombs[id].cell)
		if Vector2(spot.x - at.x, spot.z - at.z).length() <= radius:
			_bombs[id].time = minf(_bombs[id].time, GHOST_FUSE)
