class_name SumoJoustScenery
extends SceneryKit
## Compléments du décor de la « Joute sur la banquise » : neige qui tombe, manchots qui se
## dandinent sur les blocs de glace voisins, et un igloo. (Banquises, icebergs et nuages sont
## posés dans la scène.)

const FLOE_TOP: float = -0.82
const BLACK := Color(0.12, 0.13, 0.18)
const ORANGE := Color(1.0, 0.6, 0.15)

var _penguins: Array[Node3D] = []
var _time: float = 0.0


func build() -> void:
	_rng.seed = 8
	_snowfall()
	_penguin(Vector3(-13.0, FLOE_TOP, 7.0), 0.6)
	_penguin(Vector3(-18.6, FLOE_TOP, -4.4), 0.5)
	_penguin(Vector3(-17.4, FLOE_TOP, -3.6), -0.3, 0.7)
	_penguin(Vector3(18.6, FLOE_TOP, -6.6), -0.6)
	_igloo(Vector3(13.5, FLOE_TOP - 0.05, 4.8), -0.6)


func _process(delta: float) -> void:
	_time += delta
	for i in _penguins.size():
		var penguin := _penguins[i]
		var phase := _time * 5.0 + i * 1.9
		# Dandinement, et de temps en temps un petit tour sur soi-même.
		penguin.rotation.z = sin(phase) * 0.12
		penguin.position.y = penguin.get_meta(&"base_y") + absf(sin(phase)) * 0.05
		if fmod(_time + i * 2.3, 6.0) < delta:
			var tween := penguin.create_tween()
			tween.tween_property(penguin, ^"rotation:y", penguin.rotation.y + _rng.randf_range(-1.5, 1.5), 0.6)


## Flocons qui tombent doucement sur toute la zone visible.
func _snowfall() -> void:
	var particles := GPUParticles3D.new()
	particles.amount = 450
	particles.lifetime = 6.0
	particles.preprocess = 6.0
	particles.position = Vector3(0.0, 8.0, -4.0)
	particles.visibility_aabb = AABB(Vector3(-40.0, -25.0, -30.0), Vector3(80.0, 30.0, 60.0))
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(30.0, 0.5, 22.0)
	process.direction = Vector3(0.3, -1.0, 0.0)
	process.spread = 12.0
	process.initial_velocity_min = 1.2
	process.initial_velocity_max = 2.0
	process.gravity = Vector3(0.0, -0.3, 0.0)
	process.scale_min = 0.8
	process.scale_max = 1.2
	particles.process_material = process
	var flake := SphereMesh.new()
	flake.radius = 0.06
	flake.height = 0.12
	flake.radial_segments = 6
	flake.rings = 3
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(1.0, 1.0, 1.0, 0.9)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flake.material = material
	particles.draw_pass_1 = flake
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(particles)


func _penguin(at: Vector3, yaw: float, size: float = 1.0) -> void:
	var root := _node(at, self, yaw)
	root.scale = Vector3.ONE * size
	root.set_meta(&"base_y", at.y)
	_sphere(0.42, Vector3(0.0, 0.55, 0.0), BLACK, root, Vector3(1.0, 1.35, 0.9))
	_sphere(0.36, Vector3(0.0, 0.5, 0.12), Color(0.97, 0.97, 0.97), root, Vector3(0.9, 1.25, 0.8))
	_sphere(0.28, Vector3(0.0, 1.18, 0.02), BLACK, root)
	for side in [-1.0, 1.0]:
		_sphere(0.07, Vector3(side * 0.11, 1.24, 0.22), Color.WHITE, root)
		_sphere(0.035, Vector3(side * 0.11, 1.24, 0.27), BLACK, root)
		var flipper := _box(Vector3(0.08, 0.5, 0.22), Vector3(side * 0.42, 0.6, 0.0), BLACK, root)
		flipper.rotation.z = side * 0.35
		_sphere(0.12, Vector3(side * 0.14, 0.04, 0.12), ORANGE, root, Vector3(1.0, 0.35, 1.5))
	var beak := _cylinder(0.0, 0.09, 0.25, Vector3(0.0, 1.13, 0.3), ORANGE, root, 6)
	beak.rotation.x = PI * 0.5
	_penguins.append(root)


func _igloo(at: Vector3, yaw: float) -> void:
	var root := _node(at, self, yaw)
	root.scale = Vector3.ONE * 0.75
	var snow := Color(0.96, 0.98, 1.0)
	var dome := SphereMesh.new()
	dome.radius = 1.9
	dome.height = 1.9
	dome.is_hemisphere = true
	dome.material = _material(snow)
	_instance(dome, Vector3.ZERO, root)
	for i in 3:
		var ring := _torus(1.85 - i * 0.45 - 0.03, 1.85 - i * 0.45 + 0.02, Vector3(0.0, 0.45 + i * 0.5, 0.0), Color(0.75, 0.86, 0.95), root)
		ring.scale = Vector3(1.0, 0.25, 1.0)
	var tunnel := _cylinder(0.75, 0.75, 1.2, Vector3(0.0, 0.0, 1.8), snow, root, 16)
	tunnel.rotation.x = PI * 0.5
	var door := _cylinder(0.5, 0.5, 0.05, Vector3(0.0, 0.1, 2.41), Color(0.2, 0.25, 0.35), root, 16)
	door.rotation.x = PI * 0.5
	door.scale = Vector3(1.0, 1.0, 1.3)
