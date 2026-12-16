class_name CarState
extends State
## Base des états de la voiture : donne accès au [SlotCar] propriétaire.

var car: SlotCar:
	get:
		return owner as SlotCar
