class_name HeroPortrait
extends Panel
## Portrait 3D animé d'un héros (salon) : petite scène à part (SubViewport) avec le
## [CharacterModel] du joueur, sur fond à sa couleur, dans une pastille arrondie.

const INK := Color("#1d1238")

var _style := StyleBoxFlat.new()
var _model: CharacterModel
var _holder := Node3D.new()


func _init(portrait_size: Vector2 = Vector2(88, 88)) -> void:
	custom_minimum_size = portrait_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	_style.set_corner_radius_all(int(portrait_size.y * 0.3))
	_style.corner_detail = 10
	add_theme_stylebox_override(&"panel", _style)

	var container := SubViewportContainer.new()
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(container)
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.msaa_3d = Viewport.MSAA_4X
	container.add_child(viewport)

	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	environment.ambient_light_energy = 0.55
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = environment
	viewport.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.6, 0.5, 0.0)
	sun.light_energy = 1.1
	viewport.add_child(sun)
	var camera := Camera3D.new()
	camera.fov = 30.0
	viewport.add_child(camera)
	camera.look_at_from_position(Vector3(0.0, 0.95, 2.1), Vector3(0.0, 0.68, 0.0))

	_model = CharacterModel.new()
	# Même orientation que dans les jeux (modèle retourné), puis tourné vers la caméra.
	_model.transform = Transform3D(Basis.from_scale(Vector3(-1.3, 1.3, -1.3)), Vector3.ZERO)
	_holder.rotation.y = PI + 0.35
	_holder.add_child(_model)
	viewport.add_child(_holder)

	# Contour par-dessus la scène.
	var ring := Panel.new()
	ring.set_anchors_preset(Control.PRESET_FULL_RECT)
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ring_style := StyleBoxFlat.new()
	ring_style.draw_center = false
	ring_style.border_color = INK
	ring_style.set_border_width_all(4)
	ring_style.set_corner_radius_all(int(portrait_size.y * 0.3))
	ring_style.corner_detail = 10
	ring.add_theme_stylebox_override(&"panel", ring_style)
	add_child(ring)


func set_player(info: PlayerInfo) -> void:
	_model.set_player(info)
	_style.bg_color = info.color.lightened(0.45)


## Petit saut de joie quand le joueur vient de changer de héros.
func celebrate() -> void:
	_holder.scale = Vector3(0.7, 1.25, 0.7)
	var tween := _holder.create_tween()
	tween.tween_property(_holder, ^"scale", Vector3.ONE, 0.45).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
