class_name BlastMazeScenery
extends Node3D
## Décor de « Labyrinthe explosif » (purement visuel, identique sur tous les pairs) : l'arène est
## installée au fond d'une carrière à ciel ouvert. Gradins de roche en strates, rails avec un
## wagonnet qui fait des allers-retours, caisses de dynamite, barils, lanternes, entrée de mine et
## camion de chantier.

const TRUCK: PackedScene = preload("res://assets/models/racing/vehicle-truck-yellow.glb")

const GROUND_Y: float = -0.8
const STEP_HEIGHT: float = 2.0
const STEP_DEPTH: float = 2.4
const STEPS: int = 4
const STRATA: Array[Color] = [
	Color(0.8, 0.52, 0.36), Color(0.72, 0.44, 0.31), Color(0.86, 0.6, 0.4), Color(0.66, 0.4, 0.3),
]
const WOOD_COLOR := Color(0.55, 0.36, 0.22)
const METAL_COLOR := Color(0.45, 0.47, 0.55)
const TNT_COLOR := Color(0.88, 0.22, 0.2)
const RAIL_X: float = -11.6
const RAIL_RANGE := Vector2(-11.0, 11.0)

var _rng := RandomNumberGenerator.new()
var _materials: Dictionary[Color, StandardMaterial3D] = {}
var _cart: Node3D


## [param inner] : demi-taille (x, z) du fond plat de la carrière, autour de l'arène.
func build(inner: Vector2) -> void:
	_rng.seed = 21
	_build_ground()
	_build_terraces(inner)
	_build_rails()
	_build_mine_entrance(Vector3(8.5, GROUND_Y, -inner.y))
	for spot in [Vector3(11.0, GROUND_Y, -6.0), Vector3(11.3, GROUND_Y, 1.8)]:
		_tnt_stack(spot)
	_barrel(Vector3(11.2, GROUND_Y, 5.6), Color(0.25, 0.5, 0.9))
	_barrel(Vector3(12.0, GROUND_Y, 6.2), TNT_COLOR)
	_barrel(Vector3(-12.9, GROUND_Y, -8.5), Color(0.3, 0.7, 0.4))
	for spot in [Vector3(-10.0, GROUND_Y, -8.6), Vector3(10.0, GROUND_Y, -8.6), Vector3(10.2, GROUND_Y, 0.0), Vector3(-10.2, GROUND_Y, 4.0)]:
		_lantern(spot)
	var truck: Node3D = TRUCK.instantiate()
	truck.position = Vector3(inner.x + STEP_DEPTH * 0.5, GROUND_Y + STEP_HEIGHT, -6.5)
	truck.rotation.y = PI + 0.25
	truck.scale = Vector3.ONE * 1.4
	add_child(truck)
	for i in 14:
		var level := _rng.randi_range(0, 1)
		var side := -1.0 if i % 2 == 0 else 1.0
		var at := Vector3(side * (inner.x + STEP_DEPTH * (level + _rng.randf_range(0.2, 0.8))), GROUND_Y + STEP_HEIGHT * (level + 1),
				_rng.randf_range(-inner.y - 4.0, 9.0))
		if _rng.randf() < 0.35:
			_ore(at)
		else:
			_rock(at, _rng.randf_range(0.3, 0.6))
	for i in 10:
		var at := Vector3(_rng.randf_range(-inner.x + 1.0, inner.x - 1.0), GROUND_Y, _rng.randf_range(-inner.y + 0.6, 9.5))
		if absf(at.x) < 10.5 and at.z > -9.0:
			continue
		_rock(at, _rng.randf_range(0.2, 0.4))


func _build_ground() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(140, 140)
	var material := ShaderMaterial.new()
	material.shader = preload("res://src/minigames/blast_maze/blast_ground.gdshader")
	plane.material = material
	var ground := MeshInstance3D.new()
	ground.mesh = plane
	ground.position.y = GROUND_Y - 0.01
	add_child(ground)


## Gradins en U (gauche, fond, droite) : chaque marche est un bloc plein coiffé de terre.
func _build_terraces(inner: Vector2) -> void:
	var far := 60.0
	for level in STEPS:
		var x := inner.x + STEP_DEPTH * level
		var z := inner.y + STEP_DEPTH * level
		var top := GROUND_Y + STEP_HEIGHT * (level + 1)
		var color := STRATA[level % STRATA.size()]
		for side in [-1.0, 1.0]:
			_terrace_block(Vector3(side * (x + far * 0.5), 0.0, (-z - far + 30.0) * 0.5), Vector2(far, z + 30.0 + far), top, color)
		_terrace_block(Vector3(0.0, 0.0, -z - far * 0.5), Vector2(x * 2.0, far), top, color)


func _terrace_block(center: Vector3, size: Vector2, top: float, color: Color) -> void:
	var height := top - GROUND_Y
	var body := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(size.x, height - 0.15, size.y)
	box.material = _material(color)
	body.mesh = box
	body.position = Vector3(center.x, GROUND_Y + (height - 0.15) * 0.5, center.z)
	add_child(body)
	var cap := MeshInstance3D.new()
	var cap_box := BoxMesh.new()
	cap_box.size = Vector3(size.x + 0.1, 0.15, size.y + 0.1)
	cap_box.material = _material(color.lightened(0.22))
	cap.mesh = cap_box
	cap.position = Vector3(center.x, top - 0.075, center.z)
	add_child(cap)


## Voie ferrée le long du bord gauche et wagonnet chargé de minerai qui la parcourt.
func _build_rails() -> void:
	var length := RAIL_RANGE.y - RAIL_RANGE.x + 3.0
	var middle := (RAIL_RANGE.x + RAIL_RANGE.y) * 0.5
	var sleeper_count := int(length / 0.7)
	for i in sleeper_count:
		_box(Vector3(1.3, 0.1, 0.3), Vector3(RAIL_X, GROUND_Y + 0.05, middle - length * 0.5 + (i + 0.5) * 0.7), WOOD_COLOR)
	for side in [-0.42, 0.42]:
		_box(Vector3(0.09, 0.12, length), Vector3(RAIL_X + side, GROUND_Y + 0.15, middle), METAL_COLOR)
	_cart = Node3D.new()
	_cart.position = Vector3(RAIL_X, GROUND_Y + 0.2, RAIL_RANGE.x)
	add_child(_cart)
	var body_color := Color(0.36, 0.38, 0.5)
	_box(Vector3(1.05, 0.7, 1.4), Vector3(0.0, 0.5, 0.0), body_color, _cart)
	_box(Vector3(1.12, 0.12, 1.47), Vector3(0.0, 0.85, 0.0), WOOD_COLOR, _cart)
	for i in 5:
		var lump := _rock(Vector3(_rng.randf_range(-0.3, 0.3), 0.85, _rng.randf_range(-0.45, 0.45)), _rng.randf_range(0.18, 0.28), _cart)
		if i % 2 == 0:
			lump.material_override = _glow_material(Color(1.0, 0.8, 0.25))
	for x in [-0.5, 0.5]:
		for z in [-0.45, 0.45]:
			var wheel := MeshInstance3D.new()
			var cylinder := CylinderMesh.new()
			cylinder.top_radius = 0.2
			cylinder.bottom_radius = 0.2
			cylinder.height = 0.1
			cylinder.material = _material(Color(0.22, 0.22, 0.28))
			wheel.mesh = cylinder
			wheel.rotation.z = PI * 0.5
			wheel.position = Vector3(x, 0.15, z)
			_cart.add_child(wheel)
	var trip := _cart.create_tween().set_loops()
	trip.tween_interval(1.5)
	trip.tween_property(_cart, ^"position:z", RAIL_RANGE.y, 7.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	trip.tween_interval(1.5)
	trip.tween_property(_cart, ^"position:z", RAIL_RANGE.x, 7.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## Entrée de mine creusée dans la première marche du fond.
func _build_mine_entrance(at: Vector3) -> void:
	_box(Vector3(1.8, 1.3, 0.2), at + Vector3(0.0, 0.65, 0.02), Color(0.12, 0.08, 0.1))
	for side in [-1.0, 1.0]:
		_box(Vector3(0.2, 1.5, 0.25), at + Vector3(side * 1.0, 0.75, 0.15), WOOD_COLOR)
	_box(Vector3(2.4, 0.25, 0.3), at + Vector3(0.0, 1.5, 0.15), WOOD_COLOR)
	var lamp := _lantern(at + Vector3(-1.5, 0.0, 0.5))
	lamp.scale = Vector3.ONE * 0.85


## Pyramide de caisses de dynamite rouges cerclées de blanc.
func _tnt_stack(at: Vector3) -> void:
	var spots := [Vector3(-0.45, 0.0, 0.0), Vector3(0.45, 0.0, 0.1), Vector3(0.0, 0.0, 0.85), Vector3(0.0, 0.8, 0.35)]
	for spot in spots:
		var crate := Node3D.new()
		crate.position = at + spot
		crate.rotation.y = _rng.randf_range(-0.25, 0.25)
		add_child(crate)
		_box(Vector3(0.8, 0.8, 0.8), Vector3(0.0, 0.4, 0.0), TNT_COLOR, crate)
		_box(Vector3(0.84, 0.22, 0.84), Vector3(0.0, 0.42, 0.0), Color(0.96, 0.92, 0.85), crate)
		_box(Vector3(0.84, 0.06, 0.84), Vector3(0.0, 0.79, 0.0), TNT_COLOR.darkened(0.35), crate)


func _barrel(at: Vector3, color: Color) -> void:
	var body := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.36
	cylinder.bottom_radius = 0.36
	cylinder.height = 0.95
	cylinder.radial_segments = 12
	cylinder.material = _material(color)
	body.mesh = cylinder
	body.position = at + Vector3.UP * 0.475
	add_child(body)
	for y in [0.2, 0.75]:
		var band := MeshInstance3D.new()
		var ring := CylinderMesh.new()
		ring.top_radius = 0.38
		ring.bottom_radius = 0.38
		ring.height = 0.07
		ring.radial_segments = 12
		ring.material = _material(color.darkened(0.45))
		band.mesh = ring
		band.position = at + Vector3.UP * y
		add_child(band)


## Poteau en bois avec une lanterne qui éclaire chaudement autour.
func _lantern(at: Vector3) -> Node3D:
	var root := Node3D.new()
	root.position = at
	add_child(root)
	_box(Vector3(0.16, 2.0, 0.16), Vector3(0.0, 1.0, 0.0), WOOD_COLOR, root)
	_box(Vector3(0.6, 0.1, 0.12), Vector3(0.22, 1.95, 0.0), WOOD_COLOR, root)
	var lamp := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.17
	sphere.height = 0.34
	sphere.material = _glow_material(Color(1.0, 0.78, 0.35))
	lamp.mesh = sphere
	lamp.position = Vector3(0.45, 1.72, 0.0)
	lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(lamp)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.72, 0.4)
	light.light_energy = 0.8
	light.omni_range = 3.5
	light.position = lamp.position
	root.add_child(light)
	return root


## Pépite de minerai brillant.
func _ore(at: Vector3) -> void:
	var colors := [Color(1.0, 0.8, 0.25), Color(0.4, 0.85, 1.0)]
	var crystal := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.4
	mesh.height = 0.95
	mesh.radial_segments = 4
	mesh.rings = 2
	mesh.material = _glow_material(colors[_rng.randi() % colors.size()])
	crystal.mesh = mesh
	crystal.position = at + Vector3.UP * 0.25
	crystal.rotation = Vector3(_rng.randf_range(-0.4, 0.4), _rng.randf() * TAU, 0.0)
	add_child(crystal)


func _rock(at: Vector3, size: float, parent: Node3D = self) -> MeshInstance3D:
	var rock := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = size
	mesh.height = size * 1.5
	mesh.radial_segments = 6
	mesh.rings = 3
	mesh.material = _material(Color(0.58, 0.45, 0.4))
	rock.mesh = mesh
	rock.position = at + Vector3.UP * size * 0.35
	rock.rotation = Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf() * TAU, _rng.randf_range(-0.3, 0.3))
	rock.scale = Vector3(_rng.randf_range(0.9, 1.4), 1.0, _rng.randf_range(0.8, 1.2))
	parent.add_child(rock)
	return rock


func _box(size: Vector3, at: Vector3, color: Color, parent: Node3D = self) -> MeshInstance3D:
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
		material.roughness = 0.9
		_materials[color] = material
	return _materials[color]


func _glow_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 1.6
	material.roughness = 0.3
	return material
