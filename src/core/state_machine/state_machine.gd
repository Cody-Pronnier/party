class_name StateMachine
extends Node
## Machine à états finis générique basée sur des nœuds.
## Chaque enfant de type [State] est un état, identifié par son nom de nœud.
##
## Si [member auto_process] est désactivé, le propriétaire doit appeler lui-même
## [method update] / [method physics_update] (utile pour contrôler l'ordre d'exécution).

signal state_changed(previous_state: StringName, new_state: StringName)

@export var initial_state: State
@export var auto_process: bool = true
## Une machine inactive ne met pas à jour son état courant (ex. : côté client
## pour une entité simulée uniquement par le serveur).
@export var active: bool = true

var current_state: State
var _states: Dictionary[StringName, State] = {}


var current_state_name: StringName:
	get:
		return current_state.name if current_state else &""


func _ready() -> void:
	for child in get_children():
		if child is State:
			var state := child as State
			state.state_machine = self
			state.transition_requested.connect(transition_to)
			_states[state.name] = state
	if initial_state:
		# On attend que le propriétaire soit prêt pour que les états puissent l'utiliser.
		if owner and not owner.is_node_ready():
			await owner.ready
		if current_state == null:
			current_state = initial_state
			current_state.enter(&"", {})


func transition_to(target_state: StringName, data: Dictionary = {}) -> void:
	if not _states.has(target_state):
		push_error("StateMachine '%s' : état inconnu '%s'." % [get_path(), target_state])
		return
	var previous_name := current_state_name
	if current_state:
		current_state.exit()
	current_state = _states[target_state]
	current_state.enter(previous_name, data)
	state_changed.emit(previous_name, target_state)


func has_state(state_name: StringName) -> bool:
	return _states.has(state_name)


func get_state(state_name: StringName) -> State:
	return _states.get(state_name)


func _process(delta: float) -> void:
	if auto_process:
		update(delta)


func _physics_process(delta: float) -> void:
	if auto_process:
		physics_update(delta)


func _unhandled_input(event: InputEvent) -> void:
	if active and current_state:
		current_state.handle_input(event)


func update(delta: float) -> void:
	if active and current_state:
		current_state.update(delta)


func physics_update(delta: float) -> void:
	if active and current_state:
		current_state.physics_update(delta)
