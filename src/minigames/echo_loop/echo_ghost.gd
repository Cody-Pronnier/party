class_name EchoGhost
extends Node3D
## Visuel d'un écho (tous les pairs) : silhouette translucide qui rejoue le trajet enregistré,
## avec un anneau au sol qui montre sa zone mortelle. Inoffensif (clignotant) juste après
## chaque réapparition. La position est recalculée à chaque image depuis le temps de la manche.


var game: EchoLoop
var echo: Dictionary
var color: Color
var character: int = 0

var _material := StandardMaterial3D.new()
var _ring_material := StandardMaterial3D.new()
var _visual := Node3D.new()
var _ring := MeshInstance3D.new()
var _animation: AnimationPlayer
var _last_flat: Vector2
var _current_animation: StringName = &""
var _spawn_scale: float = 0.0


func _init(p_game: EchoLoop, p_echo: Dictionary, p_color: Color, p_character: int = 0) -> void:
	game = p_game
	echo = p_echo
	color = p_color
	character = p_character


func _ready() -> void:
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.albedo_color = Color(color.lightened(0.35), 0.5)
	_material.emission_enabled = true
	_material.emission = color
	_material.emission_energy_multiplier = 0.9
	add_child(_visual)
	var soldier := CharacterModel.new()
	soldier.character = character
	soldier.transform = Transform3D(Basis.from_scale(Vector3(-1.3, 1.3, -1.3)), Vector3.ZERO)
	_visual.add_child(soldier)
	_apply_material(soldier)
	_animation = soldier.get_node(^"AnimationPlayer")

	var torus := TorusMesh.new()
	torus.inner_radius = 0.82
	torus.outer_radius = 1.0
	torus.rings = 32
	_ring.mesh = torus
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.position.y = 0.05
	_ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_material.albedo_color = Color(color.lightened(0.2), 0.9)
	_ring.material_override = _ring_material
	add_child(_ring)

	_last_flat = game.echo_position(echo, game.elapsed)
	position = Vector3(_last_flat.x, 0.0, _last_flat.y)
	_visual.scale = Vector3.ZERO
	create_tween().tween_property(self, ^"_spawn_scale", 1.0, 0.35).set_trans(Tween.TRANS_BACK)


func _process(delta: float) -> void:
	var t := game.elapsed
	var flat := game.echo_position(echo, t)
	var motion := flat - _last_flat
	var jumped := motion.length() > 1.0 # Retour au point de départ de la boucle.
	if not jumped and motion.length() > 0.004:
		_visual.rotation.y = lerp_angle(_visual.rotation.y, atan2(-motion.x, -motion.y), 0.35)
	var speed := motion.length() / maxf(delta, 0.001)
	_play(&"sprint" if not jumped and speed > 0.6 else &"idle")
	_last_flat = flat
	position = Vector3(flat.x, 0.0, flat.y)

	var armed := game.is_armed(echo, t)
	var alpha := 0.62 if armed else 0.12 + 0.12 * absf(sin(t * 18.0))
	_material.albedo_color.a = alpha
	_visual.scale = Vector3.ONE * _spawn_scale
	var reach := game.hit_distance(t) - EchoRunner.RADIUS
	_ring.scale = Vector3(reach, 1.0, reach) * _spawn_scale
	_ring_material.albedo_color.a = 0.9 if armed else 0.25


func _apply_material(node: Node) -> void:
	if node is MeshInstance3D:
		var mesh_instance := node as MeshInstance3D
		mesh_instance.material_override = _material
		mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child in node.get_children():
		_apply_material(child)


func _play(animation: StringName) -> void:
	if animation == _current_animation or _animation == null:
		return
	_current_animation = animation
	if _animation.has_animation(animation):
		_animation.play(animation, 0.15)
