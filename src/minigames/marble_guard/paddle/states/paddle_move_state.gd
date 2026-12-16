extends PaddleState
## Glisse le long du but en suivant la direction gauche / droite du joueur.


func physics_update(delta: float) -> void:
	paddle.slide(delta, 1.0)
