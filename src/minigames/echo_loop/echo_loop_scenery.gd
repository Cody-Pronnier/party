class_name EchoLoopScenery
extends Node3D
## Décor d'« Échos » (purement visuel, identique sur tous les pairs) : l'arène est un éclat de roche
## qui flotte dans l'espace. Ciel étoilé et nébuleuses, astéroïdes qui dérivent, planète à anneau,
## poussière d'étoiles et anneaux lumineux qui pulsent à chaque nouvelle boucle ([method pulse]).

const ROCK_COLOR := Color(0.25, 0.18, 0.42)
const CRYSTAL_COLOR := Color(0.35, 0.9, 1.0)
const RING_COLOR := Color(0.45, 0.75, 1.0)
const RING_RADII: Array[float] = [10.6, 12.6, 14.6]
## Astéroïdes : position, taille.
const ASTEROIDS: Array[Vector4] = [
	Vector4(-17.0, -3.0, -2.5, 1.3), Vector4(-13.5, -5.0, 4.5, 0.9), Vector4(-22.0, -8.0, -15.0, 1.8),
	Vector4(15.0, -4.0, 4.0, 1.1), Vector4(17.5, -6.0, -6.0, 1.6), Vector4(11.0, -9.0, -16.0, 0.8),
	Vector4(-6.0, -10.0, -19.0, 1.2), Vector4(26.0, -12.0, -20.0, 1.4), Vector4(-28.0, -14.0, -2.0, 1.1),
]

var _rng := RandomNumberGenerator.new()
var _rock_material := StandardMaterial3D.new()
var _rings: Array[MeshInstance3D] = []
var _ring_material := StandardMaterial3D.new()
var _asteroids: Array[Node3D] = []
var _spins: Array[Vector3] = []
var _time: float = 0.0


func build(arena_half: Vector2, environment: Environment) -> void:
	_rng.seed = 12
	_rock_material.albedo_color = ROCK_COLOR
	_rock_material.roughness = 0.9
	_build_sky(environment)
	_build_underside(arena_half)
	_build_rings()
	for data in ASTEROIDS:
		_add_asteroid(Vector3(data.x, data.y, data.z), data.w)
	_build_planet(Vector3(38.0, -34.0, -36.0), 8.5)
	add_child(_stardust())


## Pulsation des anneaux : appelée à chaque nouvelle boucle.
func pulse() -> void:
	for i in _rings.size():
		var ring := _rings[i]
		var tween := ring.create_tween()
		tween.tween_interval(i * 0.12)
		tween.tween_property(ring, ^"scale", Vector3(1.08, 1.0, 1.08), 0.12).set_trans(Tween.TRANS_SINE)
		tween.tween_property(ring, ^"scale", Vector3.ONE, 0.6).set_trans(Tween.TRANS_SINE)
	var glow := create_tween()
	glow.tween_property(_ring_material, ^"emission_energy_multiplier", 4.0, 0.12)
	glow.tween_property(_ring_material, ^"emission_energy_multiplier", 1.2, 0.9)


func _process(delta: float) -> void:
	_time += delta
	for i in _asteroids.size():
		var asteroid := _asteroids[i]
		asteroid.rotate_object_local(_spins[i].normalized(), _spins[i].length() * delta)
		asteroid.position.y = ASTEROIDS[i].y + sin(_time * 0.5 + i * 1.7) * 0.35
	for i in _rings.size():
		_rings[i].rotation.y += delta * (0.05 if i % 2 == 0 else -0.04)


func _build_sky(environment: Environment) -> void:
	var material := ShaderMaterial.new()
	material.shader = preload("res://src/minigames/echo_loop/echo_space.gdshader")
	var sky := Sky.new()
	sky.sky_material = material
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	environment.sky = sky
	environment.background_mode = Environment.BG_SKY


## Dessous de l'arène : blocs de roche de plus en plus étroits et cristaux qui pendent.
func _build_underside(arena_half: Vector2) -> void:
	var layers := [
		[Vector2(arena_half.x + 0.7, arena_half.y + 0.7), -0.9, 1.0],
		[Vector2(arena_half.x * 0.85, arena_half.y * 0.85), -2.0, 1.4],
		[Vector2(arena_half.x * 0.6, arena_half.y * 0.6), -3.4, 1.6],
		[Vector2(arena_half.x * 0.32, arena_half.y * 0.32), -5.0, 1.8],
		[Vector2(arena_half.x * 0.12, arena_half.y * 0.14), -6.6, 1.6],
	]
	for layer in layers:
		var half: Vector2 = layer[0]
		var box := BoxMesh.new()
		box.size = Vector3(half.x * 2.0, layer[2], half.y * 2.0)
		box.material = _rock_material
		var block := MeshInstance3D.new()
		block.mesh = box
		block.position = Vector3(_rng.randf_range(-0.4, 0.4), layer[1], _rng.randf_range(-0.3, 0.3))
		block.rotation.y = _rng.randf_range(-0.06, 0.06)
		add_child(block)
	# Rochers accrochés aux flancs.
	for i in 16:
		var angle := TAU * i / 16.0 + _rng.randf_range(-0.15, 0.15)
		var at := Vector3(cos(angle) * (arena_half.x + 0.6), _rng.randf_range(-2.2, -1.0), sin(angle) * (arena_half.y + 0.6))
		var rock := _rock(_rng.randf_range(0.7, 1.2))
		rock.position = at
		add_child(rock)
	var crystal_material := StandardMaterial3D.new()
	crystal_material.albedo_color = CRYSTAL_COLOR
	crystal_material.emission_enabled = true
	crystal_material.emission = CRYSTAL_COLOR
	crystal_material.emission_energy_multiplier = 1.8
	crystal_material.roughness = 0.2
	for i in 14:
		var angle := _rng.randf() * TAU
		var reach := _rng.randf_range(0.35, 0.8)
		var depth := lerpf(-1.4, -5.5, 1.0 - reach)
		var cone := CylinderMesh.new()
		cone.top_radius = _rng.randf_range(0.25, 0.45)
		cone.bottom_radius = 0.0
		cone.height = _rng.randf_range(1.0, 2.2)
		cone.radial_segments = 5
		cone.rings = 1
		cone.material = crystal_material
		var crystal := MeshInstance3D.new()
		crystal.mesh = cone
		crystal.position = Vector3(cos(angle) * arena_half.x * reach, depth - cone.height * 0.5, sin(angle) * arena_half.y * reach)
		crystal.rotation = Vector3(_rng.randf_range(-0.3, 0.3), _rng.randf() * TAU, _rng.randf_range(-0.3, 0.3))
		crystal.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(crystal)


## Anneaux lumineux sous l'arène, étirés comme elle.
func _build_rings() -> void:
	_ring_material.albedo_color = Color(RING_COLOR, 0.55)
	_ring_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_material.emission_enabled = true
	_ring_material.emission = RING_COLOR
	_ring_material.emission_energy_multiplier = 1.2
	for i in RING_RADII.size():
		var radius := RING_RADII[i]
		var torus := TorusMesh.new()
		torus.inner_radius = radius - 0.09
		torus.outer_radius = radius + 0.09
		torus.rings = 96
		torus.ring_segments = 6
		torus.material = _ring_material
		var holder := Node3D.new()
		holder.position.y = -1.6 - i * 1.3
		var ring := MeshInstance3D.new()
		ring.mesh = torus
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(ring)
		holder.scale = Vector3(1.0, 1.0, 0.72)
		add_child(holder)
		_rings.append(ring)


func _add_asteroid(at: Vector3, size: float) -> void:
	var root := Node3D.new()
	root.position = at
	var body := _rock(size)
	body.position = Vector3.ZERO
	root.add_child(body)
	for i in 2:
		var chunk := _rock(size * _rng.randf_range(0.35, 0.5))
		chunk.position = Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-0.6, 0.6), _rng.randf_range(-1.0, 1.0)).normalized() * size * 0.9
		root.add_child(chunk)
	add_child(root)
	_asteroids.append(root)
	_spins.append(Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0), _rng.randf_range(-1.0, 1.0)).normalized() * _rng.randf_range(0.1, 0.3))


func _build_planet(at: Vector3, radius: float) -> void:
	var root := Node3D.new()
	root.position = at
	add_child(root)
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.62, 0.32, 0.62)
	material.roughness = 1.0
	material.emission_enabled = false
	material.emission = Color(0.5, 0.15, 0.45)
	material.emission_energy_multiplier = 0.5
	material.rim_enabled = true
	material.rim = 1.0
	material.rim_tint = 0.6
	sphere.material = material
	var planet := MeshInstance3D.new()
	planet.mesh = sphere
	planet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(planet)
	var band := TorusMesh.new()
	band.inner_radius = radius * 1.35
	band.outer_radius = radius * 1.75
	band.rings = 64
	band.ring_segments = 4
	var band_material := StandardMaterial3D.new()
	band_material.albedo_color = Color(0.95, 0.75, 0.5, 0.55)
	band_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	band_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	band_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	band.material = band_material
	var ring := MeshInstance3D.new()
	ring.mesh = band
	ring.scale = Vector3(1.0, 0.05, 1.0)
	ring.rotation = Vector3(0.35, 0.0, -0.3)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)


## Poussière d'étoiles qui monte lentement autour de l'arène.
func _stardust() -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.position = Vector3(0.0, -5.0, -2.0)
	particles.amount = 90
	particles.lifetime = 9.0
	particles.preprocess = 9.0
	particles.visibility_aabb = AABB(Vector3(-30, -10, -25), Vector3(60, 25, 50))
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(26.0, 4.0, 18.0)
	process.direction = Vector3.UP
	process.spread = 20.0
	process.initial_velocity_min = 0.15
	process.initial_velocity_max = 0.45
	process.gravity = Vector3.ZERO
	process.scale_min = 0.5
	process.scale_max = 1.2
	var fade := Gradient.new()
	fade.set_color(0, Color(0.6, 0.85, 1.0, 0.0))
	fade.add_point(0.3, Color(0.75, 0.9, 1.0, 1.0))
	fade.set_color(fade.get_point_count() - 1, Color(0.85, 0.6, 1.0, 0.0))
	var fade_texture := GradientTexture1D.new()
	fade_texture.gradient = fade
	process.color_ramp = fade_texture
	particles.process_material = process
	var speck := SphereMesh.new()
	speck.radius = 0.06
	speck.height = 0.12
	speck.radial_segments = 4
	speck.rings = 2
	var speck_material := StandardMaterial3D.new()
	speck_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	speck_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	speck_material.vertex_color_use_as_albedo = true
	speck_material.emission_enabled = true
	speck_material.emission = Color(0.6, 0.85, 1.0)
	speck_material.emission_energy_multiplier = 1.5
	speck.material = speck_material
	particles.draw_pass_1 = speck
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return particles


func _rock(size: float) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = size
	mesh.height = size * 1.7
	mesh.radial_segments = 7
	mesh.rings = 4
	mesh.material = _rock_material
	var rock := MeshInstance3D.new()
	rock.mesh = mesh
	rock.rotation = Vector3(_rng.randf() * TAU, _rng.randf() * TAU, _rng.randf() * TAU)
	rock.scale = Vector3(_rng.randf_range(0.85, 1.3), _rng.randf_range(0.75, 1.0), _rng.randf_range(0.8, 1.2))
	return rock
