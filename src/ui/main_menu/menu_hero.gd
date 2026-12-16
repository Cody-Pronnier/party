class_name MenuHero
extends Control
## Le héros du joueur, sur une petite île flottante à côté du menu principal.
## - Il regarde vers la souris et s'occupe tout seul (bâille, danse, pirouette…).
## - Un clic : il saute (en laissant sa traînée) et lâche une petite phrase. Plusieurs clics
##   rapprochés : son chapeau s'envole (ou, sans chapeau, il tourne jusqu'au vertige).
## - Les flèches changent de héros (retenu dans les paramètres, comme dans le salon).
## Il porte les cosmétiques choisis dans la garde-robe ([method refresh] après l'avoir fermée).

const HOP_SOUND: AudioStream = preload("res://assets/audio/sfx/jump.ogg")
const LAND_SOUND: AudioStream = preload("res://assets/audio/sfx/impact.ogg")
const LINE_KEYS: Array[StringName] = [
	&"MENU_HERO_LINE_1", &"MENU_HERO_LINE_2", &"MENU_HERO_LINE_3",
	&"MENU_HERO_LINE_4", &"MENU_HERO_LINE_5", &"MENU_HERO_LINE_6",
]
## Clics rapprochés (moins de 0,6 s d'écart) nécessaires pour faire s'envoler le chapeau.
const HAT_CLICKS: int = 4
const MODEL_SIZE: float = 1.3
const VIEW_SIZE := Vector2(460, 560)

var _viewport: SubViewport
var _camera: Camera3D
var _holder := Node3D.new() ## Pivot : orientation (vers la souris) et sauts.
var _model: CharacterModel
var _island_material := StandardMaterial3D.new()
var _bubble: Label
var _name_label: Label
var _sound := AudioStreamPlayer.new()
var _color: Color = GameConfig.player_color(0)
var _hat: int = 0
var _trail: int = 0
var _yaw: float = 0.0
var _fidget_left: float = 4.0
var _busy: bool = false ## Saut, pirouette, chapeau en vol… : pas de nouvelle animation.
var _clicks: int = 0
var _last_click_msec: int = 0
var _time: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = VIEW_SIZE + Vector2(0, 70)
	_sound.bus = &"SFX"
	add_child(_sound)
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override(&"separation", 4)
	add_child(column)

	var container := SubViewportContainer.new()
	container.custom_minimum_size = VIEW_SIZE
	container.stretch = true
	container.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	container.gui_input.connect(_on_view_input)
	column.add_child(container)
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	container.add_child(_viewport)
	_build_world()

	# Bulle de dialogue, au-dessus de la tête.
	_bubble = Label.new()
	_bubble.theme_type_variation = &"BubbleLabel"
	_bubble.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_bubble.add_theme_font_size_override(&"font_size", 24)
	_bubble.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bubble.modulate.a = 0.0
	add_child(_bubble)

	# Choix du héros : < Nom >.
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override(&"separation", 12)
	column.add_child(row)
	row.add_child(_arrow("<", -1))
	_name_label = Label.new()
	_name_label.theme_type_variation = &"ChipLabel"
	_name_label.custom_minimum_size = Vector2(200, 0)
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	row.add_child(_name_label)
	row.add_child(_arrow(">", 1))
	refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and _model:
		_name_label.text = tr(CharacterModel.hero_key(_model.character))


## Relit le héros et les cosmétiques choisis (après la garde-robe, par exemple).
func refresh() -> void:
	_hat = Achievements.owned_or_default(Cosmetics.Kind.HAT, Settings.get_value(&"general", &"hat"))
	_trail = Achievements.owned_or_default(Cosmetics.Kind.TRAIL, Settings.get_value(&"general", &"trail"))
	var character: int = maxi(Settings.get_value(&"general", &"character"), 0)
	if _model == null:
		_model = CharacterModel.new()
		_model.transform = Transform3D(Basis.from_scale(Vector3(-MODEL_SIZE, MODEL_SIZE, -MODEL_SIZE)), Vector3.ZERO)
		_holder.add_child(_model)
	_model.set_character(character)
	_model.set_tint(_color)
	_model.set_cosmetics(_hat, _trail, _color)
	_model.play(&"idle")
	_name_label.text = tr(CharacterModel.hero_key(character))


## Mode fête (combinaison secrète du titre) : il danse et virevolte quelques secondes.
func celebrate() -> void:
	_busy = true
	_say(tr(&"MENU_HERO_PARTY"))
	_model.play(&"cheer")
	var tween := create_tween()
	for i in 3:
		tween.tween_property(_holder, ^"position:y", 0.9, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.parallel().tween_property(_holder, ^"rotation:y", _holder.rotation.y + TAU, 0.6)
		tween.tween_property(_holder, ^"position:y", 0.0, 0.38).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	tween.tween_callback(_finish_action)


func _process(delta: float) -> void:
	_time += delta
	# Suit la souris du regard (le corps entier pivote un peu).
	var center := get_global_rect().get_center()
	var mouse := get_global_mouse_position()
	var target := clampf((mouse.x - center.x) / 700.0, -1.0, 1.0) * 0.75
	_yaw = lerpf(_yaw, target, minf(delta * 4.0, 1.0))
	if not _busy:
		_holder.rotation.y = PI + _yaw
		_fidget_left -= delta
		if _fidget_left <= 0.0:
			_fidget_left = _rng.randf_range(5.0, 9.0)
			_fidget()
	# L'île flotte doucement.
	(_holder.get_parent() as Node3D).position.y = sin(_time * 1.3) * 0.06


# --- Actions -------------------------------------------------------------------------------

func _on_view_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	# Seulement autour du personnage (pas dans le vide de l'aperçu).
	var local := click.position / VIEW_SIZE
	if absf(local.x - 0.5) > 0.22 or local.y < 0.12 or local.y > 0.9:
		return
	accept_event()
	var now := Time.get_ticks_msec()
	_clicks = _clicks + 1 if now - _last_click_msec < 600 else 1
	_last_click_msec = now
	if _clicks >= HAT_CLICKS:
		_clicks = 0
		if _hat != Cosmetics.Hat.NONE:
			_throw_hat()
		else:
			_dizzy()
	elif not _busy:
		_hop()


func _hop() -> void:
	_busy = true
	_play_sound(HOP_SOUND, _rng.randf_range(1.0, 1.25))
	_model.play(&"jump", 0.05)
	_say(tr(LINE_KEYS[_rng.randi() % LINE_KEYS.size()]))
	var tween := create_tween()
	tween.tween_property(_holder, ^"scale", Vector3(1.15, 0.8, 1.15), 0.06)
	tween.tween_property(_holder, ^"scale", Vector3.ONE, 0.1)
	tween.parallel().tween_property(_holder, ^"position:y", 1.1, 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(_holder, ^"position:y", 0.0, 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_callback(_play_sound.bind(LAND_SOUND, 1.4))
	tween.tween_property(_holder, ^"scale", Vector3(1.2, 0.8, 1.2), 0.06)
	tween.tween_property(_holder, ^"scale", Vector3.ONE, 0.3).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	tween.tween_callback(_finish_action)


## Le chapeau s'envole en tournoyant, puis retombe pile sur la tête.
func _throw_hat() -> void:
	_busy = true
	var skeleton: Skeleton3D = _model.find_child("Skeleton3D", true, false)
	var head := skeleton.find_bone("head")
	var anchor := Node3D.new()
	_viewport.add_child(anchor)
	anchor.global_transform = skeleton.global_transform * skeleton.get_bone_global_pose(head)
	var hat := HatFactory.build(_hat, _color)
	anchor.add_child(hat)
	_model.set_cosmetics(Cosmetics.Hat.NONE, _trail, _color)
	_model.play(&"cheer")
	_play_sound(HOP_SOUND, 1.6)
	_say(tr(&"MENU_HERO_HAT"))
	var start := anchor.position
	var tween := create_tween()
	tween.tween_property(anchor, ^"position", start + Vector3(0.0, 1.25, 0.0), 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(anchor, ^"rotation", Vector3(TAU * 2.0, TAU, 0.0), 1.2)
	tween.tween_property(anchor, ^"position", start, 0.65).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	tween.tween_callback(func() -> void:
		anchor.queue_free()
		_model.set_cosmetics(_hat, _trail, _color)
		_play_sound(LAND_SOUND, 1.8))
	tween.tween_callback(_finish_action)


## Sans chapeau : pirouettes jusqu'au tournis.
func _dizzy() -> void:
	_busy = true
	_say(tr(&"MENU_HERO_DIZZY"))
	var tween := create_tween()
	tween.tween_property(_holder, ^"rotation:y", _holder.rotation.y + TAU * 3.0, 1.1).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(_model.play.bind(&"defeat"))
	tween.tween_interval(1.4)
	tween.tween_callback(_finish_action)


## Petites occupations quand on le laisse tranquille.
func _fidget() -> void:
	match _rng.randi() % 3:
		0:
			_model.play(&"idle_alt")
			get_tree().create_timer(2.5).timeout.connect(func() -> void:
				if not _busy and is_instance_valid(_model):
					_model.play(&"idle"))
		1:
			_busy = true
			var tween := create_tween()
			tween.tween_property(_holder, ^"rotation:y", PI + _yaw + TAU, 0.7).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tween.tween_callback(_finish_action)
		_:
			_busy = true
			_model.play(&"cheer")
			get_tree().create_timer(1.3).timeout.connect(_finish_action)


func _finish_action() -> void:
	_busy = false
	_holder.rotation.y = PI + _yaw
	if is_instance_valid(_model):
		_model.play(&"idle")


func _change_hero(step: int) -> void:
	var character: int = posmod(maxi(Settings.get_value(&"general", &"character"), 0) + step, GameConfig.CHARACTER_COUNT)
	Settings.set_value(&"general", &"character", character)
	Settings.save()
	refresh()
	_hop()


func _say(text: String) -> void:
	_bubble.text = text
	_bubble.reset_size()
	_bubble.position = Vector2(minf(VIEW_SIZE.x * 0.56, VIEW_SIZE.x - _bubble.size.x), 96.0)
	_bubble.pivot_offset = Vector2(0.0, _bubble.size.y)
	_bubble.scale = Vector2(0.6, 0.6)
	_bubble.modulate.a = 1.0
	var tween := _bubble.create_tween()
	tween.tween_property(_bubble, ^"scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_interval(1.6)
	tween.tween_property(_bubble, ^"modulate:a", 0.0, 0.3)


func _play_sound(stream: AudioStream, pitch: float) -> void:
	_sound.stream = stream
	_sound.pitch_scale = pitch
	_sound.play()


# --- Construction ---------------------------------------------------------------------------

func _arrow(text: String, step: int) -> Button:
	var button := Button.new()
	button.text = text
	button.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	button.custom_minimum_size = Vector2(52, 52)
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(_change_hero.bind(step))
	return button


## Île flottante (dessus herbeux, dessous rocheux), lumière et caméra.
func _build_world() -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.95, 0.9, 1.0)
	environment.ambient_light_energy = 0.65
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var world := WorldEnvironment.new()
	world.environment = environment
	_viewport.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.5, 0.0)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	_viewport.add_child(sun)
	_camera = Camera3D.new()
	_camera.fov = 30.0
	_viewport.add_child(_camera)
	_camera.look_at_from_position(Vector3(0.0, 2.2, 7.2), Vector3(0.0, 1.05, 0.0))

	var island := Node3D.new()
	_viewport.add_child(island)
	var grass := CylinderMesh.new()
	grass.top_radius = 1.25
	grass.bottom_radius = 1.3
	grass.height = 0.22
	grass.radial_segments = 32
	_island_material.albedo_color = Color(0.45, 0.8, 0.35)
	_island_material.roughness = 0.9
	grass.material = _island_material
	var grass_instance := MeshInstance3D.new()
	grass_instance.mesh = grass
	grass_instance.position.y = -0.11
	island.add_child(grass_instance)
	var rock := CylinderMesh.new()
	rock.top_radius = 1.28
	rock.bottom_radius = 0.15
	rock.height = 1.2
	rock.radial_segments = 9
	var rock_material := StandardMaterial3D.new()
	rock_material.albedo_color = Color(0.55, 0.45, 0.62)
	rock_material.roughness = 1.0
	rock.material = rock_material
	var rock_instance := MeshInstance3D.new()
	rock_instance.mesh = rock
	rock_instance.position.y = -0.82
	island.add_child(rock_instance)
	# Quelques fleurs sur l'herbe.
	for i in 6:
		var angle := i * TAU / 6.0 + 0.3
		var flower := MeshInstance3D.new()
		var bloom := SphereMesh.new()
		bloom.radius = 0.07
		bloom.height = 0.1
		var bloom_material := StandardMaterial3D.new()
		bloom_material.albedo_color = MenuConfetti.COLORS[i % MenuConfetti.COLORS.size()]
		bloom.material = bloom_material
		flower.mesh = bloom
		flower.position = Vector3(cos(angle) * 1.0, 0.03, sin(angle) * 0.9)
		island.add_child(flower)
	_holder.rotation.y = PI
	island.add_child(_holder)
