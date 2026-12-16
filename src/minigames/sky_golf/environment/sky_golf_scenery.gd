class_name SkyGolfScenery
extends SceneryKit
## Décor du « Golf des nuages » : le parcours flotte au coucher du soleil, au-dessus d'une mer
## de nuages. Dessous rocheux sous chaque green (îles volantes), petites îles autour avec arbres
## et cascades, nuages qui dérivent, oiseaux. Purement visuel (graine fixe).

const ROCK := Color(0.55, 0.42, 0.36)
const ROCK_DARK := Color(0.4, 0.3, 0.28)
const CLOUD := Color(1.0, 0.9, 0.88)
const CLOUD_SHADE := Color(0.95, 0.75, 0.78)
const LEAVES: Array[Color] = [Color(0.35, 0.65, 0.3), Color(0.45, 0.72, 0.32), Color(0.3, 0.55, 0.35)]
const CLOUD_Y: float = -16.0

var _drifting: Array[Node3D] = []
var _birds: Array[Node3D] = []
var _time: float = 0.0


func build() -> void:
	_rng.seed = 33
	for rect in GolfCourse.FLOORS:
		_rock_underside(rect)
	_cloud_sea()
	for at: Vector3 in [Vector3(-27.0, -3.0, -10.0), Vector3(25.0, -4.0, 12.0), Vector3(-6.0, -6.0, -17.0),
			Vector3(-25.0, -5.0, 13.0), Vector3(27.0, -2.0, -12.0)]:
		_islet(at, _rng.randf_range(2.5, 4.0))
	for i in 6:
		var bird := _node(Vector3(_rng.randf_range(-30.0, 30.0), _rng.randf_range(4.0, 8.0), _rng.randf_range(-16.0, 10.0)))
		for side: float in [-1.0, 1.0]:
			var wing := _box(Vector3(0.7, 0.05, 0.22), Vector3(side * 0.32, 0.0, 0.0), Color(0.25, 0.2, 0.3), bird)
			wing.rotation.z = side * 0.35
		bird.set_meta(&"speed", _rng.randf_range(2.0, 3.5))
		_birds.append(bird)


func _process(delta: float) -> void:
	_time += delta
	for cloud in _drifting:
		cloud.position.x += delta * cloud.get_meta(&"speed")
		if cloud.position.x > 70.0:
			cloud.position.x = -70.0
	for bird in _birds:
		bird.position.x += delta * bird.get_meta(&"speed")
		bird.position.y += sin(_time * 2.0 + bird.position.z) * delta * 0.3
		for wing in bird.get_children():
			wing.rotation.z = signf(wing.position.x) * (0.2 + sin(_time * 9.0) * 0.4)
		if bird.position.x > 40.0:
			bird.position.x = -40.0


## Dessous rocheux en gradins sous un green : il a l'air d'une île arrachée au sol.
func _rock_underside(rect: Rect2) -> void:
	var center := Vector3(rect.get_center().x, 0.0, rect.get_center().y)
	var size := Vector3(rect.size.x, 0.0, rect.size.y)
	var depth := -1.0
	for layer in 3:
		var shrink := 0.75 - layer * 0.2
		var height := 1.2 + layer * 0.5
		_box(Vector3(size.x * shrink, height, size.z * shrink), center + Vector3.UP * (depth - height * 0.5),
			ROCK if layer % 2 == 0 else ROCK_DARK)
		depth -= height
	_cylinder(0.0, minf(size.x, size.z) * 0.22, 2.5, center + Vector3.UP * (depth - 1.25), ROCK_DARK, self, 6).rotation.x = PI


func _cloud_sea() -> void:
	_cylinder(150.0, 150.0, 0.5, Vector3(0.0, CLOUD_Y - 1.0, 0.0), CLOUD_SHADE, self, 32)
	for i in 70:
		var at := Vector3(_rng.randf_range(-70.0, 70.0), CLOUD_Y + _rng.randf_range(-0.5, 1.5), _rng.randf_range(-45.0, 35.0))
		var cloud := _node(at)
		for puff in _rng.randi_range(3, 5):
			var radius := _rng.randf_range(2.0, 4.0)
			_sphere(radius, Vector3(_rng.randf_range(-3.5, 3.5), _rng.randf_range(-0.3, 0.8), _rng.randf_range(-2.0, 2.0)),
				CLOUD if puff % 2 == 0 else CLOUD.lerp(CLOUD_SHADE, 0.5), cloud, Vector3(1.3, 0.6, 1.0))
		cloud.set_meta(&"speed", _rng.randf_range(0.3, 0.8))
		_drifting.append(cloud)


## Petite île volante : herbe, rocher dessous, arbres, parfois une cascade.
func _islet(at: Vector3, radius: float) -> void:
	var island := _node(at)
	_cylinder(radius, radius * 0.95, 0.5, Vector3.DOWN * 0.25, Color(0.45, 0.72, 0.32), island, 10)
	_cylinder(radius * 0.9, 0.2, radius * 1.6, Vector3.DOWN * (0.5 + radius * 0.8), ROCK, island, 8)
	for i in _rng.randi_range(1, 3):
		var spot := Vector3(_rng.randf_range(-0.5, 0.5), 0.0, _rng.randf_range(-0.5, 0.5)) * radius
		var height := _rng.randf_range(1.2, 2.2)
		_cylinder(0.12, 0.18, height, spot + Vector3.UP * height * 0.5, Color(0.45, 0.3, 0.2), island, 6)
		_sphere(_rng.randf_range(0.7, 1.1), spot + Vector3.UP * (height + 0.4), LEAVES[_rng.randi() % LEAVES.size()], island)
	if _rng.randf() < 0.6:
		var fall := _box(Vector3(0.6, 6.0, 0.1), Vector3(radius * 0.7, -3.2, 0.0), Color(0.75, 0.9, 1.0, 0.75), island)
		_glow(fall, Color(0.8, 0.92, 1.0, 0.7), 0.4)
