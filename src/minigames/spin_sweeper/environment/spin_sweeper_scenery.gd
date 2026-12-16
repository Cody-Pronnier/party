class_name SpinSweeperScenery
extends SceneryKit
## Décor du « Tourniquet » : la plateforme est une île au milieu de la piscine d'un parc
## aquatique. Eau animée (carrelage + reflets), plage autour avec transats, parasols, palmiers,
## toboggan et chaise de maître-nageur ; bouées, canard géant et ballon qui flottent.

const WATER_SHADER: Shader = preload("res://src/minigames/spin_sweeper/environment/pool_water.gdshader")
const WATER_Y: float = -1.6
const DECK_Y: float = -0.9
const POOL_HALF := Vector2(17.0, 10.0) ## Demi-taille du bassin (x, z vers le haut de l'écran).
const DECK := Color(0.95, 0.86, 0.7)
const COPING := Color(0.98, 0.97, 0.94)
const FUN: Array[Color] = [
	Color(1.0, 0.4, 0.55), Color(1.0, 0.8, 0.2), Color(0.3, 0.75, 1.0), Color(0.45, 0.85, 0.45),
	Color(1.0, 0.55, 0.2), Color(0.7, 0.45, 1.0),
]

var _floaters: Array[Node3D] = []
var _time: float = 0.0


func build() -> void:
	_rng.seed = 12
	_build_pool()
	_lane_rope(-9.0)
	_ring(Vector3(-14.0, 0.0, 4.5), FUN[0])
	_ring(Vector3(12.5, 0.0, -5.5), FUN[1])
	_duck(Vector3(-12.5, 0.0, -0.5))
	_beach_ball(Vector3(11.0, 0.0, 4.0))
	_slide(Vector3(-21.5, DECK_Y, -12.0))
	_lifeguard_chair(Vector3(19.8, DECK_Y, -3.0))
	for i in 4:
		_lounger(Vector3(5.0 + i * 3.0, DECK_Y, -12.6), FUN[i])
	_parasol(Vector3(6.5, DECK_Y, -14.6), FUN[0])
	_parasol(Vector3(12.5, DECK_Y, -14.6), FUN[2])
	_parasol(Vector3(-6.0, DECK_Y, -13.0), FUN[1])
	_palm(Vector3(-21.0, DECK_Y, 1.0), 0.3)
	_palm(Vector3(-25.0, DECK_Y, -6.0), 1.6)
	_palm(Vector3(23.5, DECK_Y, 2.5), 2.4)
	_palm(Vector3(19.5, DECK_Y, -17.0), 4.0)
	_palm(Vector3(-13.0, DECK_Y, -17.5), 5.1)


func _process(delta: float) -> void:
	_time += delta
	for i in _floaters.size():
		var floater := _floaters[i]
		floater.position.y = WATER_Y + sin(_time * 1.6 + i * 1.7) * 0.07
		floater.rotation.x = sin(_time * 1.3 + i) * 0.06
		floater.rotation.z = cos(_time * 1.1 + i * 2.0) * 0.06
		floater.rotation.y += delta * 0.12 * (1.0 if i % 2 == 0 else -1.0)


func _build_pool() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(POOL_HALF.x * 2.0 + 2.0, 80.0)
	var material := ShaderMaterial.new()
	material.shader = WATER_SHADER
	plane.material = material
	_instance(plane, Vector3(0.0, WATER_Y, 25.0 - POOL_HALF.y), self)
	# Plage autour du bassin (le bas de l'écran ne voit que de l'eau).
	var thickness := 1.4
	var deck_center_y := DECK_Y - thickness * 0.5
	_box(Vector3(120.0, thickness, 40.0), Vector3(0.0, deck_center_y, -POOL_HALF.y - 20.0), DECK)
	for side in [-1.0, 1.0]:
		_box(Vector3(40.0, thickness, 80.0), Vector3(side * (POOL_HALF.x + 20.0), deck_center_y, 25.0 - POOL_HALF.y), DECK)
	# Margelle blanche.
	_box(Vector3(POOL_HALF.x * 2.0 + 1.6, 0.25, 0.8), Vector3(0.0, DECK_Y + 0.05, -POOL_HALF.y - 0.4), COPING)
	for side in [-1.0, 1.0]:
		_box(Vector3(0.8, 0.25, 80.0), Vector3(side * (POOL_HALF.x + 0.4), DECK_Y + 0.05, 25.0 - POOL_HALF.y), COPING)
	# Parois carrelées du bassin, visibles juste au-dessus de l'eau.
	_box(Vector3(POOL_HALF.x * 2.0, 1.0, 0.1), Vector3(0.0, WATER_Y + 0.2, -POOL_HALF.y + 0.05), Color(0.6, 0.85, 0.95))
	for side in [-1.0, 1.0]:
		_box(Vector3(0.1, 1.0, 80.0), Vector3(side * (POOL_HALF.x - 0.05), WATER_Y + 0.2, 25.0 - POOL_HALF.y), Color(0.6, 0.85, 0.95))


## Ligne d'eau : flotteurs rouges et blancs tendus d'un bord à l'autre.
func _lane_rope(z: float) -> void:
	var count := 44
	for i in count:
		var x := -POOL_HALF.x + 0.4 + (POOL_HALF.x * 2.0 - 0.8) * i / float(count - 1)
		var color := Color(0.95, 0.25, 0.3) if (i / 4) % 2 == 0 else Color(0.98, 0.98, 0.98)
		_sphere(0.28, Vector3(x, WATER_Y + 0.05, z), color, self, Vector3(1.4, 0.9, 0.9))


func _floater(at: Vector3) -> Node3D:
	var node := _node(Vector3(at.x, WATER_Y, at.z), self, _rng.randf() * TAU)
	_floaters.append(node)
	return node


## Bouée gonflable à rayures.
func _ring(at: Vector3, color: Color) -> void:
	var root := _floater(at)
	_torus(0.7, 1.55, Vector3(0.0, 0.1, 0.0), color, root)
	for i in 4:
		var angle := TAU * i / 4.0
		var stripe := _cylinder(0.43, 0.43, 0.35, Vector3(cos(angle) * 1.12, 0.1, sin(angle) * 1.12), Color.WHITE, root, 12)
		stripe.rotation = Vector3(0.0, -angle, PI * 0.5)


## Canard en caoutchouc géant.
func _duck(at: Vector3) -> void:
	var root := _floater(at)
	var yellow := Color(1.0, 0.85, 0.2)
	_sphere(1.3, Vector3(0.0, 0.5, 0.0), yellow, root, Vector3(1.25, 0.75, 1.0))
	_sphere(0.55, Vector3(-1.3, 0.95, 0.0), yellow, root, Vector3(0.9, 0.8, 0.8))
	_sphere(0.8, Vector3(0.0, 1.55, 0.0), yellow, root)
	var beak := _sphere(0.42, Vector3(0.75, 1.45, 0.0), Color(1.0, 0.5, 0.15), root, Vector3(1.2, 0.45, 0.9))
	beak.rotation.z = -0.15
	for side in [-1.0, 1.0]:
		_sphere(0.14, Vector3(0.45, 1.8, side * 0.45), Color(0.1, 0.1, 0.15), root)


## Ballon de plage : fuseaux colorés sur une sphère blanche.
func _beach_ball(at: Vector3) -> void:
	var root := _floater(at)
	var ball := _node(Vector3(0.0, 0.75, 0.0), root)
	ball.rotation = Vector3(0.4, 0.0, 0.3)
	_sphere(0.9, Vector3.ZERO, Color(0.98, 0.98, 0.98), ball)
	for i in 3:
		var lune := _sphere(0.92, Vector3.ZERO, FUN[i * 2], ball, Vector3(0.36, 1.0, 1.0))
		lune.rotation.y = PI * i / 3.0
	for y in [-0.9, 0.9]:
		_cylinder(0.22, 0.22, 0.08, Vector3(0.0, y, 0.0), FUN[1], ball, 12)


## Toboggan : tour sur pilotis et goulotte courbe qui plonge dans le bassin.
func _slide(at: Vector3) -> void:
	var root := _node(at)
	var height := 7.0
	for x in [-1.0, 1.0]:
		for z in [-1.0, 1.0]:
			_cylinder(0.18, 0.18, height, Vector3(x * 1.3, height * 0.5, z * 1.3), Color(0.95, 0.95, 0.97), root, 8)
	_box(Vector3(3.2, 0.3, 3.2), Vector3(0.0, height, 0.0), FUN[2], root)
	_box(Vector3(3.2, 1.0, 0.12), Vector3(0.0, height + 0.6, -1.55), FUN[2].lightened(0.3), root)
	# Goulotte : courbe de Bézier vers l'eau.
	var p0 := Vector3(1.2, height, 0.8)
	var p1 := Vector3(5.0, height - 0.5, -1.0)
	var p2 := Vector3(4.0, 1.5, 7.0)
	var p3 := Vector3(9.0, WATER_Y - DECK_Y + 0.3, 6.5)
	var steps := 22
	var previous := p0
	for i in range(1, steps + 1):
		var t := i / float(steps)
		var u := 1.0 - t
		var point := p0 * u * u * u + p1 * 3.0 * u * u * t + p2 * 3.0 * u * t * t + p3 * t * t * t
		var segment := Node3D.new()
		root.add_child(segment)
		var middle := root.to_global((previous + point) * 0.5)
		segment.look_at_from_position(middle, middle + root.to_global(point) - root.to_global(previous), Vector3.UP)
		var length := previous.distance_to(point) + 0.08
		var color := FUN[1] if i % 2 == 0 else FUN[4]
		_box(Vector3(1.5, 0.15, length), Vector3.ZERO, color, segment)
		for side in [-1.0, 1.0]:
			_box(Vector3(0.15, 0.5, length), Vector3(side * 0.75, 0.2, 0.0), color, segment)
		previous = point


func _lifeguard_chair(at: Vector3) -> void:
	var root := _node(at, self, -0.5)
	var white := Color(0.97, 0.97, 0.97)
	for x in [-0.9, 0.9]:
		for z in [-0.9, 0.9]:
			var leg := _box(Vector3(0.22, 4.4, 0.22), Vector3(x, 2.1, z), white, root)
			leg.rotation = Vector3(-z * 0.08, 0.0, x * 0.08)
	_box(Vector3(1.8, 0.2, 1.6), Vector3(0.0, 4.2, 0.0), FUN[0], root)
	_box(Vector3(1.8, 1.4, 0.2), Vector3(0.0, 4.95, -0.75), FUN[0], root)
	for i in 4:
		_box(Vector3(1.7, 0.1, 0.3), Vector3(0.0, 0.8 + i * 0.85, 1.05), white, root)
	# Parasol au-dessus du siège.
	_cylinder(0.06, 0.06, 2.2, Vector3(0.0, 5.6, -0.6), white, root, 6)
	_cylinder(0.05, 1.5, 0.6, Vector3(0.0, 6.8, -0.6), FUN[0], root, 12)


func _lounger(at: Vector3, color: Color) -> void:
	var root := _node(at, self, PI)
	_box(Vector3(1.1, 0.12, 2.6), Vector3(0.0, 0.45, 0.3), Color(0.97, 0.97, 0.97), root)
	var back := _box(Vector3(1.1, 0.12, 1.2), Vector3(0.0, 0.85, -1.35), Color(0.97, 0.97, 0.97), root)
	back.rotation.x = -0.7
	_box(Vector3(0.95, 0.06, 2.4), Vector3(0.0, 0.53, 0.35), color, root)
	_box(Vector3(0.6, 0.12, 1.1), Vector3(0.1, 0.6, 0.6), color.lightened(0.4), root).rotation.y = 0.3
	for x in [-0.45, 0.45]:
		for z in [-0.8, 1.4]:
			_box(Vector3(0.1, 0.45, 0.1), Vector3(x, 0.22, z), Color(0.7, 0.7, 0.75), root)


func _parasol(at: Vector3, color: Color) -> void:
	var root := _node(at)
	_cylinder(0.08, 0.08, 4.0, Vector3(0.0, 2.0, 0.0), Color(0.95, 0.95, 0.95), root, 6)
	var canopy := _node(Vector3(0.0, 4.1, 0.0), root)
	canopy.rotation.x = 0.12
	_cylinder(0.05, 2.4, 0.8, Vector3.ZERO, color, canopy, 16)
	_cylinder(0.05, 1.1, 0.38, Vector3(0.0, 0.22, 0.0), Color.WHITE, canopy, 16)
	for i in 16:
		var angle := TAU * i / 16.0
		_sphere(0.2, Vector3(cos(angle) * 2.35, -0.42, sin(angle) * 2.35), color if i % 2 == 0 else Color.WHITE, canopy)
	_sphere(0.12, Vector3(0.0, 0.45, 0.0), color, canopy)


## Palmier : tronc courbé en anneaux et palmes retombantes.
func _palm(at: Vector3, yaw: float) -> void:
	var root := _node(at, self, yaw)
	var trunk := Color(0.62, 0.45, 0.3)
	var top := Vector3.ZERO
	for i in 9:
		var ring := _cylinder(0.32 - i * 0.015, 0.38 - i * 0.015, 0.75, top + Vector3(0.0, 0.37, 0.0),
			trunk if i % 2 == 0 else trunk.lightened(0.12), root, 10)
		ring.rotation.z = -0.05 * i
		top += Vector3(0.09 * i * 0.4, 0.72, 0.0)
	_sphere(0.35, top + Vector3(0.0, 0.1, 0.0), Color(0.45, 0.32, 0.2), root)
	for i in 7:
		var leaf := _node(top + Vector3(0.0, 0.15, 0.0), root, TAU * i / 7.0 + _rng.randf_range(-0.2, 0.2))
		leaf.rotation.x = 0.0
		var blade := _box(Vector3(0.9, 0.08, 3.2), Vector3(0.0, -0.45, 1.5), Color(0.3, 0.7, 0.35).lerp(Color(0.45, 0.8, 0.3), _rng.randf()), leaf)
		blade.rotation.x = 0.4
		var tip := _box(Vector3(0.6, 0.07, 1.6), Vector3(0.0, -1.4, 3.6), Color(0.28, 0.62, 0.3), leaf)
		tip.rotation.x = 0.85
