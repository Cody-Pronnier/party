class_name BlastProps
extends RefCounted
## Fabrique des visuels de « Labyrinthe explosif » : bombes, flammes et bonus.

enum Bonus { BOMB, RANGE, SPEED }

const BONUS_COLORS: Array[Color] = [Color(0.25, 0.55, 1.0), Color(1.0, 0.45, 0.15), Color(0.25, 0.85, 0.45)]
const INK: Color = Color(0.11, 0.07, 0.22)


## Bombe : boule sombre cerclée de la couleur du poseur, mèche et étincelle ; elle gonfle de
## plus en plus vite jusqu'à l'explosion.
class BombVisual:
	extends Node3D

	var fuse: float = 2.5
	var _age: float = 0.0
	var _body: Node3D
	var _spark: MeshInstance3D

	func _init(color: Color, fuse_time: float) -> void:
		fuse = fuse_time
		_body = Node3D.new()
		add_child(_body)
		var sphere := SphereMesh.new()
		sphere.radius = 0.4
		sphere.height = 0.8
		sphere.material = BlastProps.material(Color(0.16, 0.14, 0.26), 0.25)
		var ball := MeshInstance3D.new()
		ball.mesh = sphere
		ball.position.y = 0.42
		_body.add_child(ball)
		var band_mesh := TorusMesh.new()
		band_mesh.inner_radius = 0.36
		band_mesh.outer_radius = 0.44
		band_mesh.material = BlastProps.material(color, 0.4, 0.6)
		var band := MeshInstance3D.new()
		band.mesh = band_mesh
		band.position.y = 0.42
		_body.add_child(band)
		var fuse_mesh := CylinderMesh.new()
		fuse_mesh.top_radius = 0.05
		fuse_mesh.bottom_radius = 0.07
		fuse_mesh.height = 0.25
		fuse_mesh.material = BlastProps.material(Color(0.85, 0.75, 0.55))
		var fuse_node := MeshInstance3D.new()
		fuse_node.mesh = fuse_mesh
		fuse_node.position.y = 0.9
		_body.add_child(fuse_node)
		var spark_mesh := SphereMesh.new()
		spark_mesh.radius = 0.1
		spark_mesh.height = 0.2
		spark_mesh.material = BlastProps.material(Color(1.0, 0.85, 0.3), 0.5, 3.0)
		_spark = MeshInstance3D.new()
		_spark.mesh = spark_mesh
		_spark.position.y = 1.05
		_spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_body.add_child(_spark)

	func _process(delta: float) -> void:
		_age += delta
		var urgency := clampf(_age / fuse, 0.0, 1.0)
		var pulse := sin(_age * lerpf(6.0, 26.0, urgency)) * 0.5 + 0.5
		var swell := 1.0 + pulse * lerpf(0.04, 0.16, urgency)
		_body.scale = Vector3(swell, 2.0 - swell, swell)
		_spark.scale = Vector3.ONE * (0.7 + randf() * 0.6)


static func make_bomb(color: Color, fuse: float) -> Node3D:
	var bomb := BombVisual.new(color, fuse)
	bomb.scale = Vector3.ONE * 0.3
	bomb.create_tween().tween_property(bomb, ^"scale", Vector3.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return bomb


## Flamme d'une case : cube lumineux qui jaillit puis se dissipe en [param duration] s.
static func make_flame(duration: float, is_center: bool) -> Node3D:
	var root := Node3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(BlastGrid.TILE * 0.92, 0.7, BlastGrid.TILE * 0.92)
	mesh.material = material(Color(1.0, 0.55, 0.15) if not is_center else Color(1.0, 0.85, 0.3), 0.6, 2.5)
	var core := MeshInstance3D.new()
	core.mesh = mesh
	core.position.y = 0.35
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(core)
	root.scale = Vector3(0.4, 0.2, 0.4)
	var tween := root.create_tween()
	tween.tween_property(root, ^"scale", Vector3(1.0, 1.2, 1.0), 0.08).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(root, ^"scale", Vector3(0.85, 0.8, 0.85), duration - 0.2)
	tween.tween_property(root, ^"scale", Vector3(0.1, 0.05, 0.1), 0.12)
	tween.tween_callback(root.queue_free)
	return root


## Bonus posé au sol : socle coloré qui flotte, avec un symbole en relief.
static func make_bonus(kind: Bonus) -> Node3D:
	var root := Node3D.new()
	var color := BONUS_COLORS[kind]
	var base_mesh := BoxMesh.new()
	base_mesh.size = Vector3(0.7, 0.18, 0.7)
	base_mesh.material = material(color, 0.4, 0.4)
	var base := MeshInstance3D.new()
	base.mesh = base_mesh
	base.position.y = 0.3
	root.add_child(base)
	var icon := MeshInstance3D.new()
	icon.position.y = 0.62
	match kind:
		Bonus.BOMB:
			var sphere := SphereMesh.new()
			sphere.radius = 0.22
			sphere.height = 0.44
			sphere.material = material(Color(0.16, 0.14, 0.26), 0.25)
			icon.mesh = sphere
		Bonus.RANGE:
			var cone := CylinderMesh.new()
			cone.top_radius = 0.0
			cone.bottom_radius = 0.24
			cone.height = 0.5
			cone.material = material(Color(1.0, 0.8, 0.2), 0.5, 1.5)
			icon.mesh = cone
		Bonus.SPEED:
			var arrow := CylinderMesh.new()
			arrow.top_radius = 0.0
			arrow.bottom_radius = 0.22
			arrow.height = 0.45
			arrow.radial_segments = 3
			arrow.material = material(Color.WHITE, 0.5, 0.6)
			icon.mesh = arrow
			icon.rotation.x = PI * 0.5
	root.add_child(icon)
	var bob := root.create_tween().set_loops()
	bob.tween_property(root, ^"position:y", 0.12, 0.5).set_trans(Tween.TRANS_SINE).as_relative()
	bob.tween_property(root, ^"position:y", -0.12, 0.5).set_trans(Tween.TRANS_SINE).as_relative()
	root.create_tween().set_loops().tween_property(icon, ^"rotation:y", TAU, 2.0).as_relative()
	return root


static func material(color: Color, roughness: float = 0.6, emission: float = 0.0) -> StandardMaterial3D:
	var result := StandardMaterial3D.new()
	result.albedo_color = color
	result.roughness = roughness
	if emission > 0.0:
		result.emission_enabled = true
		result.emission = color
		result.emission_energy_multiplier = emission
	return result
