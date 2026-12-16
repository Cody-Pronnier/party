class_name CharacterModel
extends Node3D
## Personnage animé partagé par tous les mini-jeux (pack KayKit Adventurers, CC0).
##
## Chaque joueur reçoit un héros selon son emplacement ([member PlayerInfo.color_index]). Les
## animations KayKit sont regroupées dans une bibliothèque commune, sous les noms courts utilisés
## par les mini-jeux ([code]idle[/code], [code]walk[/code], [code]sprint[/code],
## [code]jump[/code], [code]fall[/code], [code]crouch[/code], [code]die[/code],
## [code]drive[/code], [code]attack-melee-right[/code]). L'[AnimationPlayer] enfant s'appelle
## [code]AnimationPlayer[/code] : les mini-jeux le récupèrent par [code]$Visual/Soldier/AnimationPlayer[/code].

const MODELS: Array[PackedScene] = [
	preload("res://assets/models/KayKit_Adventurers_2.0_FREE/Characters/gltf/Knight.glb"),
	preload("res://assets/models/KayKit_Adventurers_2.0_FREE/Characters/gltf/Mage.glb"),
	preload("res://assets/models/KayKit_Adventurers_2.0_FREE/Characters/gltf/Barbarian.glb"),
	preload("res://assets/models/KayKit_Adventurers_2.0_FREE/Characters/gltf/Ranger.glb"),
	preload("res://assets/models/KayKit_Adventurers_2.0_FREE/Characters/gltf/Rogue.glb"),
	preload("res://assets/models/KayKit_Adventurers_2.0_FREE/Characters/gltf/Rogue_Hooded.glb"),
]
const ANIMATION_SOURCES: Array[String] = [
	"res://assets/models/KayKit_Adventurers_2.0_FREE/Animations/gltf/Rig_Medium/Rig_Medium_General.glb",
	"res://assets/models/KayKit_Adventurers_2.0_FREE/Animations/gltf/Rig_Medium/Rig_Medium_MovementBasic.glb",
]
## Nom court → animation KayKit.
const ANIMATIONS: Dictionary[StringName, StringName] = {
	&"idle": &"Idle_A",
	&"walk": &"Walking_A",
	&"sprint": &"Running_A",
	&"jump": &"Jump_Idle",
	&"fall": &"Jump_Idle",
	&"crouch": &"Hit_B",
	&"die": &"Death_A",
	&"attack-melee-right": &"Throw",
	&"cheer": &"Jump_Full_Short",
	&"idle_alt": &"Idle_B",
	&"spawn": &"Spawn_Ground",
	&"defeat": &"Death_B",
}
const LOOPING: Array[StringName] = [&"idle", &"walk", &"sprint", &"jump", &"fall", &"crouch", &"drive", &"cheer", &"idle_alt"]
## Les modèles KayKit mesurent ~2,5 m ; avec l'échelle 1,3 des scènes, ils font ~1,2 m.
const MODEL_SCALE: float = 0.37
## Repos des os de jambe (identique pour tous les héros du pack), pour fabriquer la pose assise.
const UPPER_LEG_REST := Quaternion(0.999849, 0.0, 0.0, 0.017373)
const LOWER_LEG_REST := Quaternion(0.106225, 0.0, 0.0, 0.994342)

## Nom affiché de chaque héros (clés de traduction), dans l'ordre de [constant MODELS].
const HERO_KEYS: Array[StringName] = [
	&"HERO_KNIGHT", &"HERO_MAGE", &"HERO_BARBARIAN", &"HERO_RANGER", &"HERO_ROGUE", &"HERO_ROGUE_HOODED",
]
## Pièces teintes à la couleur du joueur (suffixe du nom de la surface).
const TINTED_PARTS: Array[String] = ["_Cape", "_BearHat"]
const TINT_SHADER: Shader = preload("res://src/minigames/common/character_tint.gdshader")
## Couvre-chefs d'origine des héros, masqués quand un chapeau cosmétique est porté.
const HEADWEAR: Array[String] = ["_Helmet", "_HelmetVisor", "_Hat", "_BearHat"]

static var _library: AnimationLibrary

## Héros (indice dans [constant MODELS], pris modulo leur nombre).
@export var character: int = 0:
	set = set_character

var _model: Node3D
var _player: AnimationPlayer
var _tint: Color = Color.TRANSPARENT
## Accessoires accrochés aux os : [scène, os, transformation].
var _accessories: Array[Array] = []
var _hat: int = 0
var _hat_color: Color = Color.WHITE
var _trail: CosmeticTrail


func _init() -> void:
	_player = AnimationPlayer.new()
	_player.name = &"AnimationPlayer"
	_player.add_animation_library(&"", library())
	add_child(_player)
	_spawn_model()


func _ready() -> void:
	if not _player.is_playing():
		_player.play(&"idle")


func set_character(value: int) -> void:
	value = posmod(value, MODELS.size())
	if value == character and _model:
		return
	character = value
	if _model:
		_spawn_model()


## Héros et couleur d'un joueur ([code]null[/code] : premier héros, sans teinte).
func set_player(info: PlayerInfo) -> void:
	set_character(info.character if info else 0)
	set_tint(info.color if info else Color.TRANSPARENT)
	if info:
		set_cosmetics(info.hat, info.trail, info.color)
	else:
		set_cosmetics(0, 0, Color.WHITE)


## Chapeau et traînée ([Cosmetics]), à la couleur [param color] pour ceux qui en ont une.
func set_cosmetics(hat: int, trail: int, color: Color) -> void:
	_hat = hat
	_hat_color = color
	_apply_hat()
	if _trail:
		_trail.queue_free()
	_trail = CosmeticTrail.create(trail, color)
	if _trail:
		add_child(_trail)


## Teint la cape (ou le chapeau) à la couleur du joueur. [code]Color.TRANSPARENT[/code] : aucune.
func set_tint(color: Color) -> void:
	_tint = color
	_apply_tint()


## Joue une animation par son nom court (voir [constant ANIMATIONS]), en fondu.
func play(animation: StringName, blend: float = 0.2) -> void:
	_player.play(animation, blend)


## Accroche un accessoire du pack (bouclier, arme…) à un os ([code]handslot.l[/code] / [code]handslot.r[/code]).
func attach(scene: PackedScene, bone: StringName, offset: Transform3D = Transform3D.IDENTITY) -> void:
	_accessories.append([scene, bone, offset])
	_attach(scene, bone, offset)


static func hero_key(index: int) -> StringName:
	return HERO_KEYS[posmod(index, HERO_KEYS.size())]


## Toutes les surfaces du héros (pour leur appliquer un matériau, ex. les fantômes d'« Échos »).
func meshes() -> Array[MeshInstance3D]:
	var result: Array[MeshInstance3D] = []
	for node in _model.find_children("*", "MeshInstance3D", true, false):
		result.append(node as MeshInstance3D)
	return result


func _spawn_model() -> void:
	var playing := _player.current_animation
	var position_in_animation := _player.current_animation_position if playing else 0.0
	if _model:
		remove_child(_model)
		_model.queue_free()
	_model = MODELS[character].instantiate()
	_model.name = &"Model"
	_model.scale = Vector3.ONE * MODEL_SCALE
	add_child(_model)
	_player.root_node = NodePath("../Model")
	_player.clear_caches()
	_apply_tint()
	_apply_hat()
	for accessory in _accessories:
		_attach(accessory[0], accessory[1], accessory[2])
	if playing:
		_player.play(playing)
		_player.seek(position_in_animation, true)


func _apply_hat() -> void:
	if _model == null:
		return
	var skeleton: Skeleton3D = _model.find_child("Skeleton3D", true, false)
	var previous := skeleton.get_node_or_null(^"HatSlot")
	if previous:
		skeleton.remove_child(previous)
		previous.queue_free()
	for mesh in meshes():
		if HEADWEAR.any(func(part: String) -> bool: return String(mesh.name).ends_with(part)):
			mesh.visible = _hat == Cosmetics.Hat.NONE
	var hat := HatFactory.build(_hat, _hat_color)
	if hat == null:
		return
	var slot := BoneAttachment3D.new()
	slot.name = "HatSlot"
	slot.bone_name = "head"
	skeleton.add_child(slot)
	slot.add_child(hat)


func _apply_tint() -> void:
	for mesh in meshes():
		if not TINTED_PARTS.any(func(part: String) -> bool: return String(mesh.name).ends_with(part)):
			continue
		if _tint.a <= 0.0:
			mesh.set_surface_override_material(0, null)
			continue
		var original := mesh.mesh.surface_get_material(0) as StandardMaterial3D
		var material := ShaderMaterial.new()
		material.shader = TINT_SHADER
		material.set_shader_parameter(&"albedo_texture", original.albedo_texture if original else null)
		material.set_shader_parameter(&"tint", _tint)
		mesh.set_surface_override_material(0, material)


func _attach(scene: PackedScene, bone: StringName, offset: Transform3D) -> void:
	var skeleton: Skeleton3D = _model.find_child("Skeleton3D", true, false)
	var holder := BoneAttachment3D.new()
	holder.bone_name = bone
	skeleton.add_child(holder)
	var item: Node3D = scene.instantiate()
	item.transform = offset
	holder.add_child(item)


static func library() -> AnimationLibrary:
	if _library:
		return _library
	var sources: Dictionary[StringName, Animation] = {}
	for path in ANIMATION_SOURCES:
		var scene: Node = (load(path) as PackedScene).instantiate()
		var player: AnimationPlayer = scene.find_child("AnimationPlayer", true, false)
		for animation_name in player.get_animation_list():
			sources[animation_name] = player.get_animation(animation_name)
		scene.free()
	_library = AnimationLibrary.new()
	for short_name in ANIMATIONS:
		var animation: Animation = sources[ANIMATIONS[short_name]].duplicate(true)
		animation.loop_mode = Animation.LOOP_LINEAR if short_name in LOOPING else Animation.LOOP_NONE
		_library.add_animation(short_name, animation)
	_library.add_animation(&"drive", _sitting(sources[&"Idle_A"]))
	return _library


## Pose assise (monture du sumo) : l'animation de repos, jambes pliées vers l'avant.
static func _sitting(idle: Animation) -> Animation:
	var animation: Animation = idle.duplicate(true)
	animation.loop_mode = Animation.LOOP_LINEAR
	var poses: Dictionary[String, Quaternion] = {
		"upperleg.l": UPPER_LEG_REST * Quaternion(Vector3.RIGHT, -PI * 0.5),
		"upperleg.r": UPPER_LEG_REST * Quaternion(Vector3.RIGHT, -PI * 0.5),
		"lowerleg.l": LOWER_LEG_REST * Quaternion(Vector3.RIGHT, PI * 0.5),
		"lowerleg.r": LOWER_LEG_REST * Quaternion(Vector3.RIGHT, PI * 0.5),
	}
	for track in range(animation.get_track_count() - 1, -1, -1):
		var bone := String(animation.track_get_path(track).get_concatenated_subnames())
		if bone in poses and animation.track_get_type(track) != Animation.TYPE_SCALE_3D:
			animation.remove_track(track)
	for bone in poses:
		var track := animation.add_track(Animation.TYPE_ROTATION_3D)
		animation.track_set_path(track, NodePath("Rig_Medium/Skeleton3D:" + bone))
		animation.rotation_track_insert_key(track, 0.0, poses[bone])
	return animation
