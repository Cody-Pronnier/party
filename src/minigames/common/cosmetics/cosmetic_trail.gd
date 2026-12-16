class_name CosmeticTrail
extends Node3D
## Traînée cosmétique : particules laissées derrière le personnage quand il se déplace.
##
## La vitesse est calculée à partir de la position globale du nœud : ça marche partout
## (joueurs, bots, clients — position répliquée) sans rien demander au mini-jeu. À l'arrêt
## (portraits, podium), rien n'est émis.

## Vitesse (m/s) à partir de laquelle la traînée apparaît.
const MIN_SPEED: float = 1.2

var _particles: CPUParticles3D
var _previous := Vector3.INF
var _speed: float = 0.0


## Traînée [param trail] ([enum Cosmetics.Trail]) ; null pour « aucune ».
static func create(trail: int, color: Color) -> CosmeticTrail:
	if trail <= Cosmetics.Trail.NONE or trail >= Cosmetics.count(Cosmetics.Kind.TRAIL):
		return null
	var node := CosmeticTrail.new()
	node.name = "Trail"
	node._build(trail, color)
	return node


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	if _previous.is_finite():
		var moved := global_position - _previous
		_speed = lerpf(_speed, moved.length() / delta, minf(delta * 8.0, 1.0))
	_previous = global_position
	_particles.emitting = _speed > MIN_SPEED and is_visible_in_tree()


func _build(trail: int, color: Color) -> void:
	_particles = CPUParticles3D.new()
	_particles.local_coords = false
	_particles.emitting = false
	_particles.position.y = 0.15
	_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_particles.emission_sphere_radius = 0.15
	_particles.direction = Vector3.UP
	_particles.spread = 40.0
	_particles.gravity = Vector3.ZERO
	_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var mesh: PrimitiveMesh = SphereMesh.new()
	(mesh as SphereMesh).radial_segments = 8
	(mesh as SphereMesh).rings = 4
	var fade := Gradient.new()
	match trail:
		Cosmetics.Trail.DUST:
			_set_sphere(mesh, 0.055)
			_particles.amount = 18
			_particles.lifetime = 0.6
			_particles.initial_velocity_min = 0.3
			_particles.initial_velocity_max = 0.7
			_particles.scale_amount_min = 0.8
			_particles.scale_amount_max = 1.2
			_particles.scale_amount_curve = _curve([1.0, 1.6, 0.2])
			material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
			fade = _gradient([Color(0.92, 0.88, 0.8, 0.8), Color(0.85, 0.82, 0.76, 0.0)])
		Cosmetics.Trail.CONFETTI:
			mesh = BoxMesh.new()
			(mesh as BoxMesh).size = Vector3(0.09, 0.02, 0.06)
			_particles.amount = 30
			_particles.lifetime = 0.9
			_particles.position.y = 0.6
			_particles.initial_velocity_min = 1.0
			_particles.initial_velocity_max = 2.0
			_particles.spread = 70.0
			_particles.gravity = Vector3(0.0, -4.0, 0.0)
			_particles.angular_velocity_min = -360.0
			_particles.angular_velocity_max = 360.0
			_particles.particle_flag_rotate_y = true
			_particles.color_initial_ramp = _gradient([Color(1.0, 0.3, 0.4), Color(1.0, 0.85, 0.2),
					Color(0.3, 0.85, 0.45), Color(0.3, 0.6, 1.0), Color(0.8, 0.4, 1.0)])
			fade = _gradient([Color.WHITE, Color.WHITE, Color(1, 1, 1, 0)])
		Cosmetics.Trail.SPARKLES:
			_set_sphere(mesh, 0.075)
			_particles.amount = 36
			_particles.lifetime = 0.7
			_particles.position.y = 0.5
			_particles.emission_sphere_radius = 0.35
			_particles.initial_velocity_min = 0.1
			_particles.initial_velocity_max = 0.4
			_particles.scale_amount_curve = _curve([0.2, 1.4, 0.0])
			fade = _gradient([Color(1.0, 0.95, 0.6), Color(1.0, 0.8, 0.3), Color(1.0, 1.0, 1.0, 0.0)])
		Cosmetics.Trail.BUBBLES:
			_set_sphere(mesh, 0.08)
			_particles.amount = 16
			_particles.lifetime = 1.2
			_particles.position.y = 0.3
			_particles.initial_velocity_min = 0.4
			_particles.initial_velocity_max = 0.9
			_particles.spread = 20.0
			_particles.gravity = Vector3(0.0, 0.6, 0.0)
			_particles.scale_amount_min = 0.6
			_particles.scale_amount_max = 1.5
			material.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
			material.rim_enabled = true
			material.rim = 1.0
			material.metallic_specular = 1.0
			material.roughness = 0.05
			fade = _gradient([Color(0.7, 0.9, 1.0, 0.55), Color(0.75, 0.95, 1.0, 0.0)])
		Cosmetics.Trail.RAINBOW:
			_set_sphere(mesh, 0.11)
			_particles.amount = 40
			_particles.lifetime = 0.8
			_particles.position.y = 0.45
			_particles.emission_sphere_radius = 0.05
			_particles.initial_velocity_min = 0.0
			_particles.initial_velocity_max = 0.1
			_particles.scale_amount_curve = _curve([1.0, 0.8, 0.0])
			_particles.color_initial_ramp = _gradient([Color(1.0, 0.25, 0.3), Color(1.0, 0.6, 0.2),
					Color(1.0, 0.95, 0.3), Color(0.3, 0.9, 0.4), Color(0.3, 0.55, 1.0), Color(0.7, 0.35, 1.0)])
			fade = _gradient([Color.WHITE, Color(1, 1, 1, 0.0)])
		Cosmetics.Trail.WISPS:
			_set_sphere(mesh, 0.12)
			_particles.amount = 22
			_particles.lifetime = 1.0
			_particles.position.y = 0.4
			_particles.initial_velocity_min = 0.2
			_particles.initial_velocity_max = 0.5
			_particles.gravity = Vector3(0.0, 0.8, 0.0)
			_particles.scale_amount_curve = _curve([0.4, 1.2, 0.1])
			var ghost := color.lerp(Color(0.75, 0.95, 1.0), 0.6)
			fade = _gradient([Color(ghost, 0.0), Color(ghost, 0.6), Color(ghost.lightened(0.4), 0.0)])
	_particles.color_ramp = fade
	mesh.material = material
	_particles.mesh = mesh
	add_child(_particles)


static func _set_sphere(mesh: PrimitiveMesh, radius: float) -> void:
	(mesh as SphereMesh).radius = radius
	(mesh as SphereMesh).height = radius * 2.0


## Dégradé à pas réguliers.
static func _gradient(colors: Array[Color]) -> Gradient:
	var offsets := PackedFloat32Array()
	var values := PackedColorArray()
	for i in colors.size():
		offsets.append(float(i) / maxf(colors.size() - 1, 1))
		values.append(colors[i])
	var gradient := Gradient.new()
	gradient.offsets = offsets
	gradient.colors = values
	return gradient


## Courbe à pas réguliers (pour la taille au cours de la vie).
static func _curve(values: Array[float]) -> Curve:
	var curve := Curve.new()
	curve.max_value = 2.0
	for i in values.size():
		curve.add_point(Vector2(float(i) / maxf(values.size() - 1, 1), values[i]))
	return curve
