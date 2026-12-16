class_name MarbleBall
extends Node3D
## Bille du mini-jeu « Gardiens des billes ».
##
## Simple porteur de données : la simulation est faite par [MarbleGuard] sur le serveur
## (vitesse, rebonds, buts). Les clients reçoivent la position via le synchroniseur et se
## contentent de faire rouler le visuel.

const RADIUS: float = 0.35

## Vitesse (serveur uniquement).
var velocity: Vector3 = Vector3.ZERO
## Temps de vie (serveur) : une bille coincée dans un rebond infini finit par disparaître.
var age: float = 0.0
## Dernier joueur à l'avoir renvoyée (pour le fil d'actualité).
var last_hit_by: int = 0
## Évite qu'une palette renvoie plusieurs fois la même bille d'affilée (serveur).
var hit_cooldown: float = 0.0

var _previous_position: Vector3

@onready var _visual: Node3D = $Visual


func _ready() -> void:
	_previous_position = global_position
	# Apparition : petit « pop ».
	_visual.scale = Vector3.ONE * 0.2
	create_tween().tween_property(_visual, ^"scale", Vector3.ONE, 0.25) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _process(_delta: float) -> void:
	# Roulement visuel déduit du déplacement (identique sur serveur et clients).
	var motion := global_position - _previous_position
	_previous_position = global_position
	var distance := motion.length()
	if distance > 0.0001 and distance < 3.0:
		var axis := Vector3.UP.cross(motion / distance)
		if axis.length_squared() > 0.0001:
			_visual.global_rotate(axis.normalized(), distance / RADIUS)
