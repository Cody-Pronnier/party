class_name GolfCourse
extends Node3D
## Parcours du « Golf des nuages », construit en code à l'identique sur tous les pairs.
##
## Des dalles de green (rectangles) flottent dans le vide ; certaines bordures ont une bande
## (on peut y rebondir), les autres donnent sur le vide. Un bras tournant balaie le pont étroit
## du milieu ; un détour plus large, plus long, passe par le bas. Le trou est au bout.
## Repère : x vers la droite de l'écran, z vers le bas de l'écran, sol à y = 0.

const GRASS_SHADER: Shader = preload("res://src/minigames/slot_race/environment/mowed_grass.gdshader")

## Dalles de green : Rect2(x, z, largeur, profondeur).
const FLOORS: Array[Rect2] = [
	Rect2(-20.0, -4.5, 9.0, 9.0), # Départ.
	Rect2(-11.0, -6.0, 12.0, 13.0), # Premier green.
	Rect2(1.0, -1.4, 7.5, 2.8), # Pont étroit (bras tournant).
	Rect2(1.0, 4.0, 8.5, 3.0), # Détour.
	Rect2(8.5, -6.5, 11.5, 13.5), # Green du trou.
]
## Bandes : Vector4(x début, z début, x fin, z fin).
const WALLS: Array[Vector4] = [
	Vector4(-20.0, -4.5, -20.0, 4.5),
	Vector4(-20.0, -4.5, -14.0, -4.5),
	Vector4(-20.0, 4.5, -14.0, 4.5),
	Vector4(-11.0, -6.0, -3.0, -6.0),
	Vector4(-6.0, 7.0, 1.0, 7.0),
	Vector4(1.0, 7.0, 9.5, 7.0),
	Vector4(20.0, -6.5, 20.0, 7.0),
	Vector4(13.0, -6.5, 20.0, -6.5),
	Vector4(14.0, 7.0, 20.0, 7.0),
]
## Petits plots (rebonds) : Rect2.
const BLOCKS: Array[Rect2] = [
	Rect2(-6.5, -2.6, 1.2, 1.2),
	Rect2(-4.0, 2.2, 1.2, 1.2),
	Rect2(12.5, 1.6, 1.0, 2.2),
	Rect2(15.8, -4.2, 2.2, 1.0),
]
const CUP := Vector3(16.5, 0.0, -1.0)
const CUP_RADIUS: float = 0.58
const TEE_X: float = -16.0
## Balai tournant : pivote sur un pylône au nord du pont et ne le traverse qu'une partie du tour.
const SPINNER_AT := Vector3(4.75, 0.0, -3.4)
const SPINNER_LENGTH: float = 5.4
## Négatif : quand il traverse le pont, il repousse vers le départ.
const SPINNER_SPEED: float = -1.1
## Chemin des IA vers le trou (par le pont).
const ROUTE: Array[Vector3] = [
	Vector3(-15.0, 0.0, 0.0), Vector3(-1.5, 0.0, 0.0), Vector3(9.5, 0.0, 0.0), CUP,
]

const SLAB_THICKNESS: float = 0.6
const WALL_HEIGHT: float = 0.45
const WALL_COLOR := Color(0.95, 0.93, 0.88)
const WALL_TRIM := Color(0.9, 0.3, 0.35)
const SOIL := Color(0.52, 0.36, 0.25)

var _spinner: AnimatableBody3D


func build() -> void:
	var grass := ShaderMaterial.new()
	grass.shader = GRASS_SHADER
	grass.set_shader_parameter(&"light_green", Color(0.4, 0.74, 0.27))
	grass.set_shader_parameter(&"dark_green", Color(0.32, 0.62, 0.22))
	grass.set_shader_parameter(&"stripe", 1.0)
	var soil := _material(SOIL)
	var body := StaticBody3D.new()
	body.name = "CourseBody"
	body.physics_material_override = _bouncy(0.3, 0.6)
	add_child(body)
	for rect in FLOORS:
		var center := Vector3(rect.get_center().x, -SLAB_THICKNESS * 0.5, rect.get_center().y)
		var size := Vector3(rect.size.x, SLAB_THICKNESS, rect.size.y)
		_add_box(body, center, size)
		var top := _mesh_box(size, center, grass)
		top.name = "Green"
		_mesh_box(Vector3(rect.size.x - 0.1, 0.4, rect.size.y - 0.1), center + Vector3.DOWN * 0.48, soil)
	var walls := StaticBody3D.new()
	walls.name = "Walls"
	walls.physics_material_override = _bouncy(0.75, 0.0)
	add_child(walls)
	for wall in WALLS:
		var a := Vector3(wall.x, 0.0, wall.y)
		var b := Vector3(wall.z, 0.0, wall.w)
		var length := a.distance_to(b) + 0.3
		var basis := Basis(Vector3.UP, atan2(b.z - a.z, b.x - a.x) * -1.0)
		var center := (a + b) * 0.5 + Vector3.UP * WALL_HEIGHT * 0.5
		_add_box(walls, center, Vector3(length, WALL_HEIGHT, 0.3), basis)
		_mesh_box(Vector3(length, WALL_HEIGHT, 0.3), center, _material(WALL_COLOR)).basis = basis
		_mesh_box(Vector3(length + 0.02, 0.08, 0.32), center + Vector3.UP * WALL_HEIGHT * 0.5, _material(WALL_TRIM)).basis = basis
	for block in BLOCKS:
		var center := Vector3(block.get_center().x, 0.35, block.get_center().y)
		var size := Vector3(block.size.x, 0.7, block.size.y)
		_add_box(walls, center, size)
		_mesh_box(size, center, _material(Color(0.95, 0.75, 0.3)))
		_mesh_box(size + Vector3(0.04, -0.55, 0.04), center + Vector3.UP * 0.3, _material(WALL_TRIM))
	_build_cup()
	_build_spinner()


## Position du bras tournant à l'instant [param time] (même calcul partout).
func update_spinner(time: float) -> void:
	if _spinner:
		_spinner.rotation.y = time * SPINNER_SPEED


## Vrai si le balai barre le pont à l'instant [param time].
static func spinner_over_bridge(time: float) -> bool:
	# Le bras suit l'axe local +x : direction (cos a, 0, -sin a) avec a = time * vitesse.
	return -sin(time * SPINNER_SPEED) * SPINNER_LENGTH > -SPINNER_AT.z - 1.6


## Vrai si (x, z) est au-dessus d'une dalle de green, avec au moins [param margin] de green
## tout autour (les dalles qui se touchent comptent comme une seule surface).
static func is_on_course(at: Vector3, margin: float = 0.0) -> bool:
	if not _on_floor(at.x, at.z):
		return false
	if margin <= 0.0:
		return true
	for i in 8:
		var angle := i * TAU / 8.0
		if not _on_floor(at.x + cos(angle) * margin, at.z + sin(angle) * margin):
			return false
	return true


static func _on_floor(x: float, z: float) -> bool:
	for rect in FLOORS:
		if x >= rect.position.x and x <= rect.end.x and z >= rect.position.y and z <= rect.end.y:
			return true
	return false


## Position de départ de la balle n° [param slot] (deux colonnes sur l'aire de départ).
static func tee_position(slot: int, count: int) -> Vector3:
	var per_column := ceili(count / 2.0)
	var column := slot / per_column
	var row := slot % per_column
	var z := (row - (per_column - 1) * 0.5) * 1.9
	return Vector3(TEE_X - column * 2.6, 0.0, z)


func _build_cup() -> void:
	var hole := CylinderMesh.new()
	hole.top_radius = CUP_RADIUS
	hole.bottom_radius = CUP_RADIUS
	hole.height = 0.02
	hole.material = _material(Color(0.05, 0.05, 0.06))
	_instance(hole, CUP + Vector3.UP * 0.005)
	var rim := TorusMesh.new()
	rim.inner_radius = CUP_RADIUS
	rim.outer_radius = CUP_RADIUS + 0.08
	rim.material = _material(Color(0.95, 0.95, 0.95))
	_instance(rim, CUP + Vector3.UP * 0.01).scale = Vector3(1.0, 0.2, 1.0)
	# Drapeau planté à côté du trou (pas de collision : purement visuel).
	var pole := CylinderMesh.new()
	pole.top_radius = 0.04
	pole.bottom_radius = 0.04
	pole.height = 3.2
	pole.material = _material(Color(0.95, 0.95, 0.95))
	var flag_root := Node3D.new()
	flag_root.name = "Flag"
	flag_root.position = CUP + Vector3(0.6, 0.0, -0.4)
	add_child(flag_root)
	_instance(pole, Vector3.UP * 1.6, flag_root)
	var flag := PrismMesh.new()
	flag.size = Vector3(1.1, 0.75, 0.04)
	flag.left_to_right = 0.0
	flag.material = _material(Color(0.95, 0.25, 0.3), 0.3)
	var cloth := _instance(flag, Vector3(0.58, 2.8, 0.0), flag_root)
	cloth.rotation.z = -PI * 0.5


func _build_spinner() -> void:
	# Pylône (fixe) qui porte le balai, planté dans un rocher sous le niveau du green.
	var pylon := CylinderMesh.new()
	pylon.top_radius = 0.35
	pylon.bottom_radius = 0.5
	pylon.height = 5.0
	pylon.material = _material(Color(0.42, 0.4, 0.45))
	_instance(pylon, SPINNER_AT + Vector3.DOWN * 2.4)
	var rock := SphereMesh.new()
	rock.radius = 1.0
	rock.height = 1.6
	rock.material = _material(SOIL)
	_instance(rock, SPINNER_AT + Vector3.DOWN * 4.8)
	_spinner = AnimatableBody3D.new()
	_spinner.name = "Spinner"
	_spinner.sync_to_physics = true
	_spinner.position = SPINNER_AT
	_spinner.physics_material_override = _bouncy(0.8, 0.0)
	add_child(_spinner)
	# Le bras part du pivot vers l'axe local +x.
	var size := Vector3(SPINNER_LENGTH, 0.5, 0.35)
	var arm_center := Vector3(SPINNER_LENGTH * 0.5, 0.3, 0.0)
	_add_box(_spinner, arm_center, size)
	_mesh_box(size, arm_center, _material(Color(0.3, 0.55, 0.95)), _spinner)
	_mesh_box(Vector3(SPINNER_LENGTH + 0.04, 0.1, 0.38), arm_center + Vector3.UP * 0.28, _material(Color(1.0, 0.85, 0.3)), _spinner)
	var bumper := CylinderMesh.new()
	bumper.top_radius = 0.3
	bumper.bottom_radius = 0.3
	bumper.height = 0.62
	bumper.material = _material(Color(0.95, 0.3, 0.35), 0.4)
	_instance(bumper, Vector3(SPINNER_LENGTH, 0.31, 0.0), _spinner)
	var hub := CylinderMesh.new()
	hub.top_radius = 0.45
	hub.bottom_radius = 0.5
	hub.height = 0.9
	hub.material = _material(Color(1.0, 0.85, 0.3))
	_instance(hub, Vector3.UP * 0.45, _spinner)
func _add_box(body: CollisionObject3D, center: Vector3, size: Vector3, basis: Basis = Basis.IDENTITY) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.transform = Transform3D(basis, center)
	body.add_child(collision)


func _mesh_box(size: Vector3, center: Vector3, material: Material, parent: Node3D = null) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	return _instance(mesh, center, parent)


func _instance(mesh: Mesh, at: Vector3, parent: Node3D = null) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	(parent if parent else self).add_child(instance)
	return instance


func _material(color: Color, emission: float = 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.6
	if emission > 0.0:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = emission
	return material


func _bouncy(bounce: float, friction: float) -> PhysicsMaterial:
	var material := PhysicsMaterial.new()
	material.bounce = bounce
	material.friction = friction
	return material
