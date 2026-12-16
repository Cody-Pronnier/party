class_name State
extends Node
## État d'une [StateMachine]. Surchargez les méthodes virtuelles ci-dessous.
## Un état ne change jamais directement d'état : il émet [signal transition_requested]
## ou appelle [method StateMachine.transition_to].

signal transition_requested(target_state: StringName, data: Dictionary)

## Renseignée par la [StateMachine] parente.
var state_machine: StateMachine


## Appelée à l'entrée dans l'état. [param data] permet de transmettre du contexte.
func enter(_previous_state: StringName, _data: Dictionary) -> void:
	pass


func exit() -> void:
	pass


func update(_delta: float) -> void:
	pass


func physics_update(_delta: float) -> void:
	pass


func handle_input(_event: InputEvent) -> void:
	pass


func request_transition(target_state: StringName, data: Dictionary = {}) -> void:
	transition_requested.emit(target_state, data)
