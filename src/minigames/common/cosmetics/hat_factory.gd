class_name HatFactory
extends RefCounted
## Construit les chapeaux de la garde-robe en code (formes simples colorées, aucun modèle).
##
## Repère du chapeau : l'os « head » des héros KayKit, en unités du modèle (avant la mise
## à l'échelle de [CharacterModel]). [constant TOP] est le sommet du crâne, [constant RADIUS]
## le rayon de la tête ; le visage regarde vers -z.

const TOP: float = 0.98
const RADIUS: float = 0.56
const GOLD := Color(1.0, 0.78, 0.22)
const WHITE := Color(0.97, 0.97, 0.95)
const INK := Color(0.12, 0.1, 0.16)


## Chapeau [param hat] ([enum Cosmetics.Hat]) à la couleur [param color], ou null (aucun).
static func build(hat: int, color: Color) -> Node3D:
	if hat <= Cosmetics.Hat.NONE or hat >= Cosmetics.count(Cosmetics.Kind.HAT):
		return null
	var root := Node3D.new()
	root.name = "Hat"
	root.position.y = TOP
	match hat:
		Cosmetics.Hat.PARTY:
			_party(root, color)
		Cosmetics.Hat.BEANIE:
			_beanie(root, color)
		Cosmetics.Hat.TOP_HAT:
			_top_hat(root)
		Cosmetics.Hat.CROWN:
			_crown(root)
		Cosmetics.Hat.PROPELLER:
			_propeller(root, color)
		Cosmetics.Hat.VIKING:
			_viking(root)
		Cosmetics.Hat.HALO:
			_halo(root)
		Cosmetics.Hat.CHEF:
			_chef(root)
		Cosmetics.Hat.SAILOR:
			_sailor(root)
		Cosmetics.Hat.FLOWER:
			_flower(root, color)
		Cosmetics.Hat.JESTER:
			_jester(root, color)
		Cosmetics.Hat.VISOR:
			_visor(root, color)
	return root


# --- Modèles -------------------------------------------------------------------------------

static func _party(root: Node3D, color: Color) -> void:
	var tilt := Node3D.new()
	tilt.rotation = Vector3(-0.12, 0.0, 0.22)
	tilt.position = Vector3(0.08, -0.06, 0.0)
	root.add_child(tilt)
	_cylinder(tilt, 0.0, 0.3, 0.72, Vector3(0.0, 0.36, 0.0), _material(color, 0.5))
	# Rayures blanches.
	for i in 2:
		var height := 0.16 + i * 0.22
		var radius := 0.3 * (1.0 - height / 0.72)
		_cylinder(tilt, radius * 0.96 + 0.012, radius + 0.015, 0.06, Vector3(0.0, height, 0.0), _material(WHITE, 0.5))
	_sphere(tilt, 0.09, Vector3(0.0, 0.74, 0.0), Vector3.ONE, _material(GOLD, 0.4))


static func _beanie(root: Node3D, color: Color) -> void:
	_sphere(root, RADIUS * 1.06, Vector3(0.0, -0.2, 0.0), Vector3(1.0, 0.72, 1.0), _material(color, 0.9))
	_torus(root, RADIUS * 0.94, RADIUS * 1.12, Vector3(0.0, -0.22, 0.0), Vector3(1.0, 1.4, 1.0), _material(color.darkened(0.25), 0.9))
	_sphere(root, 0.14, Vector3(0.0, 0.25, 0.0), Vector3.ONE, _material(WHITE, 1.0))


static func _top_hat(root: Node3D) -> void:
	var felt := _material(Color(0.13, 0.12, 0.17), 0.6)
	_cylinder(root, RADIUS * 1.05, RADIUS * 1.05, 0.05, Vector3(0.0, -0.06, 0.0), felt)
	_cylinder(root, 0.36, 0.33, 0.62, Vector3(0.0, 0.26, 0.0), felt)
	_cylinder(root, 0.345, 0.355, 0.1, Vector3(0.0, 0.03, 0.0), _material(Color(0.85, 0.15, 0.2), 0.5))


static func _crown(root: Node3D) -> void:
	var gold := _material(GOLD, 0.25, 0.9)
	_cylinder(root, 0.4, 0.38, 0.2, Vector3(0.0, 0.0, 0.0), gold)
	for i in 6:
		var angle := i * TAU / 6.0
		var at := Vector3(cos(angle) * 0.38, 0.2, sin(angle) * 0.38)
		_cylinder(root, 0.0, 0.09, 0.22, at, gold)
		_sphere(root, 0.04, at + Vector3.UP * 0.13, Vector3.ONE, gold)
	var gems: Array[Color] = [Color(0.9, 0.15, 0.25), Color(0.2, 0.5, 1.0), Color(0.2, 0.8, 0.4)]
	for i in 6:
		var angle := (i + 0.5) * TAU / 6.0
		_sphere(root, 0.05, Vector3(cos(angle) * 0.4, 0.0, sin(angle) * 0.4), Vector3(1.0, 1.0, 0.6), _material(gems[i % 3], 0.15))


static func _propeller(root: Node3D, color: Color) -> void:
	# Casquette à quartiers bicolores.
	for i in 4:
		var wedge := _sphere(root, RADIUS * 1.04, Vector3(0.0, -0.22, 0.0), Vector3(1.0, 0.7, 1.0),
				_material(color if i % 2 == 0 else Color(1.0, 0.85, 0.25), 0.7))
		(wedge.mesh as SphereMesh).is_hemisphere = true
		wedge.rotation.y = i * PI * 0.5
		wedge.scale = Vector3(1.0 - i * 0.004, 0.7, 1.0 - i * 0.004) # Évite le scintillement.
	_cylinder(root, RADIUS * 1.04, RADIUS * 1.04, 0.04, Vector3(0.0, -0.22, 0.0), _material(color.darkened(0.3), 0.7))
	_cylinder(root, 0.03, 0.03, 0.22, Vector3(0.0, 0.25, 0.0), _material(INK, 0.5))
	var spinner := Spinner.new()
	spinner.position.y = 0.36
	spinner.speed = 9.0
	root.add_child(spinner)
	for side in [-1.0, 1.0]:
		var blade := _box(spinner, Vector3(0.42, 0.02, 0.1), Vector3(side * 0.22, 0.0, 0.0), _material(Color(0.95, 0.25, 0.3), 0.5))
		blade.rotation.x = side * 0.3
	_sphere(spinner, 0.05, Vector3.ZERO, Vector3.ONE, _material(GOLD, 0.4))


static func _viking(root: Node3D) -> void:
	var metal := _material(Color(0.62, 0.64, 0.7), 0.35, 0.8)
	var dome := _sphere(root, RADIUS * 1.06, Vector3(0.0, -0.24, 0.0), Vector3(1.0, 0.9, 1.0), metal)
	(dome.mesh as SphereMesh).is_hemisphere = true
	_torus(root, RADIUS * 0.98, RADIUS * 1.12, Vector3(0.0, -0.22, 0.0), Vector3(1.0, 1.6, 1.0), _material(Color(0.55, 0.38, 0.2), 0.6))
	var horn := _material(Color(0.96, 0.92, 0.8), 0.6)
	for side in [-1.0, 1.0]:
		var base := Node3D.new()
		base.position = Vector3(side * RADIUS * 0.95, 0.0, 0.0)
		base.rotation.z = -side * 1.05
		root.add_child(base)
		_cylinder(base, 0.07, 0.13, 0.26, Vector3(0.0, 0.13, 0.0), horn)
		var tip := Node3D.new()
		tip.position.y = 0.26
		tip.rotation.z = side * 0.6
		base.add_child(tip)
		_cylinder(tip, 0.0, 0.07, 0.26, Vector3(0.0, 0.13, 0.0), horn)


static func _halo(root: Node3D) -> void:
	var bob := Bobber.new()
	bob.position.y = 0.3
	root.add_child(bob)
	var light := _material(Color(1.0, 0.92, 0.5), 0.3)
	light.emission_enabled = true
	light.emission = Color(1.0, 0.85, 0.35)
	light.emission_energy_multiplier = 1.6
	_torus(bob, 0.34, 0.44, Vector3.ZERO, Vector3(1.0, 1.0, 1.0), light)


static func _chef(root: Node3D) -> void:
	var cloth := _material(WHITE, 0.9)
	_cylinder(root, RADIUS * 0.92, RADIUS * 0.95, 0.3, Vector3(0.0, 0.0, 0.0), cloth)
	for i in 6:
		var angle := i * TAU / 6.0
		_sphere(root, 0.26, Vector3(cos(angle) * 0.24, 0.32, sin(angle) * 0.24), Vector3.ONE, cloth)
	_sphere(root, 0.3, Vector3(0.0, 0.42, 0.0), Vector3.ONE, cloth)


static func _sailor(root: Node3D) -> void:
	_cylinder(root, RADIUS * 0.95, RADIUS * 0.9, 0.18, Vector3(0.0, -0.02, 0.0), _material(Color(0.12, 0.18, 0.4), 0.6))
	_cylinder(root, RADIUS * 1.1, RADIUS * 1.05, 0.14, Vector3(0.0, 0.14, 0.0), _material(WHITE, 0.7))
	_sphere(root, 0.06, Vector3(0.0, 0.03, -RADIUS * 0.95), Vector3(1.0, 1.0, 0.5), _material(GOLD, 0.3, 0.8))
	var brim := _box(root, Vector3(0.5, 0.03, 0.22), Vector3(0.0, -0.1, -RADIUS * 0.98), _material(INK, 0.4))
	brim.rotation.x = -0.25


static func _flower(root: Node3D, color: Color) -> void:
	var flower := Node3D.new()
	flower.position = Vector3(RADIUS * 0.62, -0.05, -RADIUS * 0.3)
	flower.scale = Vector3.ONE * 1.7
	flower.rotation = Vector3(-0.9, -0.6, -0.7)
	root.add_child(flower)
	var petal := _material(color.lerp(Color(1.0, 0.55, 0.75), 0.6), 0.7)
	for i in 6:
		var angle := i * TAU / 6.0
		_sphere(flower, 0.12, Vector3(cos(angle) * 0.14, 0.0, sin(angle) * 0.14), Vector3(1.0, 0.35, 1.0), petal)
	_sphere(flower, 0.09, Vector3(0.0, 0.03, 0.0), Vector3(1.0, 0.6, 1.0), _material(GOLD, 0.6))
	var leaf := _sphere(flower, 0.12, Vector3(0.12, -0.04, -0.22), Vector3(0.6, 0.2, 1.3), _material(Color(0.3, 0.7, 0.3), 0.7))
	leaf.rotation.y = 0.5


static func _visor(root: Node3D, color: Color) -> void:
	var cap := _sphere(root, RADIUS * 1.04, Vector3(0.0, -0.2, 0.0), Vector3(1.0, 0.6, 1.0), _material(WHITE, 0.8))
	(cap.mesh as SphereMesh).is_hemisphere = true
	_torus(root, RADIUS * 0.96, RADIUS * 1.08, Vector3(0.0, -0.18, 0.0), Vector3(1.0, 1.2, 1.0), _material(color, 0.6))
	var brim := _cylinder(root, 0.36, 0.36, 0.03, Vector3(0.0, -0.17, -RADIUS * 0.92), _material(color, 0.6))
	brim.scale = Vector3(1.0, 1.0, 0.75)
	_sphere(root, 0.05, Vector3(0.0, 0.11, 0.0), Vector3.ONE, _material(color, 0.6))


## Bonnet de bouffon (succès secret) : trois pointes molles bicolores avec grelots.
static func _jester(root: Node3D, color: Color) -> void:
	var colors: Array[Color] = [color, GOLD, color.lerp(Color(0.6, 0.2, 0.9), 0.6)]
	_sphere(root, RADIUS * 1.04, Vector3(0.0, -0.2, 0.0), Vector3(1.0, 0.62, 1.0), _material(colors[1], 0.7))
	_torus(root, RADIUS * 0.96, RADIUS * 1.1, Vector3(0.0, -0.2, 0.0), Vector3(1.0, 1.4, 1.0), _material(colors[2], 0.7))
	for i in 3:
		var side := float(i - 1)
		var base := Node3D.new()
		base.position = Vector3(side * 0.3, 0.05, 0.08 * absf(side))
		base.rotation.z = -side * 0.9
		root.add_child(base)
		var material := _material(colors[i], 0.7)
		_cylinder(base, 0.1, 0.2, 0.36, Vector3(0.0, 0.18, 0.0), material)
		var tip := Node3D.new()
		tip.position.y = 0.36
		tip.rotation.z = -(side if side != 0.0 else 0.4) * 0.9
		base.add_child(tip)
		_cylinder(tip, 0.0, 0.1, 0.34, Vector3(0.0, 0.17, 0.0), material)
		_sphere(tip, 0.07, Vector3(0.0, 0.36, 0.0), Vector3.ONE, _material(GOLD, 0.25, 0.9))


# --- Animations ----------------------------------------------------------------------------

## Tourne sur lui-même (hélice).
class Spinner extends Node3D:
	var speed: float = 6.0

	func _process(delta: float) -> void:
		rotation.y += speed * delta


## Flotte doucement de haut en bas (auréole).
class Bobber extends Node3D:
	var _time: float = 0.0
	var _base: float = NAN

	func _process(delta: float) -> void:
		if is_nan(_base):
			_base = position.y
		_time += delta
		position.y = _base + sin(_time * 2.5) * 0.04
		rotation.y += delta * 0.8


# --- Formes ----------------------------------------------------------------------------------

static func _material(color: Color, roughness: float, metallic: float = 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	material.metallic = metallic
	return material


static func _add(parent: Node3D, mesh: Mesh, at: Vector3) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	parent.add_child(instance)
	return instance


static func _sphere(parent: Node3D, radius: float, at: Vector3, squash: Vector3, material: Material) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 20
	mesh.rings = 10
	mesh.material = material
	var instance := _add(parent, mesh, at)
	instance.scale = squash
	return instance


static func _cylinder(parent: Node3D, top: float, bottom: float, height: float, at: Vector3, material: Material) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 20
	mesh.rings = 1
	mesh.material = material
	return _add(parent, mesh, at)


static func _torus(parent: Node3D, inner: float, outer: float, at: Vector3, squash: Vector3, material: Material) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 24
	mesh.ring_segments = 10
	mesh.material = material
	var instance := _add(parent, mesh, at)
	instance.scale = squash
	return instance


static func _box(parent: Node3D, size: Vector3, at: Vector3, material: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	return _add(parent, mesh, at)
