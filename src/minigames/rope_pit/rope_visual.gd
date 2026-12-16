class_name RopeVisual
extends MultiMeshInstance3D
## Corde entre un joueur et l'anneau (tous les pairs) : une chaîne de petits cylindres qui
## pend quand la corde est lâche et se tend en ligne droite sinon. Le dernier tronçon porte
## la couleur du joueur.

const SEGMENTS: int = 12
const THICKNESS: float = 0.055

var _start := Vector3.ZERO
var _end := Vector3.ZERO
var _slack: float = 0.0


func _init(color: Color) -> void:
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = THICKNESS
	cylinder.bottom_radius = THICKNESS
	cylinder.height = 1.0
	cylinder.radial_segments = 6
	cylinder.rings = 1
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = 0.9
	cylinder.material = material
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = cylinder
	multimesh.instance_count = SEGMENTS
	var rope_color := Color(0.86, 0.72, 0.5)
	for i in SEGMENTS:
		var tinted := i >= SEGMENTS - 2
		multimesh.set_instance_color(i, color if tinted else rope_color.darkened(0.08 * (i % 2)))
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


## [param slack] : longueur de corde en trop (0 = tendue).
func update_rope(from: Vector3, to: Vector3, slack: float) -> void:
	_start = from
	_end = to
	_slack = slack
	var previous := _point(0.0)
	for i in SEGMENTS:
		var next := _point(float(i + 1) / SEGMENTS)
		var segment := next - previous
		var length := segment.length()
		var basis := Basis()
		if length > 0.0001:
			var up := segment / length
			var side := up.cross(Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT).normalized()
			basis = Basis(side, up * length, side.cross(up))
		multimesh.set_instance_transform(i, Transform3D(basis, (previous + next) * 0.5))
		previous = next


func _point(t: float) -> Vector3:
	var point := _start.lerp(_end, t)
	var sag := minf(_slack, 2.0) * 0.55
	point.y -= sag * 4.0 * t * (1.0 - t)
	point.y = maxf(point.y, 0.06)
	return point
