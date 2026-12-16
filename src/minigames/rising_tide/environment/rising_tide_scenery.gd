class_name RisingTideScenery
extends SceneryKit
## Décor de « Marée montante » : une côte au large de laquelle se dresse la tour. La mer du fond
## monte avec la marée et engloutit peu à peu la falaise, le phare et les îles ; les voiliers
## flottent dessus. Plus haut, nuages, montgolfières et mouettes défilent en parallaxe pendant
## l'ascension (ils se répètent à l'infini).

const SEA := Color(0.14, 0.46, 0.8)
const ROCK := Color(0.55, 0.5, 0.48)
const GRASS := Color(0.45, 0.72, 0.38)
const CLOUD_PERIOD: float = 90.0
const CLOUD_PARALLAX: float = 0.5
const BALLOON_PERIOD: float = 150.0
const BALLOON_PARALLAX: float = 0.3
const BALLOON_COLORS: Array[Color] = [
	Color(1.0, 0.4, 0.4), Color(1.0, 0.8, 0.25), Color(0.45, 0.6, 1.0), Color(0.7, 0.45, 0.95),
]

var _sea: MeshInstance3D
var _boats: Array[Node3D] = []
var _clouds: Array[Node3D] = []
var _cloud_heights: PackedFloat32Array = []
var _balloons: Array[Node3D] = []
var _balloon_heights: PackedFloat32Array = []
var _gulls: Array[Node3D] = []
var _lamp: Node3D
var _time: float = 0.0
var _camera_y: float = 6.0
var _water_y: float = 0.0


func build() -> void:
	_rng.seed = 5
	var plane := PlaneMesh.new()
	plane.size = Vector2(900.0, 500.0)
	plane.material = _material(SEA, 0.0, 0.15)
	_sea = _instance(plane, Vector3(0.0, 0.0, -253.0), self)
	_cliff(Vector3(-50.0, 0.0, -64.0))
	_island(Vector3(42.0, 0.0, -70.0), 9.0, 7.0)
	_island(Vector3(70.0, 0.0, -120.0), 14.0, 10.0)
	_island(Vector3(-80.0, 0.0, -140.0), 12.0, 6.0)
	for i in 4:
		_boats.append(_sailboat(Vector3(_rng.randf_range(-50.0, 50.0), 0.0, _rng.randf_range(-90.0, -45.0)),
			BALLOON_COLORS[i]))
	for i in 12:
		var cloud := _cloud(_rng.randf_range(0.8, 1.6))
		cloud.position = Vector3(_rng.randf_range(-75.0, 75.0), 0.0, _rng.randf_range(-95.0, -50.0))
		_clouds.append(cloud)
		_cloud_heights.append(CLOUD_PERIOD * i / 12.0 + _rng.randf_range(-3.0, 3.0))
	for i in 4:
		var balloon := _balloon(BALLOON_COLORS[i])
		balloon.position = Vector3([-38.0, 30.0, -20.0, 45.0][i], 0.0, _rng.randf_range(-60.0, -40.0))
		_balloons.append(balloon)
		_balloon_heights.append(BALLOON_PERIOD * i / 4.0 + 20.0)
	for i in 5:
		_gulls.append(_gull())


## Appelé à chaque image par le mini-jeu : hauteur de la caméra et niveau de l'eau.
func follow(camera_y: float, water_y: float) -> void:
	_camera_y = camera_y
	_water_y = water_y


func _process(delta: float) -> void:
	_time += delta
	_sea.position.y = _water_y - 0.3
	for i in _boats.size():
		var boat := _boats[i]
		boat.position.y = _water_y - 0.3 + sin(_time * 1.2 + i) * 0.15
		boat.position.x += delta * (0.6 + i * 0.15) * (1.0 if i % 2 == 0 else -1.0)
		if absf(boat.position.x) > 70.0:
			boat.position.x = -signf(boat.position.x) * 70.0
		boat.rotation.z = sin(_time * 0.9 + i * 2.0) * 0.05
	for i in _clouds.size():
		_clouds[i].position.y = _camera_y + wrapf(_cloud_heights[i] - _camera_y * CLOUD_PARALLAX,
			-CLOUD_PERIOD * 0.5, CLOUD_PERIOD * 0.5)
		_clouds[i].position.x += delta * 0.8
		if _clouds[i].position.x > 80.0:
			_clouds[i].position.x = -80.0
	for i in _balloons.size():
		_balloons[i].position.y = _camera_y + wrapf(_balloon_heights[i] - _camera_y * BALLOON_PARALLAX,
			-BALLOON_PERIOD * 0.5, BALLOON_PERIOD * 0.5)
		_balloons[i].rotation.y += delta * 0.2
	for i in _gulls.size():
		var angle := _time * (0.35 + i * 0.05) + i * 1.3
		var center := Vector3(-16.0 if i % 2 == 0 else 17.0, _camera_y + 4.0 + i * 1.5, -12.0 - i * 2.0)
		var gull := _gulls[i]
		gull.position = center + Vector3(cos(angle) * 6.0, sin(_time * 0.7 + i) * 0.8, sin(angle) * 3.0)
		gull.rotation.y = -angle
		var flap := sin(_time * 7.0 + i * 1.7) * 0.4
		gull.get_child(1).rotation.z = 0.25 + flap
		gull.get_child(2).rotation.z = -0.25 - flap
	if _lamp:
		_lamp.rotate_y(delta * 1.5)


## Falaise herbue avec un phare rayé rouge et blanc.
func _cliff(at: Vector3) -> void:
	var root := _node(at)
	for rock in [Vector3(0.0, 4.0, 0.0), Vector3(-8.0, 1.0, 3.0), Vector3(8.5, 0.0, 2.0), Vector3(3.0, 0.5, 6.0)]:
		var radius := 12.0 if rock.x == 0.0 else 7.0
		_sphere(radius, rock, ROCK.darkened(_rng.randf() * 0.12), root, Vector3(1.2, 1.0, 0.9))
	_sphere(9.5, Vector3(0.0, 13.0, 0.0), GRASS, root, Vector3(1.15, 0.5, 0.95))
	var lighthouse := _node(Vector3(0.0, 17.0, 0.0), root)
	for i in 6:
		_cylinder(1.5 - i * 0.12, 1.6 - i * 0.12, 1.6, Vector3(0.0, 0.8 + i * 1.6, 0.0),
			Color(0.95, 0.25, 0.25) if i % 2 == 0 else Color(0.97, 0.97, 0.97), lighthouse)
	_cylinder(1.3, 1.3, 0.3, Vector3(0.0, 9.75, 0.0), Color(0.2, 0.2, 0.25), lighthouse)
	_glow(_cylinder(0.75, 0.75, 1.3, Vector3(0.0, 10.55, 0.0), Color(1.0, 0.92, 0.6), lighthouse), Color(1.0, 0.9, 0.55), 3.0)
	_cylinder(0.1, 1.1, 1.0, Vector3(0.0, 11.7, 0.0), Color(0.95, 0.25, 0.25), lighthouse)
	_lamp = _node(Vector3(0.0, 10.55, 0.0), lighthouse)
	for side in [-1.0, 1.0]:
		var beam := _cylinder(0.4, 1.6, 9.0, Vector3(side * 5.0, 0.0, 0.0), Color(1.0, 0.95, 0.7, 0.18), _lamp, 12)
		beam.rotation.z = side * PI * 0.5
		beam.material_override = _material(Color(1.0, 0.95, 0.7, 0.18), 1.0)
		beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Maisonnette du gardien.
	_box(Vector3(3.0, 2.2, 2.6), Vector3(-4.0, 17.4, 1.0), Color(0.97, 0.94, 0.85), root)
	var roof := _cylinder(0.0, 2.3, 1.4, Vector3(-4.0, 19.2, 1.0), Color(0.3, 0.45, 0.75), root, 4)
	roof.rotation.y = PI * 0.25


## Île ronde et verdoyante.
func _island(at: Vector3, radius: float, height: float) -> void:
	var root := _node(at)
	_sphere(radius, Vector3(0.0, -radius * 0.3, 0.0), Color(0.93, 0.85, 0.6), root, Vector3(1.2, 0.5, 1.0))
	_sphere(radius * 0.85, Vector3(0.0, height * 0.2, 0.0), GRASS.darkened(0.1), root, Vector3(1.1, height / radius, 1.0))
	for i in 3:
		var tree := Vector3(_rng.randf_range(-0.4, 0.4) * radius, height * 0.9, _rng.randf_range(-0.3, 0.3) * radius)
		_cylinder(0.0, radius * 0.18, radius * 0.6, tree + Vector3(0.0, radius * 0.25, 0.0), Color(0.25, 0.55, 0.3), root, 8)


func _sailboat(at: Vector3, color: Color) -> Node3D:
	var root := _node(at, self, PI * 0.5)
	var hull := _cylinder(0.9, 0.5, 5.0, Vector3(0.0, 0.3, 0.0), Color(0.97, 0.95, 0.9), root, 10)
	hull.rotation.x = PI * 0.5
	hull.scale = Vector3(1.0, 1.0, 0.5)
	_cylinder(0.08, 0.08, 5.5, Vector3(0.0, 3.2, 0.2), Color(0.5, 0.35, 0.25), root, 6)
	var sail := _cylinder(0.0, 1.7, 4.6, Vector3(0.0, 3.0, 1.2), color, root, 3)
	sail.scale = Vector3(0.12, 1.0, 1.0)
	var jib := _cylinder(0.0, 1.0, 3.6, Vector3(0.0, 2.5, -0.9), Color(0.98, 0.98, 0.98), root, 3)
	jib.scale = Vector3(0.12, 1.0, 1.0)
	return root


## Nuage cotonneux : grappe de sphères blanches aplaties.
func _cloud(size: float) -> Node3D:
	var root := Node3D.new()
	add_child(root)
	var white := Color(1.0, 1.0, 1.0)
	for i in 5:
		var radius := (2.2 + _rng.randf() * 1.6) * size
		var offset := Vector3((i - 2) * 2.6 * size, _rng.randf_range(-0.4, 0.9) * size, _rng.randf_range(-1.0, 1.0))
		var puff := _sphere(radius, offset, white, root, Vector3(1.0, 0.7, 0.8))
		puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return root


func _balloon(color: Color) -> Node3D:
	var root := Node3D.new()
	add_child(root)
	_sphere(3.0, Vector3(0.0, 4.0, 0.0), color, root, Vector3(1.0, 1.15, 1.0))
	for i in 4:
		var stripe := _sphere(3.02, Vector3(0.0, 4.0, 0.0), Color(1.0, 0.97, 0.9), root, Vector3(0.18, 1.16, 1.01))
		stripe.rotation.y = PI * i / 4.0
	_cylinder(1.2, 0.5, 1.4, Vector3(0.0, 0.9, 0.0), color.darkened(0.2), root, 12)
	_box(Vector3(1.2, 1.0, 1.2), Vector3(0.0, -1.2, 0.0), Color(0.6, 0.42, 0.25), root)
	for x in [-0.5, 0.5]:
		for z in [-0.5, 0.5]:
			_box(Vector3(0.05, 1.6, 0.05), Vector3(x, -0.1, z), Color(0.35, 0.28, 0.2), root)
	return root


## Mouette : corps et deux ailes qui battent (enfants 1 et 2).
func _gull() -> Node3D:
	var root := Node3D.new()
	add_child(root)
	_sphere(0.25, Vector3.ZERO, Color.WHITE, root, Vector3(1.0, 0.8, 2.0))
	for side in [-1.0, 1.0]:
		var wing := _node(Vector3(side * 0.15, 0.05, 0.0), root)
		_box(Vector3(1.2, 0.05, 0.4), Vector3(side * 0.6, 0.0, 0.0), Color(0.95, 0.95, 0.97), wing)
		_box(Vector3(0.3, 0.06, 0.38), Vector3(side * 1.1, 0.0, 0.0), Color(0.25, 0.25, 0.3), wing)
	_sphere(0.08, Vector3(0.0, 0.05, 0.5), Color(1.0, 0.7, 0.2), root)
	return root
