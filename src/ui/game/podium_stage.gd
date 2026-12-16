class_name PodiumStage
extends SceneryKit
## Scène 3D de fin de partie, posée dans le monde de la scène de jeu : scène ronde sous les
## projecteurs, podium à trois marches, héros des joueurs. Révélation du 3e au 1er, puis pluie
## de confettis et couronne pour le gagnant ; les autres attendent au pied du podium, le dernier
## s'effondre de dépit.

signal winner_revealed

const FONT: Font = preload("res://assets/fonts/lilita_one_regular.ttf")
const GOLD := Color(1.0, 0.78, 0.22)
const SILVER := Color(0.78, 0.82, 0.9)
const BRONZE := Color(0.86, 0.52, 0.3)
const INK := Color("#1d1238")
const STAGE := Color(0.2, 0.12, 0.38)
const RAYS: Array[Color] = [Color(0.45, 0.25, 0.85), Color(0.95, 0.35, 0.6)]
const CONFETTI: Array[Color] = [
	Color(0.95, 0.3, 0.35), Color(0.25, 0.6, 0.98), Color(1.0, 0.8, 0.2), Color(0.3, 0.8, 0.5),
	Color(0.7, 0.42, 0.95), Color(1.0, 0.55, 0.2),
]
## Marches : [x, hauteur, couleur] pour les places 1, 2, 3.
const STEPS: Array[Array] = [[0.0, 2.2, GOLD], [-2.5, 1.5, SILVER], [2.5, 1.0, BRONZE]]
const HERO_SCALE: float = 2.4
## Hauteur du sommet de la tête d'un héros (repère local du modèle).
const HEAD_TOP: float = 0.8
## Hauteur de la couronne flottante (au-dessus des chapeaux les plus hauts).
const CROWN_HEIGHT: float = 1.08
## Instants de révélation (s) des places 3, 2 puis 1.
const REVEAL_TIMES: Array[float] = [2.6, 1.6, 0.8]

var _camera: Camera3D
var _heroes: Array[Node3D] = []
var _crown: Node3D
var _rays: Node3D
var _spot: SpotLight3D
var _time: float = 0.0


## [param ranking] : joueurs du premier au dernier.
func build(ranking: Array[PlayerInfo]) -> void:
	_rng.seed = 4
	_environment()
	_build_stage()
	for place in mini(3, ranking.size()):
		_build_step(place)
	for i in ranking.size():
		_heroes.append(_hero(ranking[i], i, ranking.size()))
	_camera = Camera3D.new()
	_camera.fov = 42.0
	add_child(_camera)
	_camera.look_at_from_position(Vector3(0.0, 3.6, 16.0), Vector3(0.0, 2.2, 0.0))
	_camera.make_current()
	_play_reveal(ranking.size())


func _process(delta: float) -> void:
	_time += delta
	if _rays:
		_rays.rotation.z += delta * 0.05
	if _crown:
		_crown.rotation.y += delta * 1.5
		_crown.position.y = CROWN_HEIGHT + sin(_time * 2.5) * 0.04


func _environment() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.16, 0.08, 0.32)
	sky_material.sky_horizon_color = Color(0.45, 0.2, 0.55)
	sky_material.ground_bottom_color = Color(0.08, 0.04, 0.15)
	sky_material.ground_horizon_color = Color(0.45, 0.2, 0.55)
	var sky := Sky.new()
	sky.sky_material = sky_material
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.9
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.glow_enabled = true
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.4, 0.0)
	sun.light_energy = 0.8
	sun.shadow_enabled = true
	add_child(sun)


## Scène ronde, rayons colorés qui tournent au fond, guirlande d'ampoules.
func _build_stage() -> void:
	_cylinder(9.0, 9.4, 0.6, Vector3(0.0, -0.3, 0.0), STAGE, self, 48)
	_glow(_torus(9.0, 9.35, Vector3(0.0, 0.02, 0.0), Color(1.0, 0.35, 0.75), self), Color(1.0, 0.35, 0.75), 2.5)
	var floor_plane := PlaneMesh.new()
	floor_plane.size = Vector2(120.0, 120.0)
	floor_plane.material = _material(Color(0.1, 0.05, 0.2))
	_instance(floor_plane, Vector3(0.0, -0.6, 0.0), self)
	# Fond : disque de rayons qui tourne lentement.
	_rays = _node(Vector3(0.0, 4.0, -9.0))
	var count := 18
	for i in count:
		var ray := Node3D.new()
		ray.rotation.z = TAU * i / count
		_rays.add_child(ray)
		var mesh := PrismMesh.new()
		mesh.size = Vector3(4.6, 22.0, 0.1)
		mesh.left_to_right = 0.5
		mesh.material = _material(RAYS[i % 2], 0.35)
		var piece := _instance(mesh, Vector3(0.0, -11.0, 0.0), ray)
		piece.rotation.z = PI
		piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glow(_sphere(2.2, Vector3(0.0, 4.0, -8.8), GOLD, self, Vector3(1.0, 1.0, 0.1)), GOLD, 1.5)
	for i in 23:
		var angle := PI * (0.08 + 0.84 * i / 22.0)
		var bulb := _sphere(0.18, Vector3(-cos(angle) * 8.5, 0.5 + sin(angle) * 7.0, -6.5), Color(1.0, 0.9, 0.6))
		_glow(bulb, Color(1.0, 0.85, 0.5), 3.0)
	_spot = SpotLight3D.new()
	_spot.light_color = Color(1.0, 0.92, 0.75)
	_spot.light_energy = 0.0
	_spot.spot_range = 20.0
	_spot.spot_angle = 18.0
	_spot.shadow_enabled = true
	add_child(_spot)
	_spot.look_at_from_position(Vector3(0.0, 11.0, 4.0), Vector3(0.0, STEPS[0][1], 0.0))


func _build_step(place: int) -> void:
	var step: Array = STEPS[place]
	var height: float = step[1]
	var root := _node(Vector3(step[0], 0.0, 0.0))
	_box(Vector3(2.4, height, 2.4), Vector3(0.0, height * 0.5, 0.0), Color(0.97, 0.96, 0.99), root)
	_box(Vector3(2.46, 0.25, 2.46), Vector3(0.0, height - 0.12, 0.0), step[2], root)
	var label := Label3D.new()
	label.text = str(place + 1)
	label.font = FONT
	label.font_size = 160
	label.outline_size = 36
	label.modulate = step[2]
	label.outline_modulate = INK
	label.pixel_size = 0.006
	label.position = Vector3(0.0, height * 0.5 - 0.1, 1.22)
	root.add_child(label)


## Héros d'un joueur : sur sa marche pour le podium, au pied de la scène sinon.
func _hero(info: PlayerInfo, place: int, total: int) -> Node3D:
	var root := Node3D.new()
	if place < 3:
		root.position = Vector3(STEPS[place][0], STEPS[place][1], 0.0)
	else:
		# Au pied du podium, alternativement à gauche et à droite.
		var rank := place - 3
		var side := -1.0 if rank % 2 == 0 else 1.0
		root.position = Vector3(side * (5.0 + floorf(rank * 0.5) * 1.6), 0.0, 0.8 + floorf(rank * 0.5) * 0.4)
	root.rotation.y = -root.position.x * 0.05
	add_child(root)
	var model := CharacterModel.new()
	model.scale = Vector3.ONE * HERO_SCALE
	model.set_player(info)
	root.add_child(model)
	var label := Label3D.new()
	label.text = info.display_name
	label.font = FONT
	label.font_size = 64
	label.outline_size = 18
	label.modulate = info.color.lightened(0.35)
	label.outline_modulate = INK
	label.pixel_size = 0.006
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.position = Vector3(0.0, HEAD_TOP * HERO_SCALE + 0.55, 0.0)
	label.visible = place != 0 # Le bandeau de l'interface nomme déjà le gagnant.
	root.add_child(label)
	if place < 3:
		root.visible = false
	return root


func _play_reveal(total: int) -> void:
	for place in range(mini(3, total) - 1, -1, -1):
		var hero := _heroes[place]
		var tween := create_tween()
		tween.tween_interval(REVEAL_TIMES[place])
		tween.tween_callback(_pop_hero.bind(hero, place))
	var camera_tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	camera_tween.tween_method(func(t: float) -> void:
		_camera.look_at_from_position(Vector3(sin(t * PI) * 1.2, 3.6 - t * 0.4, 16.0 - t * 3.2), Vector3(0.0, 2.2, 0.0)),
		0.0, 1.0, 4.0)
	if total > 3:
		var last: CharacterModel = _heroes[total - 1].get_child(0)
		get_tree().create_timer(3.4).timeout.connect(func() -> void:
			if is_instance_valid(last):
				last.play(&"defeat"))


func _pop_hero(hero: Node3D, place: int) -> void:
	hero.visible = true
	var model: CharacterModel = hero.get_child(0)
	model.play(&"spawn", 0.0)
	hero.scale = Vector3(0.6, 1.4, 0.6)
	hero.create_tween().tween_property(hero, ^"scale", Vector3.ONE, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_confetti_burst(hero.position + Vector3.UP * 1.5, 40 if place > 0 else 160)
	var next := &"cheer" if place == 0 else &"idle_alt"
	get_tree().create_timer(1.0).timeout.connect(func() -> void:
		if is_instance_valid(model):
			model.play(next))
	if place == 0:
		_crown = _make_crown()
		_crown.position = Vector3(0.0, CROWN_HEIGHT, 0.0)
		_crown.rotation.x = -0.12
		hero.get_child(0).add_child(_crown)
		create_tween().tween_property(_spot, ^"light_energy", 6.0, 0.4)
		_confetti_rain()
		winner_revealed.emit()


## Couronne dorée à pointes, posée sur la tête du gagnant.
func _make_crown() -> Node3D:
	var crown := Node3D.new()
	crown.scale = Vector3.ONE * 0.42
	_cylinder(0.42, 0.38, 0.28, Vector3.ZERO, GOLD, crown, 16)
	for i in 6:
		var angle := TAU * i / 6.0
		_cylinder(0.0, 0.12, 0.32, Vector3(cos(angle) * 0.38, 0.28, sin(angle) * 0.38), GOLD, crown, 6)
		_glow(_sphere(0.06, Vector3(cos(angle + 0.52) * 0.42, 0.0, sin(angle + 0.52) * 0.42),
			CONFETTI[i % CONFETTI.size()], crown), CONFETTI[i % CONFETTI.size()], 1.5)
	return crown


func _confetti_material() -> ParticleProcessMaterial:
	var process := ParticleProcessMaterial.new()
	var gradient := Gradient.new()
	gradient.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
	gradient.offsets = PackedFloat32Array()
	gradient.colors = PackedColorArray()
	for i in CONFETTI.size():
		gradient.add_point(float(i) / CONFETTI.size(), CONFETTI[i])
	var texture := GradientTexture1D.new()
	texture.gradient = gradient
	process.color_initial_ramp = texture
	process.angle_min = -180.0
	process.angle_max = 180.0
	process.angular_velocity_min = -360.0
	process.angular_velocity_max = 360.0
	process.damping_min = 1.5
	process.damping_max = 3.0
	process.gravity = Vector3(0.0, -2.5, 0.0)
	return process


func _confetti_mesh() -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.14, 0.09)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	quad.material = material
	return quad


func _confetti_burst(at: Vector3, amount: int) -> void:
	var particles := GPUParticles3D.new()
	particles.amount = amount
	particles.lifetime = 3.5
	particles.one_shot = true
	particles.explosiveness = 0.95
	particles.position = at
	particles.visibility_aabb = AABB(Vector3(-12.0, -8.0, -12.0), Vector3(24.0, 20.0, 24.0))
	var process := _confetti_material()
	process.direction = Vector3.UP
	process.spread = 55.0
	process.initial_velocity_min = 5.0
	process.initial_velocity_max = 9.0
	particles.process_material = process
	particles.draw_pass_1 = _confetti_mesh()
	add_child(particles)
	particles.emitting = true
	particles.finished.connect(particles.queue_free)


func _confetti_rain() -> void:
	var particles := GPUParticles3D.new()
	particles.amount = 260
	particles.lifetime = 5.0
	particles.position = Vector3(0.0, 9.0, 1.0)
	particles.visibility_aabb = AABB(Vector3(-14.0, -12.0, -10.0), Vector3(28.0, 16.0, 20.0))
	var process := _confetti_material()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(10.0, 0.5, 5.0)
	process.direction = Vector3.DOWN
	process.initial_velocity_min = 0.5
	process.initial_velocity_max = 1.5
	process.gravity = Vector3(0.0, -1.2, 0.0)
	particles.process_material = process
	particles.draw_pass_1 = _confetti_mesh()
	add_child(particles)
