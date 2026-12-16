class_name RopePitScenery
extends Node3D
## Décor de « Tire-Corde » (purement visuel, identique sur tous les pairs) : la plateforme est le
## sommet d'un piton rocheux dans une mer tropicale, entourée d'îlots (arbres, ruines) et d'un
## petit volcan qui fume. Tout est placé dans la zone visible par la caméra.

const TREE: PackedScene = preload("res://assets/models/mini_arena/tree.glb")
const COLUMN: PackedScene = preload("res://assets/models/mini_arena/column.glb")
const COLUMN_BROKEN: PackedScene = preload("res://assets/models/mini_arena/column-damaged.glb")
const STATUE: PackedScene = preload("res://assets/models/mini_arena/statue.glb")
const BANNER: PackedScene = preload("res://assets/models/mini_arena/banner.glb")

const WATER_LEVEL: float = -1.3
const ROCK_COLOR := Color(0.42, 0.37, 0.4)
const SAND_COLOR := Color(0.93, 0.83, 0.58)
const GRASS_COLOR := Color(0.42, 0.72, 0.33)

## Îlots : position (x, z), rayon, contenu.
const ISLANDS: Array[Dictionary] = [
	{ "at": Vector2(-12.8, -8.8), "radius": 2.2, "kind": &"trees" },
	{ "at": Vector2(14.0, -8.0), "radius": 3.0, "kind": &"ruins" },
	{ "at": Vector2(-14.2, -1.8), "radius": 2.5, "kind": &"volcano" },
	{ "at": Vector2(12.8, 3.2), "radius": 1.8, "kind": &"trees" },
	{ "at": Vector2(-12.8, 5.6), "radius": 1.6, "kind": &"ruin" },
	{ "at": Vector2(4.5, -13.5), "radius": 1.4, "kind": &"rocks" },
	{ "at": Vector2(21.0, -14.0), "radius": 2.4, "kind": &"trees" },
	{ "at": Vector2(-24.0, -3.0), "radius": 2.0, "kind": &"trees" },
]

var _rng := RandomNumberGenerator.new()
var _rock_material := StandardMaterial3D.new()


func build(platform_radius: float) -> void:
	_rng.seed = 7 # Même décor partout et à chaque manche.
	_rock_material.vertex_color_use_as_albedo = false
	_rock_material.albedo_color = ROCK_COLOR
	_rock_material.roughness = 0.95
	_build_water(platform_radius)
	_build_cliff(platform_radius)
	for island in ISLANDS:
		_build_island(island.at, island.radius, island.kind)
	for i in 9:
		var angle := _rng.randf() * TAU
		var distance := _rng.randf_range(platform_radius + 2.5, 22.0)
		var at := Vector2(cos(angle), sin(angle) * 0.7) * distance
		if _near_island(at, 1.5):
			continue
		_add_rock(Vector3(at.x, WATER_LEVEL - 0.3, at.y), _rng.randf_range(0.35, 0.8))
	_build_banners(platform_radius)


func _build_water(platform_radius: float) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(140, 140)
	var material := ShaderMaterial.new()
	material.shader = preload("res://src/minigames/rope_pit/rope_water.gdshader")
	var islands: Array[Vector4] = [Vector4(0.0, 0.0, platform_radius + 0.5, 0.0)]
	for island in ISLANDS:
		islands.append(Vector4(island.at.x, island.at.y, island.radius * 1.12, 0.0))
	material.set_shader_parameter(&"islands", islands)
	material.set_shader_parameter(&"island_count", islands.size())
	plane.material = material
	var water := MeshInstance3D.new()
	water.mesh = plane
	water.position.y = WATER_LEVEL
	add_child(water)


## Piton rocheux sous la plateforme : blocs irréguliers tout autour.
func _build_cliff(platform_radius: float) -> void:
	var count := 26
	for i in count:
		var angle := TAU * (i + _rng.randf_range(-0.3, 0.3)) / count
		var block := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(_rng.randf_range(1.2, 2.0), _rng.randf_range(1.0, 1.6), _rng.randf_range(1.0, 1.6))
		box.material = _rock_material
		block.mesh = box
		var reach := platform_radius + _rng.randf_range(-0.2, 0.35)
		block.position = Vector3(cos(angle) * reach, WATER_LEVEL + box.size.y * 0.35, sin(angle) * reach)
		block.rotation = Vector3(_rng.randf_range(-0.2, 0.2), -angle, _rng.randf_range(-0.2, 0.2))
		add_child(block)


func _build_island(at: Vector2, radius: float, kind: StringName) -> void:
	var root := Node3D.new()
	root.position = Vector3(at.x, WATER_LEVEL, at.y)
	add_child(root)
	if kind == &"volcano":
		_build_volcano(root, radius)
		return
	root.add_child(_disc(radius * 1.12, radius * 1.3, 0.5, SAND_COLOR, 0.0))
	if kind != &"rocks":
		root.add_child(_disc(radius * 0.8, radius * 0.95, 0.25, GRASS_COLOR, 0.3))
	match kind:
		&"trees":
			var trees := maxi(int(radius * 1.6), 2)
			for i in trees:
				var spot := Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(0.0, radius * 0.6)
				_place(root, TREE, Vector3(spot.x, 0.5, spot.y), _rng.randf_range(1.3, 1.9))
			_add_rock(root.position + Vector3(radius * 0.8, 0.0, radius * 0.4), 0.5)
		&"ruins":
			for i in 5:
				var angle := TAU * i / 5.0
				var scene := COLUMN if i % 2 == 0 else COLUMN_BROKEN
				_place(root, scene, Vector3(cos(angle), 0.0, sin(angle)) * radius * 0.6 + Vector3.UP * 0.5, 1.8)
			_place(root, STATUE, Vector3(0.0, 0.5, 0.0), 1.7)
		&"ruin":
			_place(root, COLUMN_BROKEN, Vector3(0.2, 0.5, 0.0), 1.8)
			_place(root, TREE, Vector3(-0.6, 0.5, 0.3), 1.3)
		&"rocks":
			for i in 3:
				_add_rock(root.position + Vector3(_rng.randf_range(-0.8, 0.8), 0.2, _rng.randf_range(-0.8, 0.8)), _rng.randf_range(0.4, 0.7))


func _build_volcano(root: Node3D, radius: float) -> void:
	root.add_child(_disc(radius * 1.05, radius * 1.2, 0.5, SAND_COLOR.darkened(0.25), 0.0))
	var cone := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius * 0.32
	mesh.bottom_radius = radius * 0.95
	mesh.height = 3.0
	mesh.radial_segments = 10
	mesh.rings = 1
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.36, 0.28, 0.27)
	material.roughness = 1.0
	mesh.material = material
	cone.mesh = mesh
	cone.position.y = 1.7
	root.add_child(cone)
	var lava := MeshInstance3D.new()
	var cap := CylinderMesh.new()
	cap.top_radius = radius * 0.27
	cap.bottom_radius = radius * 0.27
	cap.height = 0.1
	var lava_material := StandardMaterial3D.new()
	lava_material.albedo_color = Color(0.9, 0.3, 0.05)
	lava_material.emission_enabled = true
	lava_material.emission = Color(1.0, 0.35, 0.05)
	lava_material.emission_energy_multiplier = 1.4
	cap.material = lava_material
	lava.mesh = cap
	lava.position.y = 3.18
	root.add_child(lava)
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.5, 0.2)
	glow.light_energy = 1.5
	glow.omni_range = 5.0
	glow.position.y = 3.8
	root.add_child(glow)
	root.add_child(_smoke(Vector3(0.0, 3.3, 0.0)))


func _smoke(at: Vector3) -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.position = at
	particles.amount = 16
	particles.lifetime = 5.0
	particles.preprocess = 5.0
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3(0.25, 1.0, 0.1)
	process.spread = 12.0
	process.initial_velocity_min = 0.6
	process.initial_velocity_max = 1.0
	process.gravity = Vector3.ZERO
	process.scale_min = 0.6
	process.scale_max = 1.0
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, 0.5))
	curve.add_point(Vector2(1.0, 2.2))
	var curve_texture := CurveTexture.new()
	curve_texture.curve = curve
	process.scale_curve = curve_texture
	var fade := Gradient.new()
	fade.set_color(0, Color(0.55, 0.5, 0.5, 0.75))
	fade.set_color(1, Color(0.8, 0.8, 0.82, 0.0))
	var fade_texture := GradientTexture1D.new()
	fade_texture.gradient = fade
	process.color_ramp = fade_texture
	particles.process_material = process
	var puff := SphereMesh.new()
	puff.radius = 0.5
	puff.height = 1.0
	puff.radial_segments = 8
	puff.rings = 4
	var puff_material := StandardMaterial3D.new()
	puff_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puff_material.vertex_color_use_as_albedo = true
	puff_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	puff.material = puff_material
	particles.draw_pass_1 = puff
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return particles


## Fanions de la plateforme, plantés entre les poteaux, côté mer.
func _build_banners(platform_radius: float) -> void:
	for i in 6:
		var angle := TAU * (i + 0.5) / 6.0
		var banner: Node3D = BANNER.instantiate()
		banner.scale = Vector3.ONE * 1.5
		banner.position = Vector3(cos(angle), 0.0, sin(angle)) * (platform_radius + 0.15)
		banner.rotation.y = -angle + PI * 0.5
		add_child(banner)


func _disc(top: float, bottom: float, height: float, color: Color, y: float) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 20
	mesh.rings = 1
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.95
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position.y = y + height * 0.5 - 0.2
	return instance


func _add_rock(at: Vector3, size: float) -> void:
	var rock := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = size
	mesh.height = size * 1.6
	mesh.radial_segments = 6
	mesh.rings = 3
	mesh.material = _rock_material
	rock.mesh = mesh
	rock.position = at + Vector3.UP * size * 0.4
	rock.rotation = Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf() * TAU, _rng.randf_range(-0.3, 0.3))
	rock.scale = Vector3(_rng.randf_range(0.9, 1.4), 1.0, _rng.randf_range(0.8, 1.2))
	add_child(rock)


func _place(parent: Node3D, scene: PackedScene, at: Vector3, size: float) -> void:
	var node: Node3D = scene.instantiate()
	node.position = at
	node.scale = Vector3.ONE * size
	node.rotation.y = _rng.randf() * TAU
	parent.add_child(node)


func _near_island(at: Vector2, margin: float) -> bool:
	for island in ISLANDS:
		if at.distance_to(island.at) < float(island.radius) + margin:
			return true
	return false
