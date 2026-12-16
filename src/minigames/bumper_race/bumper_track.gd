class_name BumperTrack
extends Node3D
## Circuit flottant des « Autos tamponneuses », généré par code à l'identique sur tous les pairs.
##
## Comme pour la Course sur rails, le tracé est une suite de lignes droites et d'arcs suivie
## par une « tortue », échantillonnée tous les [constant SAMPLE_STEP] mètres. Ici la ligne
## centrale ne sert qu'à mesurer la progression (tours) et à guider les IA : les voitures roulent
## librement sur une dalle sans rambarde, au-dessus du vide.

const SAMPLE_STEP: float = 0.25
const HALF_WIDTH: float = 4.4
const THICKNESS: float = 0.8
## Rayon de recherche (en échantillons) autour du dernier point connu d'une voiture.
const SEARCH_WINDOW: int = 48
## Position de la ligne de départ sur la première ligne droite (mètres).
const START_LINE_AT: float = 10.0

const ROAD := Color(0.24, 0.2, 0.38)
const ROAD_LINE := Color(0.95, 0.85, 0.4)
const SIDE := Color(0.13, 0.1, 0.22)
const EDGE_COLORS: Array[Color] = [Color(1.0, 0.3, 0.6), Color(0.3, 0.85, 1.0)]

var length: float = 0.0

var _points: PackedVector3Array = []
var _directions: PackedVector3Array = []


func build() -> void:
	_generate_centerline()
	_build_meshes()
	_build_collision()


# --- Requêtes (tous les pairs) -----------------------------------------------------------

func sample_count() -> int:
	return _points.size()


func point(index: int) -> Vector3:
	return _points[posmod(index, _points.size())]


func direction(index: int) -> Vector3:
	return _directions[posmod(index, _directions.size())]


func right(index: int) -> Vector3:
	return direction(index).cross(Vector3.UP).normalized()


## Point de la ligne centrale à [param distance] mètres (cumulés, tours compris).
func point_at(distance: float) -> Vector3:
	return point(int(fposmod(distance, length) / SAMPLE_STEP))


## Échantillon le plus proche de [param at]. [param hint] < 0 : recherche sur tout le tracé.
func nearest_index(at: Vector3, hint: int = -1) -> int:
	var best := 0
	var best_distance := INF
	var from := 0 if hint < 0 else hint - SEARCH_WINDOW
	var to := _points.size() if hint < 0 else hint + SEARCH_WINDOW
	for i in range(from, to):
		var p := _points[posmod(i, _points.size())]
		var d := Vector2(p.x - at.x, p.z - at.z).length_squared()
		if d < best_distance:
			best_distance = d
			best = posmod(i, _points.size())
	return best


## Décalage latéral signé de [param at] par rapport à la ligne centrale (droite > 0).
func lateral_offset(at: Vector3, index: int) -> float:
	return (at - point(index)).dot(right(index))


## Boîte englobante du circuit, pour cadrer la caméra et poser le décor.
func get_bounds() -> AABB:
	var box := AABB(_points[0], Vector3.ZERO)
	for p in _points:
		box = box.expand(p)
	return box.grow(HALF_WIDTH + 0.5)


# --- Génération du tracé -----------------------------------------------------------------

## Rectangle aux coins arrondis, avec une bosse (virage-contre-virage) sur chaque grand côté.
func _segments() -> Array[Vector3]:
	# Vector3(type, valeur, rayon) : type 0 = droite (valeur = longueur), 1 = arc (valeur = angle).
	var corner := 5.5
	var bump_radius := 4.5
	var bump_angle := deg_to_rad(38.0)
	# Grand côté : longue ligne droite (grille de départ), bosse, courte ligne droite.
	var side_long := 11.0
	var side_short := 3.0
	var short := 6.0
	var bump: Array[Vector3] = [
		Vector3(1, -bump_angle, bump_radius), Vector3(1, 2.0 * bump_angle, bump_radius), Vector3(1, -bump_angle, bump_radius),
	]
	var result: Array[Vector3] = []
	for half in 2:
		result.append(Vector3(0, side_long, 0))
		result.append_array(bump)
		result.append(Vector3(0, side_short, 0))
		result.append(Vector3(1, PI * 0.5, corner))
		result.append(Vector3(0, short, 0))
		result.append(Vector3(1, PI * 0.5, corner))
	return result


func _generate_centerline() -> void:
	_points.clear()
	_directions.clear()
	var position := Vector3.ZERO
	var heading := PI * 0.5 # Ligne de départ orientée vers +X.
	var carry := 0.0
	for segment in _segments():
		var is_arc := segment.x > 0.5
		var segment_length := absf(segment.y) * segment.z if is_arc else segment.y
		var curvature := (signf(segment.y) / segment.z) if is_arc else 0.0
		var travelled := 0.0
		while travelled < segment_length:
			var step := minf(SAMPLE_STEP - carry, segment_length - travelled)
			var mid_heading := heading - curvature * step * 0.5
			position += Vector3(sin(mid_heading), 0.0, cos(mid_heading)) * step
			heading -= curvature * step
			travelled += step
			carry += step
			if carry >= SAMPLE_STEP - 0.0001:
				carry = 0.0
				_points.append(position)
				_directions.append(Vector3(sin(heading), 0.0, cos(heading)))
	length = _points.size() * SAMPLE_STEP
	# La ligne de départ est placée vers la fin de la longue ligne droite, pour que la grille
	# (derrière elle) tienne sur le plat : on décale les échantillons pour qu'elle soit l'indice 0.
	var start := int(START_LINE_AT / SAMPLE_STEP)
	_points = _points.slice(start) + _points.slice(0, start)
	_directions = _directions.slice(start) + _directions.slice(0, start)
	# Centre le circuit sur l'origine, en gardant la ligne de départ en bas de l'écran.
	var center := Vector3.ZERO
	for p in _points:
		center += p
	center /= _points.size()
	for i in _points.size():
		_points[i] -= center
	# Demi-tour autour de la verticale (conserve l'orientation des faces) pour que la ligne
	# droite de départ soit au premier plan (z > 0).
	if _points[0].z < 0.0:
		for i in _points.size():
			_points[i] = Vector3(-_points[i].x, 0.0, -_points[i].z)
			_directions[i] = Vector3(-_directions[i].x, 0.0, -_directions[i].z)


# --- Maillage et collision ---------------------------------------------------------------

func _build_meshes() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := _points.size()
	for i in count:
		var j := (i + 1) % count
		var ri := right(i)
		var rj := right(j)
		var l0 := _points[i] - ri * HALF_WIDTH
		var r0 := _points[i] + ri * HALF_WIDTH
		var l1 := _points[j] - rj * HALF_WIDTH
		var r1 := _points[j] + rj * HALF_WIDTH
		var down := Vector3.DOWN * THICKNESS
		_add_quad(st, l0, r0, r1, l1, ROAD)
		# Flancs et dessous de la dalle.
		_add_quad(st, r0, r0 + down, r1 + down, r1, SIDE)
		_add_quad(st, l1, l1 + down, l0 + down, l0, SIDE)
		_add_quad(st, l0 + down, l1 + down, r1 + down, r0 + down, SIDE.darkened(0.3))
		# Pointillés centraux.
		if int(i * SAMPLE_STEP / 1.5) % 2 == 0:
			var up := Vector3.UP * 0.01
			_add_quad(st, _points[i] - ri * 0.08 + up, _points[i] + ri * 0.08 + up,
				_points[j] + rj * 0.08 + up, _points[j] - rj * 0.08 + up, ROAD_LINE)
	# Ligne de départ / arrivée en damier.
	var cells := int(HALF_WIDTH * 2.0 / 0.6)
	for row in 2:
		for cell in cells:
			var color := Color.WHITE if (row + cell) % 2 == 0 else Color(0.08, 0.08, 0.1)
			var a := -HALF_WIDTH + cell * 0.6
			var i0 := row * 2
			var i1 := row * 2 + 2
			var up := Vector3.UP * 0.015
			_add_quad(st, point(i0) + right(i0) * a + up, point(i0) + right(i0) * (a + 0.6) + up,
				point(i1) + right(i1) * (a + 0.6) + up, point(i1) + right(i1) * a + up, color)
	st.generate_normals()
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.7
	var instance := MeshInstance3D.new()
	instance.name = "TrackMesh"
	instance.mesh = st.commit()
	instance.material_override = material
	add_child(instance)
	_build_neon_edges()


## Néons le long des bords (en tronçons alternés rose / cyan) : le vide se voit bien.
func _build_neon_edges() -> void:
	for color_index in EDGE_COLORS.size():
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var count := _points.size()
		for i in count:
			if int(i * SAMPLE_STEP / 2.0) % 2 != color_index:
				continue
			var j := (i + 1) % count
			for side: float in [-1.0, 1.0]:
				var a := _points[i] + right(i) * side * HALF_WIDTH
				var b := _points[j] + right(j) * side * HALF_WIDTH
				var up := Vector3.UP * 0.12
				var inward_a := -right(i) * side * 0.12
				var inward_b := -right(j) * side * 0.12
				_add_quad(st, a + inward_a, a + up, b + up, b + inward_b, Color.WHITE)
				_add_quad(st, a + up, a + Vector3.DOWN * 0.15, b + Vector3.DOWN * 0.15, b + up, Color.WHITE)
		st.generate_normals()
		var material := StandardMaterial3D.new()
		material.albedo_color = EDGE_COLORS[color_index]
		material.emission_enabled = true
		material.emission = EDGE_COLORS[color_index]
		material.emission_energy_multiplier = 2.5
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		var instance := MeshInstance3D.new()
		instance.name = "Neon%d" % color_index
		instance.mesh = st.commit()
		instance.material_override = material
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(instance)


## Collision : la surface de la piste uniquement (les flancs ne doivent pas retenir les voitures).
func _build_collision() -> void:
	var faces := PackedVector3Array()
	var count := _points.size()
	for i in count:
		var j := (i + 1) % count
		var l0 := _points[i] - right(i) * HALF_WIDTH
		var r0 := _points[i] + right(i) * HALF_WIDTH
		var l1 := _points[j] - right(j) * HALF_WIDTH
		var r1 := _points[j] + right(j) * HALF_WIDTH
		faces.append_array([l0, r1, r0, l0, l1, r1])
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var body := StaticBody3D.new()
	body.name = "TrackBody"
	body.collision_layer = 1
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	add_child(body)


func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	st.set_color(color)
	# Même ordre de sommets que la Course sur rails (face visible depuis le dessus).
	for v in [a, c, b, a, d, c]:
		st.add_vertex(v)
