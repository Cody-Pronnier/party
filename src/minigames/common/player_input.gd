class_name PlayerInput
extends Node
## Commandes d'un joueur, réutilisable par tous les mini-jeux.
##
## Joueur humain : l'autorité multijoueur de ce nœud est le pair qui le contrôle.
##  - la direction ([member move_direction]) est répliquée en continu par le
##    MultiplayerSynchronizer enfant ;
##  - les actions ponctuelles (bond, etc.) sont envoyées au serveur par RPC fiable.
##
## Bot : l'autorité reste au serveur et une IA écrit directement [member move_direction]
## et appelle [method press_action]. Le personnage ne fait aucune différence entre les deux.

## Émis côté serveur uniquement.
signal action_pressed(action: StringName)

const ACTIONS: Array[StringName] = [&"action_primary", &"action_secondary"]

## Mis à true par le menu pause : le joueur local ne contrôle plus son personnage.
static var blocked: bool = false

@export var move_direction: Vector2 = Vector2.ZERO
## Actions maintenues enfoncées (bit i = [constant ACTIONS][i]). Pour être répliqué, un mini-jeu
## qui s'en sert doit l'ajouter au MultiplayerSynchronizer de ses commandes.
@export var held_actions: int = 0

## Contrôlé par une IA (côté serveur) plutôt que par le clavier / la manette.
var is_bot: bool = false


func _physics_process(_delta: float) -> void:
	if is_bot or not is_multiplayer_authority():
		return
	if blocked:
		move_direction = Vector2.ZERO
		held_actions = 0
		return
	move_direction = Input.get_vector(&"move_left", &"move_right", &"move_up", &"move_down")
	var held := 0
	for i in ACTIONS.size():
		var action := ACTIONS[i]
		if Input.is_action_pressed(action):
			held |= 1 << i
		if Input.is_action_just_pressed(action):
			_send_action(action)
	held_actions = held


func is_held(action: StringName) -> bool:
	return held_actions & (1 << ACTIONS.find(action)) != 0


## Maintient ou relâche une action depuis le serveur (utilisé par les IA).
func set_held(action: StringName, pressed: bool) -> void:
	var bit := 1 << ACTIONS.find(action)
	held_actions = (held_actions | bit) if pressed else (held_actions & ~bit)


## Déclenche une action depuis le serveur (utilisé par les IA).
func press_action(action: StringName) -> void:
	if multiplayer.is_server() and action in ACTIONS:
		action_pressed.emit(action)


func _send_action(action: StringName) -> void:
	if multiplayer.is_server():
		action_pressed.emit(action)
	else:
		_rpc_action.rpc_id(Network.SERVER_ID, action)


@rpc("authority", "call_remote", "reliable")
func _rpc_action(action: StringName) -> void:
	if multiplayer.is_server() and action in ACTIONS:
		action_pressed.emit(action)
