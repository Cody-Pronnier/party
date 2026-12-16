class_name SlotTrack
extends Node3D
## Circuit du mini-jeu « Course sur rails », généré par code à l'identique sur tous les pairs.
##
## Le tracé est décrit par une liste de segments (lignes droites et arcs) suivie par une
## « tortue », puis échantillonné tous les [constant SAMPLE_STEP] mètres. Pour chaque
## échantillon on connaît la position, la direction et la courbure (1 / rayon) de la ligne
## centrale. Toutes les voitures roulent physiquement sur cette ligne centrale : les couloirs
## ne sont qu'un décalage visuel, ce qui rend la course équitable quel que soit le couloir.

const SAMPLE_STEP: float = 0.25
const LANE_SPACING: float = 1.3
const BORDER: float = 0.9
const CURB_WIDTH: float = 0.45

const ASPHALT := Color(0.2, 0.21, 0.25)
const SLOT := Color(0.06, 0.06, 0.08)
const CURB_RED := Color(0.85, 0.2, 0.2)
const CURB_WHITE := Color(0.95, 0.95, 0.95)

var length: float = 0.0
var lane_count: int = 2
var half_width: float = 2.0

var _points: PackedVector3Array = []
var _directions: PackedVector3Array = []
## Courbure signée (positive = virage vers la droite de la voiture).
var _curvatures: PackedFloat32Array = []


## Construit le tracé pour [param lanes] couloirs, puis son maillage.
func build(lanes: int) -> void:
	lane_count = maxi(lanes, 2)
	half_width = (lane_count - 1) * 0.5 * LANE_SPACING + BORDER
	_generate_centerline()
	_build_meshes()


# --- Requêtes (tous les pairs) -----------------------------------------------------------

func lane_offset(lane: int) -> float:
	return (lane - (lane_count - 1) * 0.5) * LANE_SPACING


## Position sur le couloir [param lane] à la distance [param distance] (cumulée, tours compris).
func position_at(distance: float, lane: int) -> Vector3:
	var f := fposmod(distance, length) / SAMPLE_STEP
	var i := int(f) % _points.size()
	var j := (i + 1) % _points.size()
	var center := _points[i].lerp(_points[j], f - floorf(f))
	return center + _right(direction_at(distance)) * lane_offset(lane)


func direction_at(distance: float) -> Vector3:
	var f := fposmod(distance, length) / SAMPLE_STEP
	var i := int(f) % _points.size()
	var j := (i + 1) % _points.size()
	return _directions[i].slerp(_directions[j], f - floorf(f)).normalized()


func curvature_at(distance: float) -> float:
	return _curvatures[int(fposmod(distance, length) / SAMPLE_STEP) % _curvatures.size()]


## Vitesse maximale sans dérapage à cette distance, pour une adhérence latérale [param grip].
func safe_speed_at(distance: float, grip: float, max_speed: float) -> float:
	var k := absf(curvature_at(distance))
	return max_speed if k < 0.001 else minf(sqrt(grip / k), max_speed)


## Boîte englobante du circuit (bordures comprises), pour cadrer la caméra.
func get_bounds() -> AABB:
	var box := AABB(_points[0], Vector3.ZERO)
	for p in _points:
		box = box.expand(p)
	return box.grow(half_width + CURB_WIDTH)


func _right(direction: Vector3) -> Vector3:
	return direction.cross(Vector3.UP).normalized()


# --- Génération du tracé -----------------------------------------------------------------

## Rectangle aux coins de rayons différents, avec une chicane sur la ligne opposée au départ.
## Les rayons grandissent avec la largeur de piste pour que le couloir intérieur reste roulable.
func _segments() -> Array[Vector3]:
	# Vector3(type, valeur, rayon) : type 0 = droite (valeur = longueur), 1 = arc (valeur = angle).
	var k := half_width + 1.0
	var r: Array[float] = [9.0 + k, 5.0 + k, 7.0 + k, 4.0 + k]
	var width := 34.0 + 2.0 * k
	var height := 22.0 + 2.0 * k
	var chicane_radius := 3.0 + k
	var chicane_angle := deg_to_rad(35.0)
	var chicane_length := 4.0 * chicane_radius * sin(chicane_angle)
	var bottom := width - r[1] - r[2]
	var before := maxf((bottom - chicane_length) * 0.35, 0.5)
	var after := bottom - chicane_length - before
	return [
		Vector3(0, width - r[3] - r[0], 0),
		Vector3(1, PI * 0.5, r[0]),
		Vector3(0, height - r[0] - r[1], 0),
		Vector3(1, PI * 0.5, r[1]),
		Vector3(0, before, 0),
		Vector3(1, chicane_angle, chicane_radius),
		Vector3(1, -chicane_angle, chicane_radius),
		Vector3(1, -chicane_angle, chicane_radius),
		Vector3(1, chicane_angle, chicane_radius),
		Vector3(0, after, 0),
		Vector3(1, PI * 0.5, r[2]),
		Vector3(0, height - r[2] - r[3], 0),
		Vector3(1, PI * 0.5, r[3]),
	]


func _generate_centerline() -> void:
	_points.clear()
	_directions.clear()
	_curvatures.clear()
	var position := Vector3.ZERO
	var heading := PI * 0.5 # Première ligne droite (la plus longue) orientée vers +X.
	var carry := 0.0 # Distance déjà parcourue dans le pas courant (pour un pas régulier).
	for segment in _segments():
		var is_arc := segment.x > 0.5
		var segment_length := absf(segment.y) * segment.z if is_arc else segment.y
		var curvature := (signf(segment.y) / segment.z) if is_arc else 0.0
		var travelled := 0.0
		while travelled < segment_length:
			var step := minf(SAMPLE_STEP - carry, segment_length - travelled)
			# Intégration au point milieu (précise pour les arcs).
			var mid_heading := heading - curvature * step * 0.5
			position += Vector3(sin(mid_heading), 0.0, cos(mid_heading)) * step
			heading -= curvature * step
			travelled += step
			carry += step
			if carry >= SAMPLE_STEP - 0.0001:
				carry = 0.0
				_points.append(position)
				_directions.append(Vector3(sin(heading), 0.0, cos(heading)))
				_curvatures.append(curvature)
	length = _points.size() * SAMPLE_STEP
	# Centre le circuit sur l'origine.
	var center := Vector3.ZERO
	for p in _points:
		center += p
	center /= _points.size()
	for i in _points.size():
		_points[i] -= center


# --- Maillage ----------------------------------------------------------------------------

func _build_meshes() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := _points.size()
	for i in count:
		var j := (i + 1) % count
		var curve := absf(_curvatures[i]) > 0.001
		# Bordures rouges et blanches dans les virages, grises ailleurs.
		var curb_color := (CURB_RED if int(i * SAMPLE_STEP / 1.2) % 2 == 0 else CURB_WHITE) if curve else ASPHALT.lightened(0.25)
		_ribbon(st, i, j, -half_width, half_width, 0.0, ASPHALT)
		_ribbon(st, i, j, -half_width - CURB_WIDTH, -half_width, 0.01, curb_color)
		_ribbon(st, i, j, half_width, half_width + CURB_WIDTH, 0.01, curb_color)
		for lane in lane_count:
			var offset := lane_offset(lane)
			_ribbon(st, i, j, offset - 0.05, offset + 0.05, 0.012, SLOT)
	# Ligne de départ / arrivée en damier.
	var cells := int(half_width * 2.0 / 0.5)
	for row in 2:
		for cell in cells:
			var color := Color.WHITE if (row + cell) % 2 == 0 else Color.BLACK
			var a := -half_width + cell * 0.5
			_quad_at(st, row * 0.5 - 0.5, a, a + 0.5, 0.02, color)
	st.generate_normals()
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.75
	var instance := MeshInstance3D.new()
	instance.name = "TrackMesh"
	instance.mesh = st.commit()
	instance.material_override = material
	add_child(instance)


func _ribbon(st: SurfaceTool, i: int, j: int, from: float, to: float, height: float, color: Color) -> void:
	var ri := _right(_directions[i])
	var rj := _right(_directions[j])
	var up := Vector3.UP * height
	_add_quad(st, _points[i] + ri * from + up, _points[i] + ri * to + up,
			_points[j] + rj * to + up, _points[j] + rj * from + up, color)


## Petit quadrilatère perpendiculaire à la piste, à [param along] mètres de la ligne de départ.
func _quad_at(st: SurfaceTool, along: float, from: float, to: float, height: float, color: Color) -> void:
	var d0 := direction_at(along)
	var p0 := position_at(along, 0) - _right(d0) * lane_offset(0)
	var p1 := position_at(along + 0.5, 0) - _right(direction_at(along + 0.5)) * lane_offset(0)
	var r := _right(d0)
	var up := Vector3.UP * height
	_add_quad(st, p0 + r * from + up, p0 + r * to + up, p1 + r * to + up, p1 + r * from + up, color)


func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	st.set_color(color)
	# Ordre des sommets choisi pour que la face soit visible depuis le dessus.
	for v in [a, c, b, a, d, c]:
		st.add_vertex(v)
