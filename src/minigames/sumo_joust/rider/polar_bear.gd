class_name PolarBear
extends Node3D
## Monture de la joute, construite en code (aucun modèle externe) : ours polaire dodu,
## panda, ou manchot géant qui glisse sur le ventre ([member species], cosmétique choisi
## dans la garde-robe, voir [enum Cosmetics.Mount]).
##
## Regarde vers -z (comme le cavalier). Le dos culmine vers y = 1,2 pour que le cavalier
## (assis à y ≈ 1) repose dessus. Les pattes marchent selon la vitesse réelle du nœud,
## calculée à partir de sa position : ça marche aussi chez les clients (position répliquée).

const FUR := Color(0.97, 0.95, 0.88)
const FUR_SHADE := Color(0.88, 0.86, 0.8)
const DARK := Color(0.08, 0.08, 0.1)
const PAD := Color(0.32, 0.3, 0.33)
const INNER_EAR := Color(0.95, 0.68, 0.7)
const TRIM := Color(1.0, 0.8, 0.3)
const PANDA_BLACK := Color(0.12, 0.12, 0.14)
const PENGUIN_BACK := Color(0.14, 0.15, 0.22)
const PENGUIN_BEAK := Color(1.0, 0.6, 0.15)
## Vitesse (m/s) à laquelle l'animation de marche atteint sa pleine amplitude.
const FULL_STRIDE_SPEED: float = 6.0
const STRIDE_FREQUENCY: float = 1.9

## Espèce ([enum Cosmetics.Mount]) ; à choisir avant l'entrée dans l'arbre.
var species: int = Cosmetics.Mount.POLAR_BEAR

var _legs: Array[Node3D] = []
var _body: Node3D
var _head: Node3D
var _tail: MeshInstance3D
var _collar_material := StandardMaterial3D.new()
var _phase: float = 0.0
var _speed: float = 0.0
var _previous_position := Vector3.INF
var _time: float = 0.0
var _tail_y: float = 0.86


func _ready() -> void:
	if species == Cosmetics.Mount.PENGUIN:
		_build_penguin()
	else:
		_build_bear(species == Cosmetics.Mount.PANDA)


func _build_bear(panda: bool) -> void:
	var fur := _material(FUR, 0.85)
	fur.rim_enabled = true
	fur.rim = 0.35
	fur.rim_tint = 0.2
	var shade := _material(FUR_SHADE, 0.9)
	var dark := _material(DARK, 0.35)
	var pad := _material(PAD, 0.8)
	# Panda : épaules, pattes, oreilles et tour des yeux noirs.
	var patch := _material(PANDA_BLACK, 0.8) if panda else fur

	# Corps : un gros œuf allongé, plus une bosse d'épaules (le garrot des ours).
	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)
	_sphere(0.5, Vector3(0.0, 0.76, 0.15), Vector3(1.0, 0.88, 1.6), fur, _body)
	_sphere(0.42, Vector3(0.0, 0.86, -0.38), Vector3(1.05, 0.95, 1.0), patch, _body)
	_tail = _sphere(0.11, Vector3(0.0, 0.86, 0.95), Vector3.ONE, fur, _body)
	# Couverture de selle drapée sur le dos (couleur du joueur), tenue par une sangle dorée :
	# des ovales un peu plus larges que le corps, qui n'en dépassent qu'au milieu.
	_sphere(0.5, Vector3(0.0, 0.79, 0.14), Vector3(1.06, 0.93, 0.78), _collar_material, _body)
	_sphere(0.5, Vector3(0.0, 0.79, 0.14), Vector3(1.08, 0.95, 0.14), _material(TRIM, 0.4), _body)
	# Collier assorti.
	var collar := TorusMesh.new()
	collar.inner_radius = 0.3
	collar.outer_radius = 0.38
	collar.material = _collar_material
	var collar_instance := _instance(collar, Vector3(0.0, 0.95, -0.66), _body)
	collar_instance.rotation.x = deg_to_rad(70.0)
	collar_instance.scale = Vector3(1.05, 1.0, 1.15)

	# Tête : ronde, museau crème plus foncé, truffe et yeux noirs, petites oreilles rondes.
	_head = Node3D.new()
	_head.name = "Head"
	_head.position = Vector3(0.0, 1.05, -0.82)
	_body.add_child(_head)
	_sphere(0.3, Vector3.ZERO, Vector3(1.0, 0.92, 1.05), fur, _head)
	_sphere(0.17, Vector3(0.0, -0.07, -0.27), Vector3(1.0, 0.78, 1.15), shade, _head)
	_sphere(0.065, Vector3(0.0, -0.02, -0.46), Vector3(1.3, 0.9, 1.0), dark, _head)
	for side in [-1.0, 1.0]:
		if panda:
			var spot := _sphere(0.085, Vector3(side * 0.12, 0.05, -0.21), Vector3(1.0, 1.35, 0.6), patch, _head)
			spot.rotation.z = side * 0.5
			_sphere(0.022, Vector3(side * 0.11, 0.09, -0.29), Vector3.ONE, _material(Color.WHITE, 0.3), _head)
		_sphere(0.042, Vector3(side * 0.12, 0.07, -0.25), Vector3.ONE, dark, _head)
		var ear := _sphere(0.1, Vector3(side * 0.2, 0.23, 0.02), Vector3(1.0, 1.0, 0.6), patch, _head)
		_sphere(0.06, Vector3(0.0, 0.0, -0.06), Vector3(1.0, 1.0, 0.5), _material(INNER_EAR, 0.8), ear)

	# Pattes : un pivot à la hanche (pour balancer) avec la patte et le coussinet.
	for spot in [Vector3(-0.3, 0.55, -0.42), Vector3(0.3, 0.55, -0.42), Vector3(-0.3, 0.55, 0.62), Vector3(0.3, 0.55, 0.62)]:
		var hip := Node3D.new()
		hip.position = spot
		add_child(hip)
		var leg := CapsuleMesh.new()
		leg.radius = 0.17
		leg.height = 0.62
		leg.material = patch
		_instance(leg, Vector3(0.0, -0.26, 0.0), hip)
		_sphere(0.2, Vector3(0.0, -0.5, -0.05), Vector3(1.0, 0.5, 1.25), patch, hip)
		_sphere(0.12, Vector3(0.0, -0.56, -0.02), Vector3(1.0, 0.3, 1.1), pad, hip)
		_legs.append(hip)


## Manchot géant couché sur le ventre (il « glisse ») : dos sombre, ventre blanc, nageoires
## qui pagaient et pieds orange à l'arrière. Mêmes repères que l'ours (dos vers y ≈ 1,1).
func _build_penguin() -> void:
	var back := _material(PENGUIN_BACK, 0.45)
	back.rim_enabled = true
	back.rim = 0.4
	var belly := _material(Color(0.97, 0.96, 0.93), 0.7)
	var beak := _material(PENGUIN_BEAK, 0.5)
	var dark := _material(DARK, 0.3)

	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)
	_sphere(0.55, Vector3(0.0, 0.6, 0.05), Vector3(0.95, 0.68, 1.55), belly, _body)
	_sphere(0.55, Vector3(0.0, 0.7, 0.08), Vector3(0.98, 0.72, 1.5), back, _body)
	_tail = _sphere(0.12, Vector3(0.0, 0.62, 0.9), Vector3(1.2, 0.5, 1.4), back, _body)
	_tail_y = 0.62
	# Couverture de selle et sangle, comme sur l'ours.
	_sphere(0.55, Vector3(0.0, 0.72, 0.08), Vector3(1.02, 0.76, 0.7), _collar_material, _body)
	_sphere(0.55, Vector3(0.0, 0.72, 0.08), Vector3(1.04, 0.78, 0.12), _material(TRIM, 0.4), _body)
	# Écharpe à la couleur du joueur.
	var scarf := TorusMesh.new()
	scarf.inner_radius = 0.26
	scarf.outer_radius = 0.36
	scarf.material = _collar_material
	var scarf_instance := _instance(scarf, Vector3(0.0, 0.88, -0.72), _body)
	scarf_instance.rotation.x = deg_to_rad(65.0)

	# Tête tendue vers l'avant, joues blanches, bec orange, gros yeux.
	_head = Node3D.new()
	_head.name = "Head"
	_head.position = Vector3(0.0, 1.02, -0.88)
	_body.add_child(_head)
	_sphere(0.3, Vector3.ZERO, Vector3(1.0, 0.95, 1.05), back, _head)
	for side in [-1.0, 1.0]:
		_sphere(0.13, Vector3(side * 0.15, -0.02, -0.2), Vector3(0.8, 1.0, 0.6), belly, _head)
		_sphere(0.05, Vector3(side * 0.13, 0.02, -0.27), Vector3.ONE, dark, _head)
		_sphere(0.018, Vector3(side * 0.12, 0.04, -0.315), Vector3.ONE, _material(Color.WHITE, 0.3), _head)
	var bill := CylinderMesh.new()
	bill.top_radius = 0.0
	bill.bottom_radius = 0.08
	bill.height = 0.22
	bill.material = beak
	var bill_instance := _instance(bill, Vector3(0.0, -0.06, -0.36), _head)
	bill_instance.rotation.x = -PI * 0.5
	bill_instance.scale = Vector3(1.3, 1.0, 0.7)

	# « Pattes » animées : nageoires (avant) puis pieds (arrière), dans l'ordre de l'ours.
	for spot in [Vector3(-0.5, 0.62, -0.3), Vector3(0.5, 0.62, -0.3), Vector3(-0.2, 0.42, 0.82), Vector3(0.2, 0.42, 0.82)]:
		var hip := Node3D.new()
		hip.position = spot
		add_child(hip)
		if spot.z < 0.0:
			var flipper := _sphere(0.2, Vector3(signf(spot.x) * 0.12, -0.1, 0.05), Vector3(0.22, 0.9, 1.5), back, hip)
			flipper.rotation.z = signf(spot.x) * 0.5
		else:
			_sphere(0.14, Vector3(0.0, -0.08, 0.14), Vector3(1.1, 0.35, 1.5), beak, hip)
		_legs.append(hip)


## Couleur du joueur (couverture de selle et collier).
func set_player_color(color: Color) -> void:
	_collar_material.albedo_color = color
	_collar_material.roughness = 0.5


func _process(delta: float) -> void:
	_time += delta
	if _previous_position.is_finite() and delta > 0.0:
		var moved := global_position - _previous_position
		moved.y = 0.0
		_speed = lerpf(_speed, moved.length() / delta, minf(delta * 10.0, 1.0))
	_previous_position = global_position
	var stride := clampf(_speed / FULL_STRIDE_SPEED, 0.0, 1.0)
	_phase += delta * TAU * STRIDE_FREQUENCY * (0.6 + stride * 1.2)
	# Pas en diagonale (avant gauche + arrière droit, puis l'inverse), comme un vrai quadrupède.
	var swing := sin(_phase) * 0.7 * stride
	_legs[0].rotation.x = swing
	_legs[3].rotation.x = swing
	_legs[1].rotation.x = -swing
	_legs[2].rotation.x = -swing
	# Le corps rebondit à chaque pas ; à l'arrêt, il respire doucement.
	var breathe := sin(_time * 2.2) * 0.015 * (1.0 - stride)
	_body.position.y = absf(sin(_phase)) * 0.06 * stride + breathe
	_body.scale = Vector3(1.0 + breathe, 1.0 + breathe * 1.5, 1.0)
	_head.rotation.x = sin(_phase * 2.0) * 0.06 * stride + sin(_time * 1.3) * 0.04 * (1.0 - stride)
	_head.rotation.z = sin(_time * 0.9) * 0.05 * (1.0 - stride)
	_tail.position.y = _tail_y + sin(_time * 6.0) * 0.02


func _sphere(radius: float, at: Vector3, squash: Vector3, material: Material, parent: Node3D) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 24
	mesh.rings = 12
	mesh.material = material
	var instance := _instance(mesh, at, parent)
	instance.scale = squash
	return instance


func _instance(mesh: Mesh, at: Vector3, parent: Node3D) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	parent.add_child(instance)
	return instance


func _material(color: Color, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	return material
