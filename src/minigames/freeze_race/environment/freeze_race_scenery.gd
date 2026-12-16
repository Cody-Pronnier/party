class_name FreezeRaceScenery
extends SceneryKit
## Décor de « Un, deux, trois… soleil ! » : une fête de village dans un parc. Guirlandes de
## fanions le long de la piste et au-dessus de l'arrivée, collines au loin avec un moulin dont
## les ailes tournent, maisons du village, montgolfière qui dérive, nappe de pique-nique,
## bouquet de ballons et massifs de fleurs.

const FLAGS: Array[Color] = [
	Color(0.95, 0.3, 0.35), Color(1.0, 0.8, 0.2), Color(0.3, 0.65, 1.0), Color(0.35, 0.8, 0.45),
	Color(0.75, 0.45, 0.95), Color(1.0, 0.55, 0.2),
]
const HILL := Color(0.45, 0.72, 0.36)
const WOOD := Color(0.62, 0.44, 0.28)

var _blades: Node3D
var _balloon: Node3D
var _balloons: Array[Node3D] = []
var _time: float = 0.0


func build() -> void:
	_rng.seed = 3
	for side in [-1.0, 1.0]:
		var poles: Array[Vector3] = []
		for i in 5:
			var pole := Vector3(side * 10.8, 0.0, 12.0 - i * 6.5)
			_cylinder(0.08, 0.1, 4.2, pole + Vector3(0.0, 2.1, 0.0), Color(0.95, 0.95, 0.95), self, 6)
			_sphere(0.16, pole + Vector3(0.0, 4.25, 0.0), FLAGS[i % FLAGS.size()])
			poles.append(pole + Vector3(0.0, 4.0, 0.0))
		for i in poles.size() - 1:
			_garland(poles[i], poles[i + 1], 0.8)
	# Au-dessus de la ligne d'arrivée, d'une colonne à l'autre.
	for side in [-1.0, 1.0]:
		_cylinder(0.1, 0.12, 3.6, Vector3(side * 10.5, 1.8, -15.9), Color(0.95, 0.95, 0.95), self, 6)
	_garland(Vector3(-10.5, 3.5, -15.9), Vector3(10.5, 3.5, -15.9), 0.9)
	_hills()
	_windmill(Vector3(-34.0, 7.5, -70.0))
	_village(Vector3(30.0, 5.0, -78.0))
	_balloon = _hot_air_balloon(Vector3(22.0, 20.0, -62.0), FLAGS[0])
	_picnic(Vector3(-16.0, 0.0, -6.5))
	_balloon_bunch(Vector3(17.0, 0.0, -1.0))
	for i in 10:
		var side := -1.0 if i % 2 == 0 else 1.0
		_flowers(Vector3(side * _rng.randf_range(12.0, 22.0), 0.0, _rng.randf_range(-22.0, 14.0)))


func _process(delta: float) -> void:
	_time += delta
	if _blades:
		_blades.rotate_z(delta * 0.8)
	if _balloon:
		_balloon.position.x = 22.0 + sin(_time * 0.05) * 14.0
		_balloon.position.y = 20.0 + sin(_time * 0.3) * 1.0
	for i in _balloons.size():
		_balloons[i].rotation.z = sin(_time * 1.4 + i) * 0.12
		_balloons[i].rotation.x = cos(_time * 1.1 + i * 2.0) * 0.1


## Guirlande de fanions qui pend entre deux points.
func _garland(from: Vector3, to: Vector3, sag: float) -> void:
	var count := int(from.distance_to(to) / 0.8)
	var previous := from
	for i in range(1, count + 1):
		var t := i / float(count)
		var point := from.lerp(to, t) + Vector3.DOWN * sag * 4.0 * t * (1.0 - t)
		var segment := _box(Vector3(0.03, 0.03, previous.distance_to(point)), Vector3.ZERO, Color(0.95, 0.95, 0.9))
		segment.look_at_from_position((previous + point) * 0.5, point, Vector3.UP)
		if i < count:
			var flag := _cylinder(0.32, 0.0, 0.6, point + Vector3(0.0, -0.3, 0.0), FLAGS[i % FLAGS.size()], self, 3)
			flag.scale = Vector3(1.0, 1.0, 0.12)
			flag.look_at_from_position(flag.position, flag.position + (to - from).normalized().cross(Vector3.UP), Vector3.UP)
		previous = point


func _hills() -> void:
	var spots: Array[Vector4] = [
		Vector4(-45.0, -75.0, 26.0, 9.0), Vector4(-8.0, -95.0, 34.0, 12.0), Vector4(32.0, -82.0, 28.0, 10.0),
		Vector4(65.0, -70.0, 22.0, 8.0), Vector4(-75.0, -60.0, 20.0, 7.0),
	]
	for spot in spots:
		_sphere(spot.z, Vector3(spot.x, -spot.z * 0.55 + spot.w, spot.y), HILL.darkened(_rng.randf() * 0.12), self,
			Vector3(1.4, 0.55 * 1.0, 1.0)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _windmill(at: Vector3) -> void:
	var root := _node(at, self, 0.3)
	_cylinder(1.4, 2.2, 8.0, Vector3(0.0, 4.0, 0.0), Color(0.96, 0.93, 0.86), root, 12)
	_cylinder(0.0, 1.9, 2.2, Vector3(0.0, 9.1, 0.0), Color(0.75, 0.3, 0.25), root, 12)
	_box(Vector3(1.0, 1.6, 0.1), Vector3(0.0, 1.2, 2.0), WOOD, root)
	_blades = _node(Vector3(0.0, 7.6, 1.9), root)
	for i in 4:
		var arm := _node(Vector3.ZERO, _blades)
		arm.rotation.z = PI * 0.5 * i
		_box(Vector3(0.25, 6.0, 0.1), Vector3(0.0, 3.0, 0.0), WOOD, arm)
		_box(Vector3(1.3, 4.6, 0.05), Vector3(0.75, 3.5, 0.05), Color(0.97, 0.95, 0.9), arm)
	_sphere(0.35, Vector3.ZERO, WOOD, _blades)


func _village(at: Vector3) -> void:
	for i in 6:
		var spot := at + Vector3(i * 4.2 - 10.0 + _rng.randf_range(-1.0, 1.0), _rng.randf_range(-0.5, 1.5), _rng.randf_range(-3.0, 3.0))
		var house := _node(spot, self, _rng.randf_range(-0.3, 0.3))
		var height := _rng.randf_range(2.5, 4.0)
		_box(Vector3(3.0, height, 3.0), Vector3(0.0, height * 0.5, 0.0), Color(0.97, 0.92, 0.82).darkened(_rng.randf() * 0.1), house)
		var roof := _cylinder(0.0, 2.4, 2.0, Vector3(0.0, height + 1.0, 0.0), [Color(0.8, 0.35, 0.28), Color(0.35, 0.45, 0.7)][i % 2], house, 4)
		roof.rotation.y = PI * 0.25
	# Clocher.
	var church := _node(at + Vector3(4.0, 0.5, -5.0))
	_box(Vector3(2.4, 9.0, 2.4), Vector3(0.0, 4.5, 0.0), Color(0.95, 0.9, 0.8), church)
	var spire := _cylinder(0.0, 1.9, 4.0, Vector3(0.0, 11.0, 0.0), Color(0.35, 0.45, 0.7), church, 4)
	spire.rotation.y = PI * 0.25


func _hot_air_balloon(at: Vector3, color: Color) -> Node3D:
	var root := _node(at)
	_sphere(3.2, Vector3(0.0, 4.0, 0.0), color, root, Vector3(1.0, 1.15, 1.0))
	for i in 3:
		var stripe := _sphere(3.22, Vector3(0.0, 4.0, 0.0), FLAGS[1], root, Vector3(0.2, 1.16, 1.01))
		stripe.rotation.y = PI * i / 3.0
	_cylinder(1.2, 0.5, 1.4, Vector3(0.0, 0.6, 0.0), color.darkened(0.2), root, 12)
	_box(Vector3(1.3, 1.0, 1.3), Vector3(0.0, -1.5, 0.0), WOOD, root)
	return root


func _picnic(at: Vector3) -> void:
	var root := _node(at, self, 0.4)
	for x in 4:
		for z in 4:
			_box(Vector3(0.9, 0.03, 0.9), Vector3(-1.35 + x * 0.9, 0.02, -1.35 + z * 0.9),
				Color(0.92, 0.3, 0.3) if (x + z) % 2 == 0 else Color(0.98, 0.96, 0.92), root)
	_box(Vector3(1.2, 0.7, 0.8), Vector3(0.6, 0.38, -0.4), WOOD.lightened(0.2), root)
	_torus(0.4, 0.5, Vector3(0.6, 0.8, -0.4), WOOD, root).rotation.x = PI * 0.5
	_cylinder(0.12, 0.12, 0.6, Vector3(-0.7, 0.32, 0.5), Color(0.4, 0.7, 0.4), root, 8)
	_sphere(0.25, Vector3(-0.2, 0.25, 0.9), Color(0.95, 0.3, 0.3), root)


## Bouquet de ballons attaché à un piquet, qui se balance au vent.
func _balloon_bunch(at: Vector3) -> void:
	var root := _node(at)
	_cylinder(0.08, 0.08, 1.2, Vector3(0.0, 0.6, 0.0), WOOD, root, 6)
	for i in 6:
		var holder := _node(Vector3(0.0, 1.2, 0.0), root)
		var angle := TAU * i / 6.0
		var tip := Vector3(cos(angle) * 0.9, 3.4 + (i % 3) * 0.5, sin(angle) * 0.7)
		var string := _box(Vector3(0.02, 0.02, tip.length()), Vector3.ZERO, Color(0.95, 0.95, 0.95), holder)
		string.look_at_from_position(holder.position + root.position + tip * 0.5, holder.position + root.position + tip, Vector3.UP)
		string.position = tip * 0.5
		_sphere(0.55, tip + Vector3(0.0, 0.55, 0.0), FLAGS[i], holder, Vector3(1.0, 1.2, 1.0))
		_balloons.append(holder)


func _flowers(at: Vector3) -> void:
	var root := _node(at)
	var color := FLAGS[_rng.randi() % FLAGS.size()]
	for i in 7:
		var spot := Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-0.7, 0.7))
		_cylinder(0.03, 0.03, 0.5, spot + Vector3(0.0, 0.25, 0.0), Color(0.3, 0.6, 0.3), root, 4)
		_sphere(0.2, spot + Vector3(0.0, 0.55, 0.0), color if i % 3 != 0 else Color(1.0, 1.0, 0.95), root)
