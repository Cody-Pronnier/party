class_name GolfAim
extends Node
## Visée d'une balle : angle, dosage en cours et puissance. Son autorité multijoueur est le
## joueur qui contrôle la balle (le serveur pour un bot) ; le MultiplayerSynchronizer enfant
## la réplique aux autres pairs, qui voient ainsi la flèche de visée de chacun.

## Cap de tir (radians) : direction = (sin, 0, cos), PI / 2 = vers la droite de l'écran.
@export var angle: float = PI * 0.5
@export var charging: bool = false
## Puissance du dosage en cours (0 … 1).
@export var power: float = 0.0
