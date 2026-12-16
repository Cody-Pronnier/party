class_name SceneryKit
extends Node3D
## Base des décors construits en code (purement visuels, identiques sur tous les pairs) :
## petites fonctions pour poser des formes simples colorées, avec un cache de matériaux.

var _rng := RandomNumberGenerator.new()
var _materials: Dictionary[String, StandardMaterial3D] = {}


func _node(at: Vector3, parent: Node3D = null, yaw: float = 0.0) -> Node3D:
	var node := Node3D.new()
	node.position = at
	node.rotation.y = yaw
	(parent if parent else self).add_child(node)
	return node


func _box(size: Vector3, at: Vector3, color: Color, parent: Node3D = null) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = _material(color)
	return _instance(mesh, at, parent)


func _cylinder(top: float, bottom: float, height: float, at: Vector3, color: Color,
		parent: Node3D = null, segments: int = 16) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = segments
	mesh.rings = 1
	mesh.material = _material(color)
	return _instance(mesh, at, parent)


func _sphere(radius: float, at: Vector3, color: Color, parent: Node3D = null,
		squash: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 16
	mesh.rings = 8
	mesh.material = _material(color)
	var instance := _instance(mesh, at, parent)
	instance.scale = squash
	return instance


func _torus(inner: float, outer: float, at: Vector3, color: Color, parent: Node3D = null) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 24
	mesh.ring_segments = 12
	mesh.material = _material(color)
	return _instance(mesh, at, parent)


func _instance(mesh: Mesh, at: Vector3, parent: Node3D) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	(parent if parent else self).add_child(instance)
	return instance


## Matériau partagé par couleur. [param emission] > 0 : la forme brille (ampoules, néons…).
func _material(color: Color, emission: float = 0.0, roughness: float = 0.6) -> StandardMaterial3D:
	var key := "%s|%s|%s" % [color.to_html(), emission, roughness]
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = roughness
		if color.a < 1.0:
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		if emission > 0.0:
			material.emission_enabled = true
			material.emission = color
			material.emission_energy_multiplier = emission
		_materials[key] = material
	return _materials[key]


## Rend une forme lumineuse (néon, ampoule) ou translucide (faisceau).
func _glow(instance: MeshInstance3D, color: Color, energy: float) -> MeshInstance3D:
	instance.material_override = _material(color, energy)
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance
