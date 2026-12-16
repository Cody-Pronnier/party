class_name AbsurdQuizScenery
extends SceneryKit
## Décor du « Quiz absurde » : un plateau de jeu télévisé. Sol laqué aux anneaux néon, mur
## d'écrans LED encadré d'ampoules qui clignotent en chenillard, rampe de projecteurs dont les
## faisceaux balaient la scène, et public dans l'ombre qui agite des bâtons lumineux.

const FLOOR_SHADER: Shader = preload("res://src/minigames/absurd_quiz/environment/stage_floor.gdshader")
const LED_SHADER: Shader = preload("res://src/minigames/absurd_quiz/environment/led_wall.gdshader")
const FLOOR_Y: float = -6.0
const WALL_Z: float = -36.0
const NEON: Array[Color] = [
	Color(1.0, 0.3, 0.75), Color(0.25, 0.85, 1.0), Color(1.0, 0.8, 0.25), Color(0.5, 1.0, 0.45),
	Color(0.75, 0.45, 1.0),
]

var _bulbs_on: StandardMaterial3D
var _bulbs_off: StandardMaterial3D
var _bulbs: Array[MeshInstance3D] = []
var _beams: Array[Node3D] = []
var _sticks: Array[Node3D] = []
var _time: float = 0.0
var _chase_step: int = 0
var _chase_left: float = 0.0


func build() -> void:
	_rng.seed = 9
	_bulbs_on = _material(Color(1.0, 0.85, 0.45), 4.0)
	_bulbs_off = _material(Color(0.45, 0.32, 0.2), 0.3)
	var plane := PlaneMesh.new()
	plane.size = Vector2(140.0, 140.0)
	var floor_material := ShaderMaterial.new()
	floor_material.shader = FLOOR_SHADER
	plane.material = floor_material
	_instance(plane, Vector3(0.0, FLOOR_Y, -20.0), self)
	_led_wall()
	_truss()
	for side: float in [-1.0, 1.0]:
		_audience(side)
		_speaker_tower(Vector3(side * 26.0, FLOOR_Y, WALL_Z + 6.0))


func _process(delta: float) -> void:
	_time += delta
	_chase_left -= delta
	if _chase_left <= 0.0:
		_chase_left = 0.12
		_chase_step += 1
		for i in _bulbs.size():
			_bulbs[i].material_override = _bulbs_on if (i + _chase_step) % 3 != 0 else _bulbs_off
	for i in _beams.size():
		_beams[i].rotation.z = sin(_time * (0.5 + i * 0.13) + i * 1.9) * 0.5
		_beams[i].rotation.x = cos(_time * (0.4 + i * 0.07) + i) * 0.25
	for i in _sticks.size():
		_sticks[i].rotation.z = sin(_time * 4.0 + i * 0.9) * 0.6


## Grand mur d'écrans au fond, cadre d'ampoules autour.
func _led_wall() -> void:
	var size := Vector2(64.0, 22.0)
	var center := Vector3(0.0, FLOOR_Y + size.y * 0.5 + 1.0, WALL_Z)
	var quad := QuadMesh.new()
	quad.size = size
	var material := ShaderMaterial.new()
	material.shader = LED_SHADER
	quad.material = material
	_instance(quad, center, self)
	_box(Vector3(size.x + 2.0, size.y + 2.0, 0.5), center + Vector3(0.0, 0.0, -0.3), Color(0.12, 0.08, 0.2))
	var step := 1.6
	var columns := int(size.x / step)
	var rows := int(size.y / step)
	for i in columns + 1:
		for y in [-1.0, 1.0]:
			_bulb(center + Vector3(-size.x * 0.5 + i * step, y * (size.y * 0.5 + 0.5), 0.3))
	for j in range(1, rows):
		for x in [-1.0, 1.0]:
			_bulb(center + Vector3(x * (size.x * 0.5 + 0.5), -size.y * 0.5 + j * step, 0.3))


func _bulb(at: Vector3) -> void:
	var bulb := _sphere(0.3, at, Color.WHITE)
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bulbs.append(bulb)


## Rampe de projecteurs en hauteur ; chaque projecteur projette un faisceau coloré qui balaie.
func _truss() -> void:
	var y := 15.0
	var z := -24.0
	var metal := Color(0.55, 0.55, 0.62)
	for dz in [-0.6, 0.6]:
		for dy in [-0.6, 0.6]:
			_box(Vector3(70.0, 0.15, 0.15), Vector3(0.0, y + dy, z + dz), metal)
	for i in 36:
		var brace := _box(Vector3(0.1, 1.7, 0.1), Vector3(-35.0 + i * 2.0, y, z + 0.6), metal)
		brace.rotation.z = 0.6 if i % 2 == 0 else -0.6
	for i in 6:
		var x := -25.0 + i * 10.0
		var color := NEON[i % NEON.size()]
		var fixture := _node(Vector3(x, y - 1.0, z), self)
		_cylinder(0.6, 0.45, 1.1, Vector3(0.0, -0.4, 0.0), Color(0.15, 0.15, 0.2), fixture, 12)
		_glow(_cylinder(0.42, 0.42, 0.05, Vector3(0.0, -0.97, 0.0), color, fixture, 12), color, 5.0)
		var beam_pivot := _node(Vector3(0.0, -1.0, 0.0), fixture)
		var beam := _cylinder(0.4, 3.2, 20.0, Vector3(0.0, -10.0, 0.0), color, beam_pivot, 16)
		beam.material_override = _beam_material(color)
		beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_beams.append(beam_pivot)


func _beam_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.albedo_color = Color(color, 0.06)
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.disable_receive_shadows = true
	return material


## Public en gradins sur le côté : silhouettes sombres et bâtons lumineux qui s'agitent.
func _audience(side: float) -> void:
	var dark := Color(0.13, 0.08, 0.22)
	for row in 4:
		var top := FLOOR_Y + (row + 1) * 0.9
		var x0 := side * (19.0 + row * 2.4)
		_box(Vector3(2.4, (row + 1) * 0.9, 34.0), Vector3(x0, FLOOR_Y + (row + 1) * 0.45, -22.0), dark.darkened(0.3))
		for i in 15:
			if _rng.randf() < 0.18:
				continue
			var person := _node(Vector3(x0 + _rng.randf_range(-0.3, 0.3), top, -37.0 + i * 2.1))
			_sphere(0.6, Vector3(0.0, 0.6, 0.0), dark, person, Vector3(1.0, 1.1, 0.9))
			_sphere(0.4, Vector3(0.0, 1.55, 0.0), dark.lightened(0.05), person)
			if _rng.randf() < 0.6:
				var stick := _node(Vector3(-side * 0.2, 1.2, 0.3), person)
				var color := NEON[_rng.randi() % NEON.size()]
				_glow(_cylinder(0.08, 0.08, 1.2, Vector3(0.0, 0.6, 0.0), color, stick, 6), color, 4.0)
				_sticks.append(stick)


## Colonne d'enceintes avec un néon.
func _speaker_tower(at: Vector3) -> void:
	var root := _node(at)
	for i in 3:
		var y := 1.6 + i * 3.1
		_box(Vector3(3.0, 3.0, 2.4), Vector3(0.0, y, 0.0), Color(0.1, 0.08, 0.14), root)
		_cylinder(1.0, 1.0, 0.1, Vector3(0.0, y, 1.21), Color(0.22, 0.2, 0.28), root, 20).rotation.x = PI * 0.5
		_cylinder(0.35, 0.35, 0.12, Vector3(0.0, y, 1.25), Color(0.05, 0.05, 0.08), root, 16).rotation.x = PI * 0.5
	_glow(_box(Vector3(3.1, 0.15, 2.5), Vector3(0.0, 9.6, 0.0), NEON[0], root), NEON[0], 4.0)
