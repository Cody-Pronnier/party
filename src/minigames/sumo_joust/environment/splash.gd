class_name Splash
extends GPUParticles3D
## Gerbe d'eau à usage unique : se libère toute seule une fois terminée.


func _ready() -> void:
	emitting = true
	finished.connect(queue_free)
