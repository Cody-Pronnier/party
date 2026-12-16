class_name PaintHopScenery
extends SceneryKit
## Décor de « Saute-Peinture » : le plateau est posé sur la bâche d'un atelier de peintre géant.
## Autour : tube de peinture qui coule, pot de peinture avec pinceau, palette, rouleau de ruban
## de masquage, gros pinceau couché et pot à eau rempli de pinceaux.

const CLOTH_SHADER: Shader = preload("res://src/minigames/paint_hop/environment/paint_cloth.gdshader")
const FLOOR_Y: float = -0.7
const PAINTS: Array[Color] = [
	Color(0.95, 0.3, 0.35), Color(0.25, 0.6, 0.98), Color(1.0, 0.8, 0.2), Color(0.3, 0.8, 0.5),
	Color(0.7, 0.42, 0.95), Color(1.0, 0.55, 0.2),
]
const WOOD := Color(0.86, 0.66, 0.42)
const METAL := Color(0.78, 0.8, 0.84)


func build() -> void:
	_rng.seed = 77
	position.y = FLOOR_Y
	_build_cloth()
	_paint_tube(Vector3(15.0, 0.0, -4.5), 0.5, PAINTS[1])
	_paint_can(Vector3(15.0, 0.0, 3.5), PAINTS[0])
	_palette(Vector3(-15.5, 0.0, -2.0))
	_tape_roll(Vector3(-14.0, 0.0, 5.0))
	_big_brush(Vector3(-5.0, 0.0, -11.5), 0.08, PAINTS[4])
	_water_jar(Vector3(12.5, 0.0, -10.5))


func _build_cloth() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(140, 140)
	var material := ShaderMaterial.new()
	material.shader = CLOTH_SHADER
	plane.material = material
	_instance(plane, Vector3.ZERO, self)


## Tube de peinture couché, bouchon ôté, et la peinture qui en sort en flaque.
func _paint_tube(at: Vector3, yaw: float, color: Color) -> void:
	var root := _node(at, self, yaw)
	var tube := _node(Vector3(0.0, 1.0, 0.0), root)
	tube.rotation.z = PI * 0.5
	var body := _cylinder(1.0, 1.0, 5.5, Vector3.ZERO, Color(0.96, 0.96, 0.97), tube)
	body.scale = Vector3(1.0, 1.0, 0.8)
	_cylinder(1.02, 1.02, 2.2, Vector3(0.0, 0.4, 0.0), color, tube).scale = Vector3(1.0, 1.0, 0.8)
	# Bout pincé, côté fermé.
	_box(Vector3(0.3, 0.6, 2.0), Vector3(0.0, -3.0, 0.0), METAL, tube).scale = Vector3(1.0, 1.0, 0.85)
	# Épaule et goulot, côté ouvert.
	_cylinder(0.35, 1.0, 0.7, Vector3(0.0, 3.1, 0.0), Color(0.96, 0.96, 0.97), tube)
	_cylinder(0.32, 0.32, 0.5, Vector3(0.0, 3.6, 0.0), METAL, tube)
	# Flaque qui sort du goulot.
	for i in 4:
		var blob := _sphere(0.55 + i * 0.25, Vector3(-3.9 - i * 0.8, 0.12, _rng.randf_range(-0.3, 0.3)), color, root,
			Vector3(1.3, 0.25, 1.0))
		blob.material_override = _material(color, 0.0, 0.25)
	var cap := _cylinder(0.5, 0.5, 0.7, Vector3(-2.0, 0.35, 2.2), METAL.darkened(0.1), root)
	cap.rotation.z = PI * 0.5


## Pot de peinture ouvert, couvercle posé à côté, coulures et pinceau trempé dedans.
func _paint_can(at: Vector3, color: Color) -> void:
	var root := _node(at)
	_cylinder(1.7, 1.7, 2.6, Vector3(0.0, 1.3, 0.0), METAL, root, 24)
	_cylinder(1.72, 1.72, 1.2, Vector3(0.0, 1.2, 0.0), color.lightened(0.25), root, 24)
	_torus(1.55, 1.8, Vector3(0.0, 2.6, 0.0), METAL.darkened(0.15), root)
	_glossy(_cylinder(1.58, 1.58, 0.06, Vector3(0.0, 2.45, 0.0), color, root, 24), color)
	for i in 5:
		var angle := 0.4 + i * 0.55
		var length := _rng.randf_range(0.5, 1.6)
		var drip := _box(Vector3(0.28, length, 0.1), Vector3(sin(angle) * 1.72, 2.6 - length * 0.5, cos(angle) * 1.72), color, root)
		drip.rotation.y = angle
		_sphere(0.16, Vector3(sin(angle) * 1.74, 2.6 - length, cos(angle) * 1.74), color, root)
	var lid := _cylinder(1.8, 1.8, 0.15, Vector3(2.6, 0.08, 1.8), METAL.darkened(0.05), root, 24)
	lid.rotation.z = 0.05
	_glossy(_sphere(1.0, Vector3(2.6, 0.18, 1.8), color, root, Vector3(1.2, 0.1, 1.0)), color)
	var brush := _brush(color, 1.0)
	brush.position = Vector3(0.3, 1.0, 0.0)
	brush.rotation = Vector3(0.0, 0.0, -0.45)
	root.add_child(brush)


## Palette de peintre en bois : trou pour le pouce et une noisette de chaque couleur.
func _palette(at: Vector3) -> void:
	var root := _node(at, self, -0.35)
	var board := _cylinder(3.4, 3.4, 0.25, Vector3(0.0, 0.13, 0.0), WOOD, root, 32)
	board.scale = Vector3(1.35, 1.0, 1.0)
	_cylinder(0.55, 0.55, 0.27, Vector3(2.6, 0.13, 1.0), Color(0.2, 0.16, 0.14), root)
	for i in PAINTS.size():
		var angle := -2.4 + i * 0.75
		var spot := Vector3(cos(angle) * 3.0, 0.3, sin(angle) * 2.2)
		_glossy(_sphere(0.6, spot, PAINTS[i], root, Vector3(1.0, 0.4, 1.0)), PAINTS[i])
	# Deux couleurs mélangées au centre.
	_glossy(_sphere(0.9, Vector3(-0.4, 0.28, 0.2), PAINTS[1].lerp(PAINTS[2], 0.5), root, Vector3(1.4, 0.22, 1.0)),
		PAINTS[1].lerp(PAINTS[2], 0.5))


func _tape_roll(at: Vector3) -> void:
	var root := _node(at)
	_torus(1.0, 1.9, Vector3(0.0, 0.45, 0.0), Color(0.95, 0.88, 0.6), root).scale = Vector3(1.0, 1.0, 1.0)
	_cylinder(1.0, 1.0, 0.9, Vector3(0.0, 0.45, 0.0), Color(0.72, 0.56, 0.38), root, 24)
	_cylinder(0.9, 0.9, 0.92, Vector3(0.0, 0.45, 0.0), Color(0.93, 0.89, 0.8), root, 24)
	var strip := _box(Vector3(2.6, 0.04, 0.9), Vector3(2.9, 0.02, 0.0), Color(0.95, 0.88, 0.6), root)
	strip.rotation.y = 0.15


## Gros pinceau couché, poils chargés de peinture.
func _big_brush(at: Vector3, yaw: float, color: Color) -> void:
	var brush := _brush(color, 2.2)
	brush.position = at + Vector3(0.0, 0.55, 0.0)
	brush.rotation = Vector3(0.0, yaw, PI * 0.5)
	add_child(brush)
	_glossy(_sphere(1.2, at + Vector3(-6.2, 0.05, 0.3), color, self, Vector3(1.5, 0.12, 1.0)), color)


## Pinceau debout le long de l'axe Y (poils en bas), à la taille [param scale_factor].
func _brush(color: Color, scale_factor: float) -> Node3D:
	var root := Node3D.new()
	root.scale = Vector3.ONE * scale_factor
	_cylinder(0.14, 0.2, 3.4, Vector3(0.0, 2.6, 0.0), PAINTS[0].darkened(0.25), root, 10)
	_sphere(0.15, Vector3(0.0, 4.3, 0.0), PAINTS[0].darkened(0.25), root)
	_cylinder(0.24, 0.22, 0.8, Vector3(0.0, 0.6, 0.0), METAL, root, 12)
	_cylinder(0.24, 0.16, 0.6, Vector3(0.0, -0.1, 0.0), Color(0.9, 0.78, 0.55), root, 12)
	_glossy(_cylinder(0.16, 0.04, 0.4, Vector3(0.0, -0.5, 0.0), color, root, 12), color)
	return root


## Pot en verre plein d'eau teintée, avec trois pinceaux.
func _water_jar(at: Vector3) -> void:
	var root := _node(at)
	var glass := _cylinder(1.4, 1.3, 3.2, Vector3(0.0, 1.6, 0.0), Color(0.85, 0.95, 1.0, 0.3), root, 24)
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cylinder(1.3, 1.25, 2.0, Vector3(0.0, 1.0, 0.0), Color(0.55, 0.55, 0.85, 0.6), root, 24)
	for i in 3:
		var brush := _brush(PAINTS[(i * 2 + 1) % PAINTS.size()], 0.85)
		brush.position = Vector3(0.0, 0.8, 0.0)
		brush.rotation = Vector3(0.25 * cos(i * 2.1), 0.0, 0.25 * sin(i * 2.1))
		root.add_child(brush)


## Peinture fraîche : surface brillante.
func _glossy(instance: MeshInstance3D, color: Color) -> MeshInstance3D:
	instance.material_override = _material(color, 0.0, 0.2)
	return instance
