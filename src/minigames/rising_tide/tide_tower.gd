class_name TideTower
extends Node3D
## Tour de plateformes de « Marée montante », générée à partir d'une graine (identique sur tous
## les pairs). Plateformes traversables par le dessous ; certaines, plus haut, se déplacent.
## Une suite de plateformes fixes, toujours atteignables, garantit qu'on peut grimper.

const HALF_WIDTH: float = 6.5
const THICKNESS: float = 0.4
const DEPTH: float = 2.4
const TOP: float = 420.0
const ROW_GAP_MIN: float = 1.35
const ROW_GAP_MAX: float = 1.85
## Écart horizontal maximal (bord à bord) entre deux plateformes successives du chemin garanti.
const PATH_GAP: float = 1.2
const MOVING_FROM: float = 22.0
const MARKER_STEP: int = 10
const BAND_HEIGHT: float = 40.0
const BAND_COLORS: Array[Color] = [
	Color(0.98, 0.55, 0.45), Color(0.98, 0.78, 0.35), Color(0.55, 0.85, 0.45),
	Color(0.4, 0.78, 0.95), Color(0.65, 0.55, 0.98), Color(0.95, 0.5, 0.8),
]
const MOVING_COLOR: Color = Color(0.28, 0.27, 0.4)

# Données des plateformes, triées par hauteur. L'indice 0 est le sol.
var px: PackedFloat32Array = []
var py: PackedFloat32Array = []
var hw: PackedFloat32Array = [] ## Demi-largeur.
var amp: PackedFloat32Array = [] ## Amplitude du va-et-vient (0 = fixe).
var freq: PackedFloat32Array = []
var phase: PackedFloat32Array = []

var _moving_nodes: Dictionary[int, Node3D] = {}
var _built: bool = false


func is_built() -> bool:
	return _built


func count() -> int:
	return py.size()


## Position horizontale du centre de la plateforme [param index] à l'instant [param time].
func platform_x(index: int, time: float) -> float:
	if amp[index] == 0.0:
		return px[index]
	return px[index] + amp[index] * sin(time * freq[index] + phase[index])


## Premier indice dont la hauteur est >= [param y].
func first_at_or_above(y: float) -> int:
	return py.bsearch(y, true)


func generate(seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	_add(0.0, 0.0, HALF_WIDTH, 0.0, 0.0, 0.0)
	var path_x := 0.0
	var path_half := HALF_WIDTH
	var y := 0.0
	while y < TOP:
		y += rng.randf_range(ROW_GAP_MIN, ROW_GAP_MAX)
		var hardness := clampf(y / 200.0, 0.0, 1.0)
		var min_half := lerpf(1.3, 0.8, hardness)
		var max_half := lerpf(1.9, 1.25, hardness)
		var path_size := rng.randf_range(min_half, max_half)
		var step := minf(path_half, 3.0) + path_size + PATH_GAP
		path_x = clampf(path_x + rng.randf_range(-step, step), -HALF_WIDTH + path_size, HALF_WIDTH - path_size)
		path_half = path_size
		var row_x: Array[float] = [path_x]
		var row_half: Array[float] = [path_size]
		var row_amp: Array[float] = [0.0]
		_add(path_x, y, row_half[0], 0.0, 0.0, 0.0)
		var extras := rng.randi_range(0, 2) if hardness < 0.5 else rng.randi_range(0, 1)
		for i in extras:
			var half := rng.randf_range(min_half, max_half)
			var moving := y > MOVING_FROM and rng.randf() < 0.35
			var swing := rng.randf_range(0.8, 2.2) if moving else 0.0
			var limit := HALF_WIDTH - half - swing
			if limit <= 0.0:
				continue
			var x := rng.randf_range(-limit, limit)
			var free := true
			for j in row_x.size():
				if absf(x - row_x[j]) < half + row_half[j] + swing + row_amp[j] + 0.6:
					free = false
					break
			if not free:
				continue
			row_x.append(x)
			row_half.append(half)
			row_amp.append(swing)
			_add(x, y, half, swing, rng.randf_range(0.7, 1.5), rng.randf_range(0.0, TAU))
	_build_visuals()
	_built = true


func _process(_delta: float) -> void:
	if _moving_nodes.is_empty():
		return
	var game := get_parent() as Minigame
	var time := game.elapsed if game else 0.0
	for index in _moving_nodes:
		_moving_nodes[index].position.x = platform_x(index, time)


func _add(x: float, y: float, half: float, swing: float, speed: float, offset: float) -> void:
	px.append(x)
	py.append(y)
	hw.append(half)
	amp.append(swing)
	freq.append(speed)
	phase.append(offset)


func _build_visuals() -> void:
	var materials: Array[StandardMaterial3D] = []
	for color in BAND_COLORS:
		materials.append(_material(color))
	var moving_material := _material(MOVING_COLOR)
	var top_material := _material(Color(1, 1, 1))
	for index in range(1, count()):
		var band := int(py[index] / BAND_HEIGHT) % BAND_COLORS.size()
		var holder := Node3D.new()
		holder.position = Vector3(platform_x(index, 0.0), py[index], 0.0)
		var body := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(hw[index] * 2.0, THICKNESS, DEPTH)
		box.material = moving_material if amp[index] > 0.0 else materials[band]
		body.mesh = box
		body.position.y = -THICKNESS * 0.5
		holder.add_child(body)
		# Liseré clair sur le dessus : on lit mieux où atterrir.
		var lip := MeshInstance3D.new()
		var lip_box := BoxMesh.new()
		lip_box.size = Vector3(hw[index] * 2.0 + 0.06, 0.08, DEPTH + 0.06)
		lip_box.material = top_material
		lip.mesh = lip_box
		lip.position.y = -0.02
		holder.add_child(lip)
		add_child(holder)
		if amp[index] > 0.0:
			_moving_nodes[index] = holder
			# Flèches sur la face avant : plateforme mobile.
			var arrows := Label3D.new()
			arrows.text = "«   »"
			arrows.font_size = 64
			arrows.pixel_size = 0.008
			arrows.modulate = Color(1.0, 0.85, 0.3)
			arrows.outline_size = 0
			arrows.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			arrows.position = Vector3(0.0, -THICKNESS * 0.5, DEPTH * 0.5 + 0.02)
			holder.add_child(arrows)
	# Sol, murs, fond et repères de hauteur.
	var ground := MeshInstance3D.new()
	var ground_box := BoxMesh.new()
	ground_box.size = Vector3(HALF_WIDTH * 2.0, 4.0, DEPTH + 1.0)
	ground_box.material = _material(Color(0.45, 0.4, 0.5))
	ground.mesh = ground_box
	ground.position.y = -2.0
	add_child(ground)
	var wall_material := _material(Color(0.32, 0.3, 0.42))
	for side in [-1.0, 1.0]:
		var wall := MeshInstance3D.new()
		var wall_box := BoxMesh.new()
		wall_box.size = Vector3(1.2, TOP + 30.0, DEPTH + 1.0)
		wall_box.material = wall_material
		wall.mesh = wall_box
		wall.position = Vector3(side * (HALF_WIDTH + 0.6), TOP * 0.5 + 5.0, 0.0)
		add_child(wall)
	var back := MeshInstance3D.new()
	var back_box := BoxMesh.new()
	back_box.size = Vector3(HALF_WIDTH * 2.0, TOP + 30.0, 0.4)
	back_box.material = _material(Color(0.86, 0.88, 0.96))
	back.mesh = back_box
	back.position = Vector3(0.0, TOP * 0.5 + 5.0, -DEPTH * 0.5 - 0.3)
	add_child(back)
	var line_material := _material(Color(0.7, 0.74, 0.88))
	for meters in range(MARKER_STEP, int(TOP), MARKER_STEP):
		var line := MeshInstance3D.new()
		var line_box := BoxMesh.new()
		line_box.size = Vector3(HALF_WIDTH * 2.0, 0.08, 0.05)
		line_box.material = line_material
		line.mesh = line_box
		line.position = Vector3(0.0, meters, -DEPTH * 0.5 - 0.08)
		add_child(line)
		for side in [-1.0, 1.0]:
			var label := Label3D.new()
			label.text = "%d m" % meters
			label.font_size = 64
			label.pixel_size = 0.01
			label.outline_size = 14
			label.modulate = Color(1, 1, 1)
			label.outline_modulate = Color(0.2, 0.18, 0.3)
			label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			label.position = Vector3(side * (HALF_WIDTH + 0.6), meters, DEPTH * 0.5 + 0.55)
			add_child(label)


func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.7
	return material
