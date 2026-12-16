class_name PaintBoard
extends Node3D
## Plateau de « Saute-Peinture » : grille carrée de cases, chacune neutre ou à la couleur d'un joueur.
##
## Les données ([member owners]) sont tenues à jour sur chaque pair par le mini-jeu (le serveur
## décide, les clients appliquent les RPC). Le rendu utilise un seul MultiMesh coloré par case.

const SIZE: int = 11
const TILE: float = 1.3
const TILE_HEIGHT: float = 0.2
const NEUTRAL: int = 0
const NEUTRAL_COLORS: Array[Color] = [Color(0.88, 0.88, 0.92), Color(0.8, 0.81, 0.87)]
## Durée de l'animation « pop » d'une case fraîchement peinte.
const POP_TIME: float = 0.3

## Propriétaire de chaque case (identifiant de pair, [constant NEUTRAL] = personne).
var owners: PackedInt32Array = PackedInt32Array()

var _colors: Dictionary[int, Color] = {}
var _counts: Dictionary[int, int] = {}
var _multimesh: MultiMesh
var _pops: Dictionary[int, float] = {}


func _ready() -> void:
	owners.resize(SIZE * SIZE)
	owners.fill(NEUTRAL)
	_build()


## Couleurs des joueurs (identifiant de pair → couleur).
func set_palette(colors: Dictionary[int, Color]) -> void:
	_colors = colors


# --- Coordonnées -------------------------------------------------------------------------

static func in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < SIZE and cell.y < SIZE


static func index_of(cell: Vector2i) -> int:
	return cell.y * SIZE + cell.x


static func cell_of(index: int) -> Vector2i:
	return Vector2i(index % SIZE, index / SIZE)


static func cell_to_world(cell: Vector2i) -> Vector3:
	var half := (SIZE - 1) * 0.5
	return Vector3((cell.x - half) * TILE, 0.0, (cell.y - half) * TILE)


static func half_extent() -> float:
	return SIZE * TILE * 0.5


# --- Données -----------------------------------------------------------------------------

func owner_at(cell: Vector2i) -> int:
	return owners[index_of(cell)] if in_bounds(cell) else NEUTRAL


func count_for(peer_id: int) -> int:
	return _counts.get(peer_id, 0)


func cells_of(peer_id: int) -> PackedInt32Array:
	var result := PackedInt32Array()
	for i in owners.size():
		if owners[i] == peer_id:
			result.append(i)
	return result


## Change le propriétaire d'une case. Renvoie vrai si elle a changé.
func paint_cell(index: int, peer_id: int, animate: bool = true) -> bool:
	var previous := owners[index]
	if previous == peer_id:
		return false
	if previous != NEUTRAL:
		_counts[previous] = _counts.get(previous, 1) - 1
	if peer_id != NEUTRAL:
		_counts[peer_id] = _counts.get(peer_id, 0) + 1
	owners[index] = peer_id
	_multimesh.set_instance_color(index, _color_for(index))
	if animate:
		_pops[index] = POP_TIME
	return true


# --- Rendu -------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _pops.is_empty():
		return
	for index: int in _pops.keys():
		var left: float = _pops[index] - delta
		var t := 1.0 - clampf(left / POP_TIME, 0.0, 1.0)
		# Petit rebond : la case gonfle puis retombe.
		var bump := sin(t * PI) * (1.0 - t * 0.5)
		_multimesh.set_instance_transform(index, _tile_transform(index, bump))
		if left <= 0.0:
			_pops.erase(index)
		else:
			_pops[index] = left


func _color_for(index: int) -> Color:
	var peer_id := owners[index]
	if peer_id != NEUTRAL and _colors.has(peer_id):
		return _colors[peer_id]
	var cell := cell_of(index)
	return NEUTRAL_COLORS[(cell.x + cell.y) % 2]


func _tile_transform(index: int, bump: float = 0.0) -> Transform3D:
	var origin := cell_to_world(cell_of(index))
	origin.y = -TILE_HEIGHT * 0.5 + bump * 0.18
	var basis := Basis.from_scale(Vector3(1.0 + bump * 0.08, 1.0 + bump * 0.6, 1.0 + bump * 0.08))
	return Transform3D(basis, origin)


func _build() -> void:
	var tile_material := StandardMaterial3D.new()
	tile_material.vertex_color_use_as_albedo = true
	tile_material.vertex_color_is_srgb = true
	tile_material.roughness = 0.55
	var tile_mesh := BoxMesh.new()
	tile_mesh.size = Vector3(TILE - 0.08, TILE_HEIGHT, TILE - 0.08)
	tile_mesh.material = tile_material
	_multimesh = MultiMesh.new()
	_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_multimesh.use_colors = true
	_multimesh.mesh = tile_mesh
	_multimesh.instance_count = SIZE * SIZE
	for i in SIZE * SIZE:
		_multimesh.set_instance_transform(i, _tile_transform(i))
		_multimesh.set_instance_color(i, _color_for(i))
	var tiles := MultiMeshInstance3D.new()
	tiles.name = "Tiles"
	tiles.multimesh = _multimesh
	add_child(tiles)
	# Socle sombre sous les cases (on voit les joints) et rebord coloré.
	var extent := half_extent()
	_add_box("Base", Vector3(extent * 2.0 + 0.1, 0.5, extent * 2.0 + 0.1), Vector3(0, -0.45, 0), Color(0.18, 0.17, 0.25))
	var rim_color := Color(0.98, 0.78, 0.25)
	for side in [-1.0, 1.0]:
		_add_box("RimX", Vector3(0.45, 0.6, extent * 2.0 + 0.9), Vector3(side * (extent + 0.22), -0.2, 0), rim_color)
		_add_box("RimZ", Vector3(extent * 2.0, 0.6, 0.45), Vector3(0, -0.2, side * (extent + 0.22)), rim_color)
	# Pots de peinture décoratifs aux quatre coins.
	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		_add_deco_bucket(Vector3(corner.x * (extent + 1.4), -0.4, corner.y * (extent + 1.4)))


func _add_box(node_name: String, size: Vector3, at: Vector3, color: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.6
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.position = at
	add_child(instance)


func _add_deco_bucket(at: Vector3) -> void:
	var body := CylinderMesh.new()
	body.top_radius = 0.75
	body.bottom_radius = 0.6
	body.height = 1.2
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.75, 0.78, 0.85)
	material.metallic = 0.4
	material.roughness = 0.35
	body.material = material
	var bucket := MeshInstance3D.new()
	bucket.mesh = body
	bucket.position = at + Vector3(0, 0.6, 0)
	add_child(bucket)
	var paint := CylinderMesh.new()
	paint.top_radius = 0.68
	paint.bottom_radius = 0.68
	paint.height = 0.05
	var paint_material := StandardMaterial3D.new()
	paint_material.albedo_color = Color.from_hsv(randf(), 0.7, 0.95)
	paint_material.roughness = 0.2
	paint.material = paint_material
	var surface := MeshInstance3D.new()
	surface.mesh = paint
	surface.position = Vector3(0, 0.52, 0)
	bucket.add_child(surface)
