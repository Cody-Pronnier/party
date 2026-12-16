extends State
## Présentation du mini-jeu tiré au sort, pendant que tous les pairs le chargent.
## Le serveur passe à la suite quand tout le monde est prêt ET que la durée minimale est écoulée.

const MIN_DURATION: float = 4.5

var _epoch: int = 0
var _min_time_done: bool = false


func enter(_previous_state: StringName, data: Dictionary) -> void:
	_epoch += 1
	var epoch := _epoch
	MatchManager.round_number += 1
	var definition: MinigameDefinition = MatchManager.catalog.get_definition(data.get("minigame_id", &""))
	MatchManager.current_definition = definition
	MatchManager.minigame_announced.emit(definition)

	if multiplayer.is_server():
		_min_time_done = false
		MatchManager.server_begin_load_barrier()
		get_tree().create_timer(MIN_DURATION).timeout.connect(func() -> void:
			_min_time_done = true
			_server_try_continue(epoch))

	await MatchManager.load_minigame(definition)
	if epoch == _epoch:
		MatchManager.report_minigame_loaded()


func exit() -> void:
	_epoch += 1


func _ready() -> void:
	MatchManager.all_players_loaded.connect(func() -> void: _server_try_continue(_epoch))


func _server_try_continue(epoch: int) -> void:
	if state_machine.current_state != self or epoch != _epoch:
		return
	if not _min_time_done or not MatchManager.is_everyone_loaded():
		return
	_epoch += 1 # Empêche un second déclenchement.
	MatchManager.current_minigame.server_spawn()
	MatchManager.server_change_state(MatchManager.STATE_PLAYING)
