class_name MarbleGuardScenery
extends Node3D
## Décor de « Gardiens des billes » (purement visuel, identique sur tous les pairs) : l'arène est
## un jeu posé sur le bureau d'une salle de jeux, vu en géant. Autour : tour de cubes, crayons de
## couleur, sac de billes renversé, dés, pile de livres, toupie qui tourne, petit camion et lampe
## de bureau qui éclaire la table.

const TRUCK: PackedScene = preload("res://assets/models/racing/vehicle-truck-red.glb")
const TABLE_SHADER: Shader = preload("res://src/minigames/marble_guard/environment/table_wood.gdshader")

const TABLE_Y: float = -2.02
const TOY_COLORS: Array[Color] = [
	Color(0.95, 0.3, 0.3), Color(0.25, 0.55, 0.95), Color(1.0, 0.8, 0.2), Color(0.3, 0.78, 0.45),
	Color(0.7, 0.4, 0.9), Color(1.0, 0.55, 0.2),
]

var _rng := RandomNumberGenerator.new()
var _materials: Dictionary[Color, StandardMaterial3D] = {}
var _min_distance: float = 14.0
var _top: Node3D


## [param arena_radius] : rayon extérieur de l'arène (les jouets restent au-delà).
func build(arena_radius: float) -> void:
	_rng.seed = 31
	_min_distance = arena_radius + 4.0
	_build_table()
	_block_tower(Vector3(-19.0, 0.0, -6.0))
	_block(Vector3(-16.5, 0.0, 7.5), 2.0, TOY_COLORS[3], 0.5)
	_block(Vector3(21.0, 0.0, -15.0), 2.2, TOY_COLORS[4], -0.3)
	_crayon(Vector3(18.0, 0.0, 3.0), 0.4, TOY_COLORS[0])
	_crayon(Vector3(19.5, 0.0, 5.2), 0.55, TOY_COLORS[1])
	_crayon(Vector3(-13.0, 0.0, -17.0), -0.2, TOY_COLORS[3])
	_crayon(Vector3(-22.0, 0.0, 9.0), 1.3, TOY_COLORS[2])
	_marble_bag(Vector3(13.0, 0.0, -19.0))
	_die(Vector3(-20.5, 0.0, 2.0), 0.4)
	_die(Vector3(22.5, 0.0, -4.0), -0.7)
	_book_stack(Vector3(-25.0, 0.0, -19.0))
	_spinning_top(Vector3(17.0, 0.0, -10.5))
	var truck: Node3D = TRUCK.instantiate()
	truck.position = _safe(Vector3(26.0, TABLE_Y, -12.0))
	truck.rotation.y = 2.4
	truck.scale = Vector3.ONE * 3.2
	add_child(truck)
	_desk_lamp(Vector3(-30.0, 0.0, -30.0))


func _process(delta: float) -> void:
	if _top:
		_top.rotate_y(delta * 9.0)


func _build_table() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(160, 160)
	var material := ShaderMaterial.new()
	material.shader = TABLE_SHADER
	plane.material = material
	var table := MeshInstance3D.new()
	table.mesh = plane
	table.position.y = TABLE_Y
	add_child(table)


## Écarte un jouet de l'arène si celle-ci est grande (beaucoup de joueurs).
func _safe(at: Vector3) -> Vector3:
	var flat := Vector2(at.x, at.z)
	if flat.length() < _min_distance:
		flat = flat.normalized() * _min_distance
	return Vector3(flat.x, TABLE_Y + at.y, flat.y)


## Cube de construction en bois peint, avec un liseré clair sur chaque arête du dessus.
func _block(at: Vector3, size: float, color: Color, yaw: float, parent: Node3D = null) -> Node3D:
	var root := Node3D.new()
	root.position = at if parent else _safe(at)
	root.rotation.y = yaw
	(parent if parent else self).add_child(root)
	_box(Vector3.ONE * size, Vector3(0.0, size * 0.5, 0.0), color, root)
	_box(Vector3(size * 0.7, 0.04, size * 0.7), Vector3(0.0, size + 0.02, 0.0), color.lightened(0.35), root)
	return root


func _block_tower(at: Vector3) -> void:
	var root := Node3D.new()
	root.position = _safe(at)
	add_child(root)
	var height := 0.0
	for i in 4:
		var size := 2.4 - i * 0.25
		var offset := Vector3(_rng.randf_range(-0.2, 0.2), height, _rng.randf_range(-0.2, 0.2))
		_block(offset, size, TOY_COLORS[i], _rng.randf_range(-0.4, 0.4), root)
		height += size


## Crayon de couleur couché : corps hexagonal, bague de papier, pointe en bois et mine.
func _crayon(at: Vector3, yaw: float, color: Color) -> void:
	var root := Node3D.new()
	root.position = _safe(at) + Vector3.UP * 0.45
	root.rotation = Vector3(0.0, yaw, PI * 0.5)
	add_child(root)
	var body := _cylinder(0.45, 0.45, 6.0, 6, color)
	root.add_child(body)
	var band := _cylinder(0.47, 0.47, 1.2, 6, Color(0.96, 0.94, 0.88))
	band.position.y = -1.6
	root.add_child(band)
	var wood := _cylinder(0.08, 0.45, 1.3, 6, Color(0.93, 0.78, 0.55))
	wood.position.y = 3.65
	root.add_child(wood)
	var lead := _cylinder(0.0, 0.12, 0.35, 6, color.darkened(0.15))
	lead.position.y = 4.45
	root.add_child(lead)


## Sac de billes renversé, et des billes en verre qui s'en échappent.
func _marble_bag(at: Vector3) -> void:
	var root := Node3D.new()
	root.position = _safe(at)
	add_child(root)
	var bag := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 2.0
	sphere.height = 3.0
	sphere.material = _material(Color(0.28, 0.34, 0.78))
	bag.mesh = sphere
	bag.position = Vector3(0.0, 0.95, 0.0)
	bag.scale = Vector3(1.25, 0.65, 1.0)
	bag.rotation.y = 0.4
	root.add_child(bag)
	var tie := _cylinder(0.45, 0.75, 0.9, 10, Color(0.95, 0.8, 0.3))
	tie.position = Vector3(-2.3, 0.9, -1.0)
	tie.rotation.z = 1.3
	root.add_child(tie)
	for i in 7:
		var angle := 0.8 + i * 0.32 + _rng.randf_range(-0.1, 0.1)
		var distance := 2.8 + i * 0.6
		var spot := Vector3(sin(angle), 0.0, cos(angle)) * distance
		root.add_child(_marble(spot, _rng.randf_range(0.85, 1.15), TOY_COLORS[i % TOY_COLORS.size()]))


## Bille en verre avec un cœur coloré en spirale (sphère aplatie tournée).
func _marble(at: Vector3, radius: float, color: Color) -> Node3D:
	var root := Node3D.new()
	root.position = at + Vector3.UP * radius
	var glass := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	var glass_material := StandardMaterial3D.new()
	glass_material.albedo_color = Color(color.lightened(0.55), 0.5)
	glass_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_material.roughness = 0.05
	glass_material.metallic_specular = 1.0
	glass_material.rim_enabled = true
	glass_material.rim = 0.6
	sphere.material = glass_material
	glass.mesh = sphere
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var core := MeshInstance3D.new()
	var core_mesh := SphereMesh.new()
	core_mesh.radius = radius * 0.6
	core_mesh.height = radius * 1.2
	var core_material := StandardMaterial3D.new()
	core_material.albedo_color = color
	core_material.emission_enabled = true
	core_material.emission = color
	core_material.emission_energy_multiplier = 0.7
	core_mesh.material = core_material
	core.mesh = core_mesh
	core.scale = Vector3(1.0, 0.35, 1.0)
	core.rotation = Vector3(_rng.randf() * TAU, _rng.randf() * TAU, 0.0)
	root.add_child(core)
	root.add_child(glass)
	return root


## Dé blanc : un point au centre du dessus, quatre sur la face avant.
func _die(at: Vector3, yaw: float) -> void:
	var size := 2.0
	var root := Node3D.new()
	root.position = _safe(at)
	root.rotation.y = yaw
	add_child(root)
	_box(Vector3.ONE * size, Vector3(0.0, size * 0.5, 0.0), Color(0.97, 0.96, 0.93), root)
	var pips: Array[Vector3] = [Vector3(0.0, size + 0.01, 0.0)]
	for x in [-0.45, 0.45]:
		for y in [0.55, 1.45]:
			pips.append(Vector3(x, y, size * 0.5 + 0.01))
	for spot in pips:
		var pip := MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.2
		mesh.bottom_radius = 0.2
		mesh.height = 0.04
		mesh.radial_segments = 12
		mesh.material = _material(Color(0.12, 0.1, 0.18))
		pip.mesh = mesh
		pip.position = spot
		if spot.y < size:
			pip.rotation.x = PI * 0.5
		root.add_child(pip)


## Pile de livres aux couvertures colorées, tranches de pages crème.
func _book_stack(at: Vector3) -> void:
	var root := Node3D.new()
	root.position = _safe(at)
	add_child(root)
	var height := 0.0
	for i in 3:
		var size := Vector3(8.0 - i * 0.7, 1.1, 5.6 - i * 0.4)
		var book := Node3D.new()
		book.position = Vector3(_rng.randf_range(-0.4, 0.4), height, _rng.randf_range(-0.3, 0.3))
		book.rotation.y = _rng.randf_range(-0.25, 0.25)
		root.add_child(book)
		_box(size, Vector3(0.0, size.y * 0.5, 0.0), TOY_COLORS[(i * 2 + 1) % TOY_COLORS.size()].darkened(0.1), book)
		_box(Vector3(size.x - 0.3, size.y - 0.3, size.z + 0.02), Vector3(0.15, size.y * 0.5, 0.0), Color(0.98, 0.94, 0.82), book)
		height += size.y


## Toupie en bois peint qui tourne sur la table.
func _spinning_top(at: Vector3) -> void:
	_top = Node3D.new()
	_top.position = _safe(at)
	_top.rotation.z = 0.12
	add_child(_top)
	var tip := _cylinder(0.0, 0.25, 0.4, 12, Color(0.3, 0.25, 0.25))
	tip.position.y = 0.2
	_top.add_child(tip)
	var lower := _cylinder(1.5, 0.25, 1.2, 16, TOY_COLORS[0])
	lower.position.y = 1.0
	_top.add_child(lower)
	var stripe := _cylinder(1.55, 1.55, 0.25, 16, Color(1.0, 0.95, 0.85))
	stripe.position.y = 1.7
	_top.add_child(stripe)
	var upper := _cylinder(0.5, 1.5, 0.7, 16, TOY_COLORS[2])
	upper.position.y = 2.15
	_top.add_child(upper)
	var handle := _cylinder(0.15, 0.15, 0.9, 8, Color(0.55, 0.36, 0.22))
	handle.position.y = 2.9
	_top.add_child(handle)


## Lampe de bureau dans le coin : pied, bras, abat-jour et lumière chaude sur la table.
func _desk_lamp(at: Vector3) -> void:
	var root := Node3D.new()
	root.position = _safe(at)
	root.rotation.y = PI * 0.25
	add_child(root)
	var color := Color(0.25, 0.7, 0.65)
	var base := _cylinder(2.2, 2.4, 0.5, 20, color)
	base.position.y = 0.25
	root.add_child(base)
	var arm := _cylinder(0.25, 0.25, 9.0, 8, color.darkened(0.2))
	arm.position = Vector3(0.0, 4.6, 1.2)
	arm.rotation.x = 0.3
	root.add_child(arm)
	var head := Node3D.new()
	head.position = Vector3(0.0, 9.0, 3.4)
	head.rotation.x = 1.1
	root.add_child(head)
	var shade := _cylinder(0.7, 2.2, 2.4, 20, color)
	head.add_child(shade)
	var bulb := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.6
	sphere.height = 1.2
	var bulb_material := StandardMaterial3D.new()
	bulb_material.albedo_color = Color(1.0, 0.95, 0.8)
	bulb_material.emission_enabled = true
	bulb_material.emission = Color(1.0, 0.85, 0.6)
	bulb_material.emission_energy_multiplier = 4.0
	sphere.material = bulb_material
	bulb.mesh = sphere
	bulb.position.y = -1.0
	head.add_child(bulb)
	var light := SpotLight3D.new()
	light.light_color = Color(1.0, 0.8, 0.55)
	light.light_energy = 1.4
	light.spot_range = 60.0
	light.spot_angle = 38.0
	light.spot_attenuation = 0.6
	add_child(light)
	light.look_at_from_position(root.position + Vector3(0.0, 10.0, 0.0), Vector3(0.0, TABLE_Y, 0.0))


func _cylinder(top: float, bottom: float, height: float, segments: int, color: Color) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = segments
	mesh.rings = 1
	mesh.material = _material(color)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	return instance


func _box(size: Vector3, at: Vector3, color: Color, parent: Node3D) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = _material(color)
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	parent.add_child(instance)
	return instance


func _material(color: Color) -> StandardMaterial3D:
	if not _materials.has(color):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 0.6
		_materials[color] = material
	return _materials[color]
