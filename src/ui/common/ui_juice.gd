class_name UiJuice
extends RefCounted
## Petites animations « arcade » des boutons : grossissent au survol / focus, s'écrasent au clic.
## [method attach] les branche sur tous les boutons d'un écran, y compris ceux ajoutés ensuite.

const HOVER_SCALE: float = 1.06
const PRESS_SCALE: float = 0.93


static func attach(root: Node) -> void:
	for button in root.find_children("*", "BaseButton", true, false):
		_juice(button as BaseButton)
	var tree := root.get_tree()
	var on_added := func(node: Node) -> void:
		if node is BaseButton and root.is_ancestor_of(node):
			_juice(node as BaseButton)
	tree.node_added.connect(on_added)
	root.tree_exiting.connect(func() -> void:
		if tree.node_added.is_connected(on_added):
			tree.node_added.disconnect(on_added))


## Apparition en cascade (échelle + fondu) d'une liste de contrôles.
static func cascade(controls: Array, delay: float = 0.06) -> void:
	for i in controls.size():
		var control: Control = controls[i]
		control.pivot_offset = control.size * 0.5
		control.modulate.a = 0.0
		control.scale = Vector2(0.7, 0.7)
		var tween := control.create_tween().set_parallel()
		tween.tween_property(control, ^"modulate:a", 1.0, 0.2).set_delay(i * delay)
		tween.tween_property(control, ^"scale", Vector2.ONE, 0.35).set_delay(i * delay) \
				.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


static func _juice(button: BaseButton) -> void:
	if button.has_meta(&"juiced"):
		return
	button.set_meta(&"juiced", true)
	var settle := func() -> void:
		var lifted := not button.disabled and (button.has_focus() or button.is_hovered())
		_scale_to(button, HOVER_SCALE if lifted else 1.0)
	button.mouse_entered.connect(settle, CONNECT_DEFERRED)
	button.mouse_exited.connect(settle, CONNECT_DEFERRED)
	button.focus_entered.connect(settle)
	button.focus_exited.connect(settle)
	button.button_down.connect(func() -> void: _scale_to(button, PRESS_SCALE, 0.06))
	button.button_up.connect(settle)
	button.resized.connect(func() -> void: button.pivot_offset = button.size * 0.5)
	button.pivot_offset = button.size * 0.5


static func _scale_to(button: BaseButton, target: float, duration: float = 0.16) -> void:
	var previous: Tween = button.get_meta(&"juice_tween") if button.has_meta(&"juice_tween") else null
	if previous and previous.is_valid():
		previous.kill()
	var tween := button.create_tween()
	tween.tween_property(button, ^"scale", Vector2(target, target), duration) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	button.set_meta(&"juice_tween", tween)
