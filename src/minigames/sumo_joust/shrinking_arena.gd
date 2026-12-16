class_name ShrinkingArena
extends StaticBody3D
## Plateforme circulaire qui rétrécit avec le temps pour forcer la fin de la manche.
## Chaque pair calcule le rayon localement à partir du même minutage ; seul le serveur
## (qui simule les joueurs) en a réellement besoin pour la physique.

@export var start_radius: float = 9.0
@export var min_radius: float = 3.5
@export var shrink_delay: float = 12.0
@export var shrink_duration: float = 40.0

var radius: float
var _time: float = 0.0
var _running: bool = false
var _shape: CylinderShape3D

@onready var _collision: CollisionShape3D = $CollisionShape3D
@onready var _visual: Node3D = $Visual


func _ready() -> void:
	# Copie locale : on ne modifie pas la ressource partagée.
	_shape = _collision.shape.duplicate()
	_collision.shape = _shape
	_apply_radius(start_radius)


func start() -> void:
	_time = 0.0
	_running = true


func stop() -> void:
	_running = false


func _physics_process(delta: float) -> void:
	if not _running:
		return
	_time += delta
	var t := clampf((_time - shrink_delay) / shrink_duration, 0.0, 1.0)
	_apply_radius(lerpf(start_radius, min_radius, smoothstep(0.0, 1.0, t)))


func _apply_radius(value: float) -> void:
	radius = value
	_shape.radius = value
	var ratio := value / start_radius
	_visual.scale = Vector3(ratio, 1.0, ratio)
