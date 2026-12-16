class_name PursuitRingScenery
extends SceneryKit
## Décor de la « Course-poursuite » : piste de cirque sous un chapiteau. Sciure, piste rouge
## bordée d'une bordure à rayures, podium central avec un gros ballon étoilé, gradins pleins
## de spectateurs qui s'agitent, toile rayée, guirlandes de fanions et projecteurs qui balaient.
## Purement visuel (graine fixe, identique sur tous les pairs).

const SAWDUST := Color(0.93, 0.78, 0.5)
const TRACK := Color(0.2, 0.52, 0.6)
const RED := Color(0.86, 0.16, 0.2)
const CREAM := Color(0.98, 0.93, 0.82)
const GOLD := Color(1.0, 0.78, 0.25)
const NAVY := Color(0.16, 0.14, 0.38)
const CROWD: Array[Color] = [
	Color(0.95, 0.35, 0.35), Color(0.3, 0.6, 0.95), Color(1.0, 0.8, 0.3), Color(0.4, 0.8, 0.45),
	Color(0.75, 0.45, 0.95), Color(1.0, 0.55, 0.25), Color(0.95, 0.95, 0.95),
]
const SKIN: Array[Color] = [Color(1.0, 0.82, 0.68), Color(0.85, 0.62, 0.45), Color(0.55, 0.38, 0.26)]
## Rayon intérieur des gradins et du chapiteau.
const STANDS_RADIUS: float = 15.5
const TENT_RADIUS: float = 24.0

var _spectators: Array[Node3D] = []
var _phases: PackedFloat32Array = []
var _spots: Array[SpotLight3D] = []
var _ball: Node3D
var _time: float = 0.0


func build() -> void:
	_rng.seed = 11
	var r := PursuitRing.TRACK_RADIUS
	# Sol de sciure et piste.
	_cylinder(40.0, 40.0, 0.2, Vector3(0.0, -0.1, 0.0), SAWDUST.darkened(0.15), self, 48)
	_cylinder(r + 2.4, r + 2.4, 0.04, Vector3(0.0, 0.0, 0.0), SAWDUST, self, 64)
	var track := _torus(r - 1.3, r + 1.3, Vector3(0.0, 0.0, 0.0), TRACK)
	track.scale = Vector3(1.0, 0.02, 1.0)
	(track.mesh as TorusMesh).rings = 64
	for edge: float in [r - 1.28, r + 1.28]:
		var line := _torus(edge - 0.05, edge + 0.05, Vector3(0.0, 0.03, 0.0), CREAM)
		line.scale = Vector3(1.0, 0.3, 1.0)
		(line.mesh as TorusMesh).rings = 64
	_ring_curb(r + 2.4, 32, 0.45)
	_ring_curb(r - 2.0, 20, 0.35)
	_centre_podium()
	_stands()
	_tent()
	_bunting()
	_spotlights()


func _process(delta: float) -> void:
	_time += delta
	for i in _spectators.size():
		var spectator := _spectators[i]
		spectator.position.y = spectator.get_meta(&"base_y") + maxf(0.0, sin(_time * 7.0 + _phases[i])) * 0.25
	for i in _spots.size():
		var angle := _time * (0.35 + i * 0.12) + i * 2.1
		_spots[i].look_at(Vector3(cos(angle) * 7.0, 0.0, sin(angle) * 7.0))
	if _ball:
		_ball.rotation.y += delta * 0.8


## Bordure de piste de cirque : segments rouges et crème.
func _ring_curb(radius: float, segments: int, height: float) -> void:
	for i in segments:
		var angle := TAU * (i + 0.5) / segments
		var length := TAU * radius / segments + 0.05
		var piece := _box(Vector3(length, height, 0.5), Vector3(cos(angle) * radius, height * 0.5, sin(angle) * radius),
			RED if i % 2 == 0 else CREAM)
		piece.rotation.y = -angle + PI * 0.5


## Podium central : tambour rayé, gros ballon étoilé qui tourne.
func _centre_podium() -> void:
	for i in 3:
		_cylinder(3.0 - i * 0.6, 3.1 - i * 0.6, 0.45, Vector3(0.0, 0.22 + i * 0.45, 0.0), RED if i % 2 == 0 else GOLD, self, 32)
	_ball = _node(Vector3(0.0, 2.5, 0.0))
	_sphere(1.1, Vector3.ZERO, NAVY, _ball)
	for i in 10:
		var dir := Vector3.UP.rotated(Vector3.RIGHT, _rng.randf_range(0.3, 2.8)).rotated(Vector3.UP, TAU * i / 10.0)
		_glow(_sphere(0.16, dir * 1.08, GOLD, _ball), GOLD, 1.5)
	_torus(1.05, 1.18, Vector3.ZERO, GOLD, _ball).rotation.x = PI * 0.5


## Gradins en anneau, interrompus par l'entrée des artistes (au fond), avec spectateurs.
func _stands() -> void:
	var rows := 4
	var count := 64
	for row in rows:
		var radius := STANDS_RADIUS + row * 1.5
		var height := 0.6 + row * 0.75
		for i in count:
			var angle := TAU * (i + 0.5) / count
			if absf(angle_difference(angle, -PI * 0.5)) < 0.32:
				continue # Entrée des artistes.
			var at := Vector3(cos(angle), 0.0, sin(angle)) * radius
			var length := TAU * radius / count + 0.06
			var step := _box(Vector3(length, height, 1.5), at + Vector3.UP * height * 0.5,
				NAVY.lightened(0.1 * (row % 2)))
			step.rotation.y = -angle + PI * 0.5
			if _rng.randf() < 0.8:
				_spectator(at + Vector3.UP * height, angle)
	# Entrée des artistes : rideau rouge sous une arche dorée.
	var gate := _node(Vector3(0.0, 0.0, -STANDS_RADIUS - 2.0))
	_box(Vector3(6.0, 5.0, 0.3), Vector3(0.0, 2.5, -0.6), RED.darkened(0.25), gate)
	for side: float in [-1.0, 1.0]:
		_cylinder(0.3, 0.3, 5.5, Vector3(side * 3.2, 2.75, 0.0), GOLD, gate, 12)
	var arch := _torus(2.9, 3.5, Vector3(0.0, 5.0, 0.0), GOLD, gate)
	arch.rotation.x = PI * 0.5


func _spectator(at: Vector3, angle: float) -> void:
	var body := _node(at, self, -angle - PI * 0.5)
	var shirt := CROWD[_rng.randi() % CROWD.size()]
	_sphere(0.32, Vector3(0.0, 0.35, 0.0), shirt, body, Vector3(1.0, 1.2, 0.8))
	_sphere(0.22, Vector3(0.0, 0.85, 0.0), SKIN[_rng.randi() % SKIN.size()], body)
	if _rng.randf() < 0.3:
		_cylinder(0.0, 0.16, 0.35, Vector3(0.0, 1.15, 0.0), CROWD[_rng.randi() % CROWD.size()], body, 8)
	body.set_meta(&"base_y", at.y)
	_spectators.append(body)
	_phases.append(_rng.randf() * TAU)


## Toile du chapiteau : panneaux rayés rouge / crème tout autour.
func _tent() -> void:
	var panels := 40
	for i in panels:
		var angle := TAU * (i + 0.5) / panels
		var width := TAU * TENT_RADIUS / panels + 0.1
		var panel := _box(Vector3(width, 18.0, 0.3), Vector3(cos(angle), 0.0, sin(angle)) * TENT_RADIUS + Vector3.UP * 9.0,
			RED if i % 2 == 0 else CREAM)
		panel.rotation.y = -angle + PI * 0.5
		panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Mâts dorés.
	for i in 8:
		var angle := TAU * i / 8.0 + 0.2
		_cylinder(0.35, 0.35, 18.0, Vector3(cos(angle), 0.0, sin(angle)) * (TENT_RADIUS - 1.0) + Vector3.UP * 9.0, GOLD, self, 10)


## Guirlandes de fanions tendues au-dessus des gradins.
func _bunting() -> void:
	var strands := 10
	for s in strands:
		var a0 := TAU * s / strands
		var a1 := TAU * (s + 1) / strands
		var p0 := Vector3(cos(a0), 0.0, sin(a0)) * (STANDS_RADIUS + 3.0) + Vector3.UP * 8.0
		var p1 := Vector3(cos(a1), 0.0, sin(a1)) * (STANDS_RADIUS + 3.0) + Vector3.UP * 8.0
		var flags := 9
		for f in flags:
			var t := (f + 0.5) / flags
			var at := p0.lerp(p1, t) + Vector3.DOWN * sin(t * PI) * 1.2
			var mesh := PrismMesh.new()
			mesh.size = Vector3(0.6, 0.7, 0.04)
			mesh.material = _material(CROWD[(s + f) % CROWD.size()])
			var flag := _instance(mesh, at, self)
			flag.rotation = Vector3(0.0, -lerp_angle(a0, a1, t) + PI * 0.5, PI)
			flag.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Projecteurs accrochés en hauteur, qui balaient la piste.
func _spotlights() -> void:
	var colors: Array[Color] = [Color(1.0, 0.85, 0.55), Color(0.65, 0.75, 1.0), Color(1.0, 0.6, 0.8)]
	for i in colors.size():
		var angle := TAU * i / colors.size() + 0.5
		var spot := SpotLight3D.new()
		spot.position = Vector3(cos(angle) * 12.0, 14.0, sin(angle) * 12.0)
		spot.light_color = colors[i]
		spot.light_energy = 4.0
		spot.spot_range = 30.0
		spot.spot_angle = 12.0
		spot.spot_attenuation = 0.5
		add_child(spot)
		_spots.append(spot)
