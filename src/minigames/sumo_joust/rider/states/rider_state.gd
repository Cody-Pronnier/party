class_name RiderState
extends State
## Base des états du cavalier : donne accès au [SumoRider] propriétaire.

var rider: SumoRider:
	get:
		return owner as SumoRider
