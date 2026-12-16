class_name PaddleState
extends State
## Base des états de la palette : donne accès au [GuardPaddle] propriétaire.

var paddle: GuardPaddle:
	get:
		return owner as GuardPaddle
