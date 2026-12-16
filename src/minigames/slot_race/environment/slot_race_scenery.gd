class_name SlotRaceScenery
extends SceneryKit
## Décor de « Course sur rails » : un vrai circuit miniature. Pelouse tondue en bandes, tribunes
## pleines de spectateurs qui s'agitent de chaque côté, drapeaux, piles de pneus aux virages,
## et au milieu un étang avec son ponton et un podium surmonté d'une coupe.

const GRASS_SHADER: Shader = preload("res://src/minigames/slot_race/environment/mowed_grass.gdshader")
const CROWD: Array[Color] = [
	Color(0.95, 0.3, 0.35), Color(0.25, 0.6, 0.98), Color(1.0, 0.8, 0.2), Color(0.3, 0.8, 0.5),
	Color(0.7, 0.42, 0.95), Color(1.0, 0.55, 0.2), Color(0.95, 0.95, 0.95),
]
const TIRE := Color(0.13, 0.13, 0.15)
const GOLD := Color(1.0, 0.78, 0.25)

var _fans: Array[Node3D] = []
var _flags: Array[Node3D] = []
var _time: float = 0.0


## [param bounds] : boîte englobante du circuit ; [param track_width] : largeur de la piste.
func build(bounds: AABB, track_width: float) -> void:
	_rng.seed = 21
	var center := bounds.get_center()
	var half := Vector2(bounds.size.x, bounds.size.z) * 0.5
	var plane := PlaneMesh.new()
	plane.size = Vector2(260.0, 260.0)
	var material := ShaderMaterial.new()
	material.shader = GRASS_SHADER
	plane.material = material
	_instance(plane, Vector3(center.x, -0.02, center.z), self)
	for side: float in [-1.0, 1.0]:
		var stand_x := center.x + side * (half.x + 4.5)
		_grandstand(Vector3(stand_x, 0.0, center.z - 2.0), side, half.y * 1.3)
		for z in [-0.75, 0.75]:
			_flag(Vector3(center.x + side * (half.x + 1.5), 0.0, center.z + z * half.y), CROWD[2 if z < 0.0 else 0])
	for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		_tire_stack(Vector3(center.x + corner.x * (half.x + 1.2), 0.0, center.z + corner.y * (half.y + 0.4)))
	# Milieu du circuit (le bas est pris par la chicane : on reste dans la moitié haute).
	var inner := half - Vector2.ONE * (track_width + 2.5)
	if inner.x > 4.0 and inner.y > 3.0:
		_pond(Vector3(center.x - inner.x * 0.45, 0.0, center.z - inner.y * 0.2), minf(inner.x * 0.4, inner.y * 0.7))
		_podium(Vector3(center.x + inner.x * 0.45, 0.0, center.z - inner.y * 0.25))
		for i in 5:
			var spot := Vector3(center.x + _rng.randf_range(-0.1, 0.25) * inner.x, 0.0,
				center.z - inner.y * _rng.randf_range(0.3, 0.75))
			_tree(spot, _rng.randf_range(0.8, 1.2))


func _process(delta: float) -> void:
	_time += delta
	for i in _fans.size():
		var fan := _fans[i]
		var jump := maxf(0.0, sin(_time * 7.0 + i * 1.37))
		fan.position.y = fan.get_meta(&"base_y") + jump * jump * 0.25
	for i in _flags.size():
		_flags[i].rotation.y = sin(_time * 3.0 + i) * 0.35


## Tribune en gradins face à la piste, avec toit rayé et spectateurs qui sautillent.
func _grandstand(at: Vector3, side: float, length: float) -> void:
	var root := _node(at, self, PI * 0.5 if side < 0.0 else -PI * 0.5)
	var concrete := Color(0.78, 0.78, 0.82)
	var rows := 4
	for row in rows:
		_box(Vector3(length, 0.6 + row * 0.6, 1.2), Vector3(0.0, (0.6 + row * 0.6) * 0.5, -row * 1.2), concrete.darkened(row * 0.04), root)
		var count := int(length / 0.9)
		for i in count:
			if _rng.randf() < 0.15:
				continue
			var x := -length * 0.5 + 0.45 + i * 0.9 + _rng.randf_range(-0.15, 0.15)
			var fan := _node(Vector3(x, 0.6 + row * 0.6, -row * 1.2), root)
			fan.set_meta(&"base_y", fan.position.y)
			var color: Color = CROWD[_rng.randi() % CROWD.size()]
			_sphere(0.28, Vector3(0.0, 0.28, 0.0), color, fan, Vector3(1.0, 1.2, 0.8))
			_sphere(0.17, Vector3(0.0, 0.72, 0.0), Color(0.98, 0.82, 0.68).darkened(_rng.randf() * 0.35), fan)
			_fans.append(fan)
	# Toit sur poteaux.
	var roof_y := 0.6 + rows * 0.6 + 2.2
	for x in [-length * 0.5 + 0.3, 0.0, length * 0.5 - 0.3]:
		_cylinder(0.12, 0.12, roof_y, Vector3(x, roof_y * 0.5, -rows * 1.2 + 0.2), Color(0.9, 0.9, 0.92), root, 8)
	var stripes := int(length / 2.0)
	for i in stripes:
		var piece := _box(Vector3(length / stripes, 0.2, rows * 0.6),
			Vector3(-length * 0.5 + (i + 0.5) * length / stripes, roof_y, -rows * 0.9 + 0.3),
			CROWD[0] if i % 2 == 0 else Color(0.97, 0.97, 0.97), root)
		piece.rotation.x = -0.12
	# Panneau devant la tribune.
	_box(Vector3(length, 0.6, 0.12), Vector3(0.0, 0.3, 0.75), CROWD[1], root)


func _flag(at: Vector3, color: Color) -> void:
	var root := _node(at)
	_cylinder(0.07, 0.07, 4.5, Vector3(0.0, 2.25, 0.0), Color(0.9, 0.9, 0.92), root, 6)
	var cloth := _node(Vector3(0.0, 4.1, 0.0), root)
	_box(Vector3(1.6, 0.9, 0.05), Vector3(0.8, 0.0, 0.0), color, cloth)
	_flags.append(cloth)


func _tire_stack(at: Vector3) -> void:
	var root := _node(at)
	for i in 3:
		for j in 3 - i:
			var spot := Vector3((j - (2 - i) * 0.5) * 1.0, 0.2 + i * 0.36, 0.0)
			_torus(0.22, 0.5, spot, TIRE if (i + j) % 2 == 0 else Color(0.95, 0.95, 0.95), root)


## Petit étang avec nénuphars et ponton en bois.
func _pond(at: Vector3, radius: float) -> void:
	var root := _node(at)
	_cylinder(radius + 0.4, radius + 0.5, 0.1, Vector3(0.0, 0.02, 0.0), Color(0.85, 0.78, 0.6), root, 32)
	var water := _cylinder(radius, radius, 0.12, Vector3(0.0, 0.04, 0.0), Color(0.25, 0.6, 0.9), root, 32)
	water.material_override = _material(Color(0.25, 0.6, 0.9), 0.0, 0.08)
	for i in 4:
		var angle := _rng.randf() * TAU
		var pad := _cylinder(0.45, 0.45, 0.04, Vector3(cos(angle), 0.0, sin(angle)) * radius * 0.6 + Vector3(0.0, 0.12, 0.0),
			Color(0.3, 0.7, 0.35), root, 12)
		pad.scale = Vector3(1.0, 1.0, 0.85)
	_box(Vector3(radius * 0.8, 0.1, 0.9), Vector3(radius * 0.7, 0.2, radius * 0.2), Color(0.7, 0.5, 0.32), root)


## Podium à trois marches et coupe dorée.
func _podium(at: Vector3) -> void:
	var root := _node(at)
	root.scale = Vector3.ONE * 1.6
	var heights: Array[float] = [0.9, 1.4, 0.6]
	var colors: Array[Color] = [Color(0.75, 0.78, 0.85), GOLD, Color(0.85, 0.55, 0.3)]
	for i in 3:
		_box(Vector3(1.5, heights[i], 1.4), Vector3((i - 1) * 1.5, heights[i] * 0.5, 0.0), Color(0.96, 0.96, 0.98), root)
		_box(Vector3(1.52, 0.2, 1.42), Vector3((i - 1) * 1.5, heights[i] - 0.1, 0.0), colors[i], root)
	var cup := _node(Vector3(0.0, 1.4, 0.0), root)
	_cylinder(0.35, 0.45, 0.2, Vector3(0.0, 0.1, 0.0), GOLD, cup)
	_cylinder(0.08, 0.12, 0.5, Vector3(0.0, 0.45, 0.0), GOLD, cup)
	_cylinder(0.55, 0.15, 0.8, Vector3(0.0, 1.1, 0.0), GOLD, cup)
	for side: float in [-1.0, 1.0]:
		_torus(0.18, 0.28, Vector3(side * 0.55, 1.15, 0.0), GOLD, cup).rotation.x = PI * 0.5


func _tree(at: Vector3, size: float) -> void:
	var root := _node(at)
	root.scale = Vector3.ONE * size
	_cylinder(0.15, 0.2, 1.0, Vector3(0.0, 0.5, 0.0), Color(0.5, 0.35, 0.22), root, 8)
	_sphere(0.9, Vector3(0.0, 1.5, 0.0), Color(0.3, 0.62, 0.32), root)
	_sphere(0.6, Vector3(0.35, 2.1, 0.1), Color(0.36, 0.7, 0.36), root)
