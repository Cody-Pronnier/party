class_name BlastGrid
extends Node3D
## Arène de « Labyrinthe explosif » : grille de cases vides, piliers (indestructibles) et caisses.
##
## Générée à partir d'une graine envoyée par l'hôte : la même grille sur tous les pairs.
## Les modifications (caisses détruites, murs de la mort subite) arrivent par RPC du mini-jeu.

enum Cell { EMPTY, WALL, CRATE }

const WIDTH: int = 13
const HEIGHT: int = 11
const TILE: float = 1.2
const CRATE_CHANCE: float = 0.72
const FLOOR_COLORS: Array[Color] = [Color(0.56, 0.82, 0.5), Color(0.5, 0.76, 0.45)]
const PILLAR_COLOR: Color = Color(0.42, 0.4, 0.58)
const CRATE_COLOR: Color = Color(0.86, 0.56, 0.28)
const RIM_COLOR: Color = Color(0.3, 0.27, 0.45)
## Cases de départ (les deux premiers joueurs dans des coins opposés).
const START_CELLS: Array[Vector2i] = [
	Vector2i(0, 0), Vector2i(12, 10), Vector2i(12, 0), Vector2i(0, 10),
	Vector2i(6, 0), Vector2i(6, 10), Vector2i(0, 5), Vector2i(12, 5),
]

var cells: PackedInt32Array = PackedInt32Array()

var _built: bool = false
var _crate_nodes: Dictionary[int, Node3D] = {}
var _floor: MultiMesh
var _wall_mesh: BoxMesh
var _crate_mesh: BoxMesh
var _crate_band_mesh: BoxMesh


func is_built() -> bool:
	return _built


# --- Coordonnées -------------------------------------------------------------------------

static func in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < WIDTH and cell.y < HEIGHT


static func index_of(cell: Vector2i) -> int:
	return cell.y * WIDTH + cell.x


static func cell_of(index: int) -> Vector2i:
	return Vector2i(index % WIDTH, index / WIDTH)


static func cell_to_world(cell: Vector2i) -> Vector3:
	return Vector3((cell.x - (WIDTH - 1) * 0.5) * TILE, 0.0, (cell.y - (HEIGHT - 1) * 0.5) * TILE)


## Position monde → coordonnées de grille continues (centre de case = entiers).
static func world_to_grid(point: Vector3) -> Vector2:
	return Vector2(point.x / TILE + (WIDTH - 1) * 0.5, point.z / TILE + (HEIGHT - 1) * 0.5)


static func grid_to_world(point: Vector2) -> Vector3:
	return Vector3((point.x - (WIDTH - 1) * 0.5) * TILE, 0.0, (point.y - (HEIGHT - 1) * 0.5) * TILE)


static func world_to_cell(point: Vector3) -> Vector2i:
	var grid := world_to_grid(point)
	return Vector2i(roundi(grid.x), roundi(grid.y))


## Anneau (distance au bord) d'une case : 0 = bord extérieur.
static func ring_of(cell: Vector2i) -> int:
	return mini(mini(cell.x, cell.y), mini(WIDTH - 1 - cell.x, HEIGHT - 1 - cell.y))


# --- Données -----------------------------------------------------------------------------

func cell_at(cell: Vector2i) -> Cell:
	return cells[index_of(cell)] as Cell if in_bounds(cell) else Cell.WALL


func is_open(cell: Vector2i) -> bool:
	return cell_at(cell) == Cell.EMPTY


## Construit la grille : piliers un rang sur deux, caisses au hasard sauf autour des départs.
func generate(seed_value: int, player_count: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	cells.resize(WIDTH * HEIGHT)
	var keep_clear: Dictionary[Vector2i, bool] = {}
	for i in mini(player_count, START_CELLS.size()):
		var start := START_CELLS[i]
		for offset: Vector2i in [Vector2i.ZERO, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			keep_clear[start + offset] = true
	for y in HEIGHT:
		for x in WIDTH:
			var cell := Vector2i(x, y)
			var value := Cell.EMPTY
			if x % 2 == 1 and y % 2 == 1:
				value = Cell.WALL
			elif not keep_clear.has(cell) and rng.randf() < CRATE_CHANCE:
				value = Cell.CRATE
			cells[index_of(cell)] = value
	_build_visuals()
	_built = true


func break_crate(cell: Vector2i) -> void:
	if cell_at(cell) != Cell.CRATE:
		return
	cells[index_of(cell)] = Cell.EMPTY
	var node: Node3D = _crate_nodes.get(index_of(cell))
	_crate_nodes.erase(index_of(cell))
	if node:
		var tween := node.create_tween()
		tween.tween_property(node, ^"scale", Vector3(1.25, 0.2, 1.25), 0.12)
		tween.tween_callback(node.queue_free)


## Mort subite : la case devient un pilier qui tombe du ciel.
func drop_wall(cell: Vector2i) -> void:
	if not in_bounds(cell):
		return
	break_crate(cell)
	cells[index_of(cell)] = Cell.WALL
	var wall := _make_wall(cell)
	wall.position.y = 7.0
	add_child(wall)
	wall.create_tween().tween_property(wall, ^"position:y", 0.0, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


## Teinte d'alerte des cases qui vont être murées.
func set_warning(cell: Vector2i, warning: bool) -> void:
	var index := index_of(cell)
	var base := FLOOR_COLORS[(cell.x + cell.y) % 2]
	_floor.set_instance_color(index, Color(1.0, 0.35, 0.3) if warning else base)


# --- Visuels -----------------------------------------------------------------------------

func _build_visuals() -> void:
	for child in get_children():
		child.queue_free()
	_crate_nodes.clear()
	# Sol en damier.
	var floor_material := StandardMaterial3D.new()
	floor_material.vertex_color_use_as_albedo = true
	floor_material.vertex_color_is_srgb = true
	floor_material.roughness = 0.8
	var tile := BoxMesh.new()
	tile.size = Vector3(TILE, 0.2, TILE)
	tile.material = floor_material
	_floor = MultiMesh.new()
	_floor.transform_format = MultiMesh.TRANSFORM_3D
	_floor.use_colors = true
	_floor.mesh = tile
	_floor.instance_count = WIDTH * HEIGHT
	for i in WIDTH * HEIGHT:
		var cell := cell_of(i)
		_floor.set_instance_transform(i, Transform3D(Basis.IDENTITY, cell_to_world(cell) + Vector3(0, -0.1, 0)))
		_floor.set_instance_color(i, FLOOR_COLORS[(cell.x + cell.y) % 2])
	var floor_instance := MultiMeshInstance3D.new()
	floor_instance.multimesh = _floor
	add_child(floor_instance)
	# Rebord autour de l'arène.
	var half := Vector2(WIDTH * TILE * 0.5, HEIGHT * TILE * 0.5)
	for side in [-1.0, 1.0]:
		_add_box(Vector3(TILE, 1.0, HEIGHT * TILE + TILE * 2.0), Vector3(side * (half.x + TILE * 0.5), 0.3, 0), RIM_COLOR)
		_add_box(Vector3(WIDTH * TILE, 1.0, TILE), Vector3(0, 0.3, side * (half.y + TILE * 0.5)), RIM_COLOR)
	_add_box(Vector3(WIDTH * TILE + TILE * 2.0, 0.6, HEIGHT * TILE + TILE * 2.0), Vector3(0, -0.5, 0), RIM_COLOR.darkened(0.3))
	# Piliers et caisses.
	_wall_mesh = BoxMesh.new()
	_wall_mesh.size = Vector3(TILE * 0.96, 1.0, TILE * 0.96)
	_wall_mesh.material = _material(PILLAR_COLOR)
	_crate_mesh = BoxMesh.new()
	_crate_mesh.size = Vector3(TILE * 0.86, 0.86, TILE * 0.86)
	_crate_mesh.material = _material(CRATE_COLOR)
	_crate_band_mesh = BoxMesh.new()
	_crate_band_mesh.size = Vector3(TILE * 0.9, 0.16, TILE * 0.9)
	_crate_band_mesh.material = _material(CRATE_COLOR.darkened(0.35))
	for i in cells.size():
		var cell := cell_of(i)
		match cells[i]:
			Cell.WALL:
				add_child(_make_wall(cell))
			Cell.CRATE:
				var crate := _make_crate(cell)
				add_child(crate)
				_crate_nodes[i] = crate


func _make_wall(cell: Vector2i) -> Node3D:
	var wall := MeshInstance3D.new()
	wall.mesh = _wall_mesh
	var holder := Node3D.new()
	holder.position = cell_to_world(cell)
	wall.position = Vector3(0, 0.5, 0)
	holder.add_child(wall)
	return holder


func _make_crate(cell: Vector2i) -> Node3D:
	var holder := Node3D.new()
	holder.position = cell_to_world(cell)
	var body := MeshInstance3D.new()
	body.mesh = _crate_mesh
	body.position.y = 0.43
	holder.add_child(body)
	for y in [0.15, 0.71]:
		var band := MeshInstance3D.new()
		band.mesh = _crate_band_mesh
		band.position.y = y
		holder.add_child(band)
	return holder


func _add_box(size: Vector3, at: Vector3, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = _material(color)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	add_child(instance)


static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.7
	return material
