class_name MarbleArena
extends Node3D
## Arène polygonale du mini-jeu « Gardiens des billes ».
##
## Un côté par joueur (au moins 4 côtés : à 2 ou 3 joueurs, les côtés libres sont des murs).
## Chaque côté i est décrit dans le plan XZ par :
##   - sa normale sortante  n_i = (sin φ, 0, cos φ), avec φ = i · 2π / N ;
##   - sa tangente « droite » r_i = (cos φ, 0, -sin φ) : la droite de l'écran pour un
##     joueur placé derrière ce côté et regardant le centre ;
##   - son apothème A (distance centre → côté).
## La géométrie est calculée à l'identique sur tous les pairs : seule la simulation des
## billes (serveur) s'en sert pour la physique, les clients pour l'affichage.

const WALL_HEIGHT: float = 0.9
const WALL_THICKNESS: float = 0.5
## Part de la longueur d'un côté occupée par le but.
const GOAL_RATIO: float = 0.62
## Distance entre la ligne de but et l'axe de la palette.
const PADDLE_INSET: float = 0.8
const GOAL_DEPTH: float = 1.6

const COLUMN_SCENE: PackedScene = preload("res://assets/models/mini_arena/column.glb")
const FLOOR_SHADER: Shader = preload("res://src/minigames/marble_guard/environment/floor.gdshader")

var side_count: int = 4
var apothem: float = 10.0
var side_length: float = 20.0
var goal_half_width: float = 6.8

var _owners: PackedInt64Array = []
var _open: Array[bool] = []
var _goal_walls: Array[Node3D] = []
var _goal_strips: Array[MeshInstance3D] = []
var _lives_labels: Array[Label3D] = []

var _wall_material := StandardMaterial3D.new()


## Construit la géométrie et les visuels pour [param player_count] joueurs.
func build(player_count: int) -> void:
	side_count = maxi(4, player_count)
	apothem = 8.0 + side_count * 0.5
	side_length = 2.0 * apothem * tan(PI / side_count)
	goal_half_width = side_length * GOAL_RATIO * 0.5
	_owners.resize(side_count)
	_owners.fill(0)
	_open.resize(side_count)
	_open.fill(false)
	_wall_material.albedo_color = Color(0.88, 0.9, 0.98)
	_wall_material.roughness = 0.4
	_build_floor()
	for i in side_count:
		_build_side(i)


## Côté attribué au joueur d'indice [param player_index] (répartis équitablement).
func side_for_player(player_index: int, player_count: int) -> int:
	return int(floor(float(player_index) * side_count / maxf(player_count, 1)))


func side_normal(side: int) -> Vector3:
	var phi := TAU * side / side_count
	return Vector3(sin(phi), 0.0, cos(phi))


func side_right(side: int) -> Vector3:
	var phi := TAU * side / side_count
	return Vector3(cos(phi), 0.0, -sin(phi))


## Repère d'un côté : X = droite, Y = haut, Z = normale sortante, origine au milieu du côté.
func side_transform(side: int) -> Transform3D:
	var n := side_normal(side)
	return Transform3D(Basis(side_right(side), Vector3.UP, n), n * apothem)


## Position de la palette du côté [param side] pour un décalage latéral donné.
func paddle_position(side: int, offset: float, lunge: float = 0.0) -> Vector3:
	return side_normal(side) * (apothem - PADDLE_INSET - lunge) + side_right(side) * offset


func is_goal_open(side: int) -> bool:
	return _open[side]


func side_owner(side: int) -> int:
	return _owners[side]


func side_of_peer(peer_id: int) -> int:
	return _owners.find(peer_id)


## Ouvre le but du côté [param side] pour le joueur [param peer_id].
func assign_side(side: int, peer_id: int, color: Color, display_name: String, lives: int) -> void:
	_owners[side] = peer_id
	_open[side] = true
	_goal_walls[side].position.y = -WALL_HEIGHT - 0.2
	_goal_walls[side].visible = false
	var strip_material := StandardMaterial3D.new()
	strip_material.albedo_color = color.darkened(0.2)
	strip_material.emission_enabled = true
	strip_material.emission = color
	strip_material.emission_energy_multiplier = 1.2
	_goal_strips[side].material_override = strip_material
	_goal_strips[side].visible = true
	var label := _lives_labels[side]
	label.modulate = color.lightened(0.3)
	label.set_meta(&"player_name", display_name)
	label.visible = true
	set_lives(side, lives)


func set_lives(side: int, lives: int) -> void:
	var label := _lives_labels[side]
	label.text = "%s\n%d" % [label.get_meta(&"player_name", ""), lives]


## Ferme le but (joueur éliminé) : un mur sort du sol.
func close_goal(side: int) -> void:
	_open[side] = false
	var wall := _goal_walls[side]
	wall.visible = true
	var tween := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(wall, ^"position:y", 0.0, 0.6)
	_lives_labels[side].modulate.a = 0.35


# --- Construction des visuels ------------------------------------------------------------

func _build_floor() -> void:
	var circumradius := apothem / cos(PI / side_count)
	var vertices := PackedVector3Array()
	for i in side_count:
		# Les sommets sont entre deux côtés : φ_i ± π/N.
		var a := TAU * i / side_count + PI / side_count
		var b := TAU * (i + 1) / side_count + PI / side_count
		vertices.append(Vector3.ZERO)
		vertices.append(Vector3(sin(b), 0.0, cos(b)) * circumradius)
		vertices.append(Vector3(sin(a), 0.0, cos(a)) * circumradius)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	normals.fill(Vector3.UP)
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := ShaderMaterial.new()
	material.shader = FLOOR_SHADER
	material.set_shader_parameter(&"arena_radius", apothem)
	mesh.surface_set_material(0, material)
	var floor_instance := MeshInstance3D.new()
	floor_instance.name = "Floor"
	floor_instance.mesh = mesh
	add_child(floor_instance)
	# Socle sous le sol, pour donner de l'épaisseur à l'arène.
	var base := MeshInstance3D.new()
	var base_mesh := CylinderMesh.new()
	base_mesh.top_radius = circumradius + 0.6
	base_mesh.bottom_radius = circumradius * 0.8
	base_mesh.height = 2.0
	base_mesh.radial_segments = side_count
	base_mesh.rings = 1
	base_mesh.material = _wall_material
	base.mesh = base_mesh
	base.position.y = -1.02
	# Aligne les faces du cylindre sur les côtés de l'arène.
	base.rotation.y = PI / side_count + PI * 0.5
	add_child(base)


func _build_side(side: int) -> void:
	var root := Node3D.new()
	root.name = "Side%d" % side
	root.transform = side_transform(side)
	add_child(root)

	# Murs de part et d'autre du but (jusqu'aux coins).
	var half := side_length * 0.5
	var wall_length := half - goal_half_width + WALL_THICKNESS
	for sign_x: float in [-1.0, 1.0]:
		var wall := _make_box(Vector3(wall_length, WALL_HEIGHT, WALL_THICKNESS), _wall_material)
		wall.position = Vector3(sign_x * (goal_half_width + wall_length * 0.5), WALL_HEIGHT * 0.5, WALL_THICKNESS * 0.5)
		root.add_child(wall)
		# Poteau de but.
		var post := _make_box(Vector3(0.35, WALL_HEIGHT + 0.5, 0.35), _wall_material)
		post.position = Vector3(sign_x * goal_half_width, (WALL_HEIGHT + 0.5) * 0.5, 0.0)
		root.add_child(post)

	# Colonne décorative à un des coins (chaque coin est partagé entre deux côtés).
	var column := COLUMN_SCENE.instantiate() as Node3D
	column.scale = Vector3.ONE * 1.6
	column.position = Vector3(half, -0.05, 0.0)
	root.add_child(column)

	# Mur qui bouche le but (visible si personne ne garde ce côté).
	var goal_wall_holder := Node3D.new()
	var goal_wall := _make_box(Vector3(goal_half_width * 2.0, WALL_HEIGHT, WALL_THICKNESS), _wall_material)
	goal_wall.position = Vector3(0.0, WALL_HEIGHT * 0.5, WALL_THICKNESS * 0.5)
	goal_wall_holder.add_child(goal_wall)
	root.add_child(goal_wall_holder)
	_goal_walls.append(goal_wall_holder)

	# Fond du but, éclairé à la couleur du joueur.
	var strip := _make_box(Vector3(goal_half_width * 2.0, 0.1, GOAL_DEPTH), null)
	strip.position = Vector3(0.0, -0.08, GOAL_DEPTH * 0.5)
	strip.visible = false
	root.add_child(strip)
	_goal_strips.append(strip)

	var label := Label3D.new()
	label.position = Vector3(0.0, 1.6, GOAL_DEPTH + 0.8)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = 0.016
	label.font_size = 48
	label.outline_size = 14
	label.no_depth_test = true
	label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	label.visible = false
	root.add_child(label)
	_lives_labels.append(label)


func _make_box(size: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	if material:
		mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	return instance
