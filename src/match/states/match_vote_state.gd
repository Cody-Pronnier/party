extends State
## Vote du prochain mini-jeu parmi quelques propositions tirées au sort.
##
## Tous les pairs affichent les propositions ([signal MatchManager.vote_opened]) ; chacun vote
## (et peut changer d'avis) jusqu'à la fin du temps, ou un peu après que tout le monde a voté.
## Les bots votent au hasard après un petit délai. Le serveur compte les voix, départage les
## ex æquo au hasard (roulette côté interface), puis lance l'introduction du mini-jeu choisi.

## Temps laissé à l'interface pour montrer le gagnant (et la roulette en cas d'égalité).
const REVEAL_TIME: float = 1.8
const TIE_REVEAL_TIME: float = 3.2
## Quand tout le monde a voté : petit délai (on peut encore changer d'avis).
const EARLY_CLOSE_DELAY: float = 1.2

var _epoch: int = 0
var _closing: bool = false


func _ready() -> void:
	MatchManager.votes_changed.connect(_on_votes_changed)


func enter(_previous_state: StringName, data: Dictionary) -> void:
	_epoch += 1
	var epoch := _epoch
	_closing = false
	MatchManager.vote_candidates.assign(data.get("candidates", []))
	MatchManager.votes.clear()
	MatchManager.vote_deadline_msec = Time.get_ticks_msec() + int(GameConfig.VOTE_DURATION * 1000.0)
	var definitions: Array[MinigameDefinition] = []
	for id in MatchManager.vote_candidates:
		definitions.append(MatchManager.catalog.get_definition(id))
	MatchManager.vote_opened.emit(definitions, GameConfig.VOTE_DURATION)
	if not multiplayer.is_server():
		return
	_server_schedule_bot_votes(epoch)
	await get_tree().create_timer(GameConfig.VOTE_DURATION).timeout
	if epoch == _epoch:
		_server_close(epoch)


func exit() -> void:
	_epoch += 1


func _server_schedule_bot_votes(epoch: int) -> void:
	for info: PlayerInfo in Network.players.values():
		if not info.is_bot:
			continue
		var peer_id := info.peer_id
		var delay := randf_range(1.5, 6.0)
		get_tree().create_timer(delay).timeout.connect(func() -> void:
			if epoch == _epoch and not _closing:
				MatchManager.server_register_vote(peer_id, randi_range(0, MatchManager.vote_candidates.size() - 1)))


func _on_votes_changed() -> void:
	if not multiplayer.is_server() or state_machine.current_state != self or _closing:
		return
	for peer_id in Network.players:
		if not MatchManager.votes.has(peer_id):
			return
	var epoch := _epoch
	await get_tree().create_timer(EARLY_CLOSE_DELAY).timeout
	if epoch == _epoch:
		_server_close(epoch)


func _server_close(epoch: int) -> void:
	if _closing:
		return
	_closing = true
	var count: int = MatchManager.vote_candidates.size()
	var tally: Array[int] = []
	tally.resize(count)
	tally.fill(0)
	for peer_id in MatchManager.votes:
		if Network.players.has(peer_id):
			tally[MatchManager.votes[peer_id]] += 1
	var best: int = tally.max()
	var tied: Array[int] = []
	for i in count:
		if tally[i] == best:
			tied.append(i)
	var winner: int = tied[MatchManager.server_random_index(tied.size())]
	var shown_tie: Array = tied if tied.size() > 1 else []
	MatchManager._rpc_vote_result.rpc(winner, shown_tie)
	await get_tree().create_timer(TIE_REVEAL_TIME if tied.size() > 1 else REVEAL_TIME).timeout
	if epoch != _epoch:
		return
	var id: StringName = MatchManager.vote_candidates[winner]
	MatchManager.catalog.mark_played(id, Network.players.size())
	MatchManager.server_start_minigame(id)
