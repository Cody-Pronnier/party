class_name BumperRaceScenery
extends SceneryKit
## Décor des « Autos tamponneuses » : le circuit flotte haut dans la nuit, au-dessus d'une fête
## foraine illuminée. Grande roue qui tourne, manège, stands aux toits rayés, guirlandes
## d'ampoules, et lanternes qui flottent autour de la piste. Purement visuel (graine fixe).

const GROUND_Y: float = -34.0
const GROUND := Color(0.08, 0.06, 0.14)
const PATH := Color(0.2, 0.15, 0.24)
const BULB := Color(1.0, 0.85, 0.5)
const ROOFS: Array[Color] = [
	Color(0.95, 0.3, 0.4), Color(0.3, 0.6, 1.0), Color(1.0, 0.8, 0.3), Color(0.4, 0.85, 0.5), Color(0.75, 0.45, 0.95),
]
const LANTERNS: Array[Color] = [Color(1.0, 0.45, 0.3), Color(1.0, 0.75, 0.3), Color(0.95, 0.4, 0.7), Color(0.4, 0.8, 1.0)]

var _wheel: Node3D
var _carousel: Node3D
var _lanterns: Array[Node3D] = []
var _time: float = 0.0


func build(bounds: AABB) -> void:
	_rng.seed = 21
	var center := bounds.get_center()
	_cylinder(140.0, 140.0, 0.4, Vector3(center.x, GROUND_Y - 0.2, center.z), GROUND, self, 48)
	_paths(center)
	_stalls(center, bounds)
	_ferris_wheel(center + Vector3(-bounds.size.x * 0.5 - 8.0, GROUND_Y, -bounds.size.z * 0.5 - 6.0))
	_carousel = _merry_go_round(center + Vector3(bounds.size.x * 0.32, GROUND_Y, bounds.size.z * 0.1))
	_light_strings(center)
	_floating_lanterns(bounds)


func _process(delta: float) -> void:
	_time += delta
	if _wheel:
		_wheel.rotation.z += delta * 0.12
		for cabin in _wheel.get_children():
			if cabin.has_meta(&"cabin"):
				cabin.rotation.z = -_wheel.rotation.z
	if _carousel:
		_carousel.rotation.y += delta * 0.4
	for i in _lanterns.size():
		var lantern := _lanterns[i]
		lantern.position.y = lantern.get_meta(&"base_y") + sin(_time * 0.8 + i * 1.7) * 0.4


## Allées claires en croix, pour structurer le sol vu d'en haut.
func _paths(center: Vector3) -> void:
	for horizontal: bool in [true, false]:
		var size := Vector3(160.0, 0.1, 5.0) if horizontal else Vector3(5.0, 0.1, 160.0)
		_box(size, Vector3(center.x, GROUND_Y + 0.05, center.z), PATH)


## Stands forains aux toits rayés, en rangées le long des allées.
func _stalls(center: Vector3, bounds: AABB) -> void:
	for i in 46:
		var x := _rng.randf_range(-60.0, 60.0)
		var z := _rng.randf_range(-45.0, 40.0)
		if absf(x) < 4.5 or absf(z) < 4.5:
			continue
		var at := Vector3(center.x + x, GROUND_Y, center.z + z)
		var stall := _node(at, self, _rng.randf_range(0.0, TAU))
		var roof_color := ROOFS[_rng.randi() % ROOFS.size()]
		_box(Vector3(3.0, 2.0, 2.4), Vector3(0.0, 1.0, 0.0), Color(0.9, 0.85, 0.75), stall)
		for stripe in 5:
			_box(Vector3(0.62, 0.15, 2.9), Vector3(-1.24 + stripe * 0.62, 2.3, 0.0),
				roof_color if stripe % 2 == 0 else Color(0.98, 0.95, 0.9), stall)
		_glow(_box(Vector3(2.6, 0.3, 0.05), Vector3(0.0, 1.6, 1.22), roof_color, stall), roof_color, 2.0)


func _ferris_wheel(at: Vector3) -> void:
	var radius := 15.0
	var hub_height := radius + 3.0
	var base := _node(at)
	for side: float in [-1.0, 1.0]:
		for lean: float in [-1.0, 1.0]:
			var leg := _cylinder(0.35, 0.45, hub_height * 1.08, Vector3(lean * 4.5, hub_height * 0.5, side * 1.4), Color(0.85, 0.85, 0.9), base, 8)
			leg.rotation.z = lean * 0.24
	_wheel = _node(Vector3(0.0, hub_height, 0.0), base)
	_cylinder(0.9, 0.9, 3.2, Vector3.ZERO, Color(0.9, 0.9, 0.95), _wheel, 12).rotation.x = PI * 0.5
	for face: float in [-1.3, 1.3]:
		var rim := _torus(radius - 0.25, radius + 0.25, Vector3(0.0, 0.0, face), Color(0.95, 0.4, 0.7), _wheel)
		rim.rotation.x = PI * 0.5
		_glow(rim, Color(1.0, 0.45, 0.75), 2.5)
	var spokes := 16
	for i in spokes:
		var angle := TAU * i / spokes
		var spoke := _box(Vector3(0.15, radius, 0.15), Vector3(cos(angle), sin(angle), 0.0) * radius * 0.5, Color(0.9, 0.9, 0.95), _wheel)
		spoke.rotation.z = angle - PI * 0.5
		var bulb := _sphere(0.3, Vector3(cos(angle), sin(angle), 1.5) * Vector3(radius, radius, 1.0), BULB, _wheel)
		_glow(bulb, BULB, 3.0)
		if i % 2 == 0:
			var cabin := _node(Vector3(cos(angle), sin(angle), 0.0) * radius, _wheel)
			cabin.set_meta(&"cabin", true)
			_box(Vector3(1.8, 1.6, 1.8), Vector3(0.0, -1.2, 0.0), ROOFS[(i / 2) % ROOFS.size()], cabin)


func _merry_go_round(at: Vector3) -> Node3D:
	var base := _node(at)
	_cylinder(7.0, 7.2, 0.8, Vector3(0.0, 0.4, 0.0), Color(0.95, 0.85, 0.6), base, 32)
	var spinning := _node(Vector3.ZERO, base)
	_cylinder(0.4, 0.4, 6.0, Vector3(0.0, 3.6, 0.0), Color(1.0, 0.8, 0.3), spinning, 10)
	_cylinder(0.0, 7.6, 2.4, Vector3(0.0, 7.6, 0.0), Color(0.95, 0.3, 0.4), spinning, 24)
	_glow(_torus(7.2, 7.6, Vector3(0.0, 6.4, 0.0), BULB, spinning), BULB, 2.5)
	for i in 8:
		var angle := TAU * i / 8.0
		var at_pole := Vector3(cos(angle), 0.0, sin(angle)) * 5.2
		_cylinder(0.08, 0.08, 5.2, at_pole + Vector3.UP * 3.4, Color(1.0, 0.85, 0.4), spinning, 6)
		_sphere(0.6, at_pole + Vector3.UP * 2.2, ROOFS[i % ROOFS.size()], spinning, Vector3(1.6, 0.9, 0.8))
	return spinning


## Guirlandes d'ampoules tendues entre des mâts, au-dessus des allées.
func _light_strings(center: Vector3) -> void:
	for i in 10:
		var a := Vector3(center.x + _rng.randf_range(-50.0, 50.0), GROUND_Y + 6.0, center.z + _rng.randf_range(-40.0, 35.0))
		var b := a + Vector3(_rng.randf_range(-16.0, 16.0), 0.0, _rng.randf_range(-16.0, 16.0))
		for pole in [a, b]:
			_cylinder(0.15, 0.15, 6.0, pole - Vector3.UP * 3.0, Color(0.5, 0.45, 0.55), self, 6)
		var bulbs := 12
		for k in bulbs:
			var t := (k + 0.5) / bulbs
			var bulb := _sphere(0.22, a.lerp(b, t) + Vector3.DOWN * sin(t * PI) * 1.2, LANTERNS[k % LANTERNS.size()])
			_glow(bulb, LANTERNS[k % LANTERNS.size()], 3.0)


## Lanternes en papier qui flottent autour du circuit, à sa hauteur.
func _floating_lanterns(bounds: AABB) -> void:
	var center := bounds.get_center()
	var half := bounds.size * 0.5
	for i in 18:
		var angle := TAU * i / 18.0 + _rng.randf_range(-0.1, 0.1)
		var ring := Vector3(cos(angle) * (half.x + _rng.randf_range(3.0, 7.0)), 0.0, sin(angle) * (half.z + _rng.randf_range(3.0, 6.0)))
		var at := center + ring + Vector3.UP * _rng.randf_range(-3.0, 1.5)
		var color := LANTERNS[i % LANTERNS.size()]
		var lantern := _node(at)
		_glow(_sphere(0.55, Vector3.ZERO, color, lantern, Vector3(1.0, 1.25, 1.0)), color, 1.8)
		_cylinder(0.3, 0.3, 0.12, Vector3(0.0, -0.72, 0.0), Color(0.3, 0.2, 0.15), lantern, 8)
		lantern.set_meta(&"base_y", at.y)
		_lanterns.append(lantern)
