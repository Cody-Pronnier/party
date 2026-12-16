class_name WardrobePreview
extends Panel
## Aperçu 3D de la garde-robe : le héros du joueur local avec ses cosmétiques, dans une
## petite scène à part (SubViewport) aux coins arrondis.
## - Chapeaux : il tourne lentement sur un socle.
## - Traînées : il court en rond pour laisser sa traînée.
## - Montures : il chevauche sa monture, qui tourne sur le socle.

const RUN_RADIUS: float = 1.2
const RUN_SPEED: float = 1.6 ## rad/s

var _kind: Cosmetics.Kind = Cosmetics.Kind.HAT
var _choice: Array[int] = [0, 0, 0] ## Chapeau, traînée, monture affichés.
var _viewport: SubViewport
var _camera: Camera3D
var _stage := Node3D.new()
var _runner: Node3D
var _floor_material := StandardMaterial3D.new()
var _style := StyleBoxFlat.new()
var _angle: float = 0.0


func _init() -> void:
	clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	_style.set_corner_radius_all(28)
	_style.corner_detail = 10
	_style.bg_color = Color(0.25, 0.18, 0.45)
	add_theme_stylebox_override(&"panel", _style)
	var container := SubViewportContainer.new()
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(container)
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	container.add_child(_viewport)

	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.9, 0.85, 1.0)
	environment.ambient_light_energy = 0.6
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = environment
	_viewport.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.75, 0.45, 0.0)
	sun.light_energy = 1.2
	sun.shadow_enabled = true
	_viewport.add_child(sun)
	_camera = Camera3D.new()
	_camera.fov = 32.0
	_viewport.add_child(_camera)
	# Socle rond (bord plus sombre).
	var base := CylinderMesh.new()
	base.top_radius = 2.3
	base.bottom_radius = 2.4
	base.height = 0.2
	base.radial_segments = 48
	base.material = _floor_material
	var floor_instance := MeshInstance3D.new()
	floor_instance.mesh = base
	floor_instance.position.y = -0.1
	_viewport.add_child(floor_instance)
	_viewport.add_child(_stage)


func _ready() -> void:
	refresh()


## Affiche la catégorie [param kind] (pose et cadrage adaptés).
func show_kind(kind: Cosmetics.Kind) -> void:
	_kind = kind
	refresh()


## Revient aux cosmétiques réellement choisis.
func refresh() -> void:
	for kind: Cosmetics.Kind in [Cosmetics.Kind.HAT, Cosmetics.Kind.TRAIL, Cosmetics.Kind.MOUNT]:
		var key: StringName = [&"hat", &"trail", &"mount"][kind]
		_choice[kind] = Achievements.owned_or_default(kind, Settings.get_value(&"general", key))
	_rebuild()


## Essayage : montre [param index] pour [param kind], même s'il est verrouillé.
func try_on(kind: Cosmetics.Kind, index: int) -> void:
	if _choice[kind] == index:
		return
	_choice[kind] = index
	_rebuild()


func _process(delta: float) -> void:
	if _kind == Cosmetics.Kind.TRAIL and _runner:
		_angle += RUN_SPEED * delta
		_runner.position = Vector3(cos(_angle), 0.0, sin(_angle)) * RUN_RADIUS
		_runner.rotation.y = atan2(sin(_angle), -cos(_angle))
	else:
		_stage.rotation.y += delta * 0.5


func _rebuild() -> void:
	for child in _stage.get_children():
		_stage.remove_child(child)
		child.queue_free()
	_runner = null
	var info: PlayerInfo = Network.local_player() if Network.is_in_session() else null
	var color := info.color if info else GameConfig.player_color(0)
	var character: int = info.character if info else maxi(Settings.get_value(&"general", &"character"), 0)
	_style.bg_color = color.darkened(0.55).lerp(Color(0.2, 0.14, 0.4), 0.5)
	_floor_material.albedo_color = color.lightened(0.3)
	_floor_material.roughness = 0.8

	var model := CharacterModel.new()
	model.set_character(character)
	model.set_tint(color)
	model.set_cosmetics(_choice[Cosmetics.Kind.HAT], _choice[Cosmetics.Kind.TRAIL], color)
	var flipped := Basis.from_scale(Vector3(-1.3, 1.3, -1.3))
	match _kind:
		Cosmetics.Kind.MOUNT:
			var mount := PolarBear.new()
			mount.species = _choice[Cosmetics.Kind.MOUNT]
			_stage.add_child(mount)
			mount.set_player_color(color)
			mount.rotation.y = PI * 0.75
			model.transform = Transform3D(flipped, Vector3(0.0, 1.03, 0.1))
			mount.add_child(model)
			model.play(&"drive")
			_camera.look_at_from_position(Vector3(0.0, 2.6, 5.6), Vector3(0.0, 1.0, 0.0))
		Cosmetics.Kind.TRAIL:
			_runner = Node3D.new()
			_stage.add_child(_runner)
			_stage.rotation.y = 0.0
			model.transform = Transform3D(flipped, Vector3.ZERO)
			_runner.add_child(model)
			model.play(&"sprint")
			_camera.look_at_from_position(Vector3(0.0, 4.6, 7.4), Vector3(0.0, 0.2, 0.0))
		_:
			model.transform = Transform3D(flipped.rotated(Vector3.UP, PI), Vector3.ZERO)
			_stage.add_child(model)
			model.play(&"idle")
			_camera.look_at_from_position(Vector3(0.0, 1.25, 3.3), Vector3(0.0, 0.85, 0.0))
