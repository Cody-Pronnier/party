extends Node
## Scène de jeu : contient le monde 3D (où MatchManager charge les mini-jeux) et
## l'interface commune à tous les mini-jeux. Elle ne contient AUCUNE règle de jeu :
## elle réagit uniquement aux signaux de MatchManager.

const GO_DISPLAY_TIME: float = 0.8
const REACTION_SIZE: float = 84.0
const REACTION_SOUND: AudioStream = preload("res://assets/audio/sfx/jump.ogg")

@onready var _world: Node3D = $World
@onready var _scoreboard: HBoxContainer = %Scoreboard
@onready var _intro_panel: Control = %IntroPanel
@onready var _intro_round: Label = %IntroRoundLabel
@onready var _intro_title: Label = %IntroTitleLabel
@onready var _intro_description: Label = %IntroDescriptionLabel
@onready var _intro_controls: Label = %IntroControlsLabel
@onready var _countdown: Label = %CountdownLabel
@onready var _result_panel: Control = %ResultPanel
@onready var _result_label: Label = %ResultLabel
@onready var _pause_menu: PauseMenu = %PauseMenu
@onready var _settings_menu: SettingsMenu = %SettingsMenu
@onready var _beep_sound: AudioStreamPlayer = $BeepSound

var _entries: Dictionary[int, ScoreboardEntry] = {}
var _bubbles: Dictionary[int, ReactionIcon] = {}
var _reaction_layer: Control
var _reaction_sound: AudioStreamPlayer
var _end_screen: MatchEndScreen
var _vote_screen: VoteScreen
var _podium: PodiumStage


func _ready() -> void:
	for panel in [_intro_panel, _countdown, _result_panel]:
		panel.hide()
	_end_screen = MatchEndScreen.new()
	_end_screen.name = "MatchEndScreen"
	$UI.add_child(_end_screen)
	$UI.move_child(_end_screen, _pause_menu.get_index())
	# Écran de vote sous le reste de l'interface (le tableau des scores reste visible au-dessus).
	_vote_screen = VoteScreen.new()
	_vote_screen.name = "VoteScreen"
	$UI.add_child(_vote_screen)
	$UI.move_child(_vote_screen, 0)
	MatchManager.vote_opened.connect(_on_vote_opened)
	MatchManager.match_restarted.connect(_on_match_restarted)
	MatchManager.minigame_announced.connect(_on_minigame_announced)
	MatchManager.countdown_tick.connect(_on_countdown_tick)
	MatchManager.round_finished.connect(_on_round_finished)
	MatchManager.match_ended.connect(_on_match_ended)
	MatchManager.scores_changed.connect(_rebuild_scoreboard)
	_pause_menu.settings_requested.connect(_settings_menu.open)
	_rebuild_scoreboard()
	MatchManager.register_world(_world)
	_build_reaction_layer()
	Reactions.reaction_shown.connect(_on_reaction_shown)
	# La phase d'introduction a pu commencer pendant le fondu d'arrivée sur cette scène.
	if MatchManager.state_machine.current_state_name == MatchManager.STATE_INTRO and MatchManager.current_definition:
		_on_minigame_announced(MatchManager.current_definition)
	elif MatchManager.state_machine.current_state_name == MatchManager.STATE_VOTE:
		_open_vote()


func _exit_tree() -> void:
	MatchManager.unregister_world(_world)
	PlayerInput.blocked = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"pause") and not _pause_menu.visible and not _settings_menu.visible:
		get_viewport().set_input_as_handled()
		_pause_menu.open()
		return
	if _pause_menu.visible or _settings_menu.visible:
		return
	for i in Reactions.ACTIONS.size():
		if event.is_action_pressed(Reactions.ACTIONS[i], false, true):
			get_viewport().set_input_as_handled()
			Reactions.send(i)
			return


# --- Réactions aux phases de la partie ---------------------------------------------------

func _on_vote_opened(_candidates: Array[MinigameDefinition], _duration: float) -> void:
	_open_vote()


func _open_vote() -> void:
	for panel in [_intro_panel, _countdown, _result_panel]:
		panel.hide()
	_close_match_end()
	var definitions: Array[MinigameDefinition] = []
	for id in MatchManager.vote_candidates:
		definitions.append(MatchManager.catalog.get_definition(id))
	_vote_screen.open(definitions, GameConfig.VOTE_DURATION)


func _on_minigame_announced(definition: MinigameDefinition) -> void:
	_vote_screen.close()
	_result_panel.hide()
	_close_match_end()
	_intro_round.text = tr(&"GAME_ROUND") % MatchManager.round_number
	_intro_title.text = definition.title_key
	_intro_description.text = definition.description_key
	_intro_controls.text = definition.controls_key
	_intro_panel.show()


func _on_countdown_tick(value: int) -> void:
	_intro_panel.hide()
	_countdown.show()
	_countdown.text = str(value) if value > 0 else tr(&"GAME_GO")
	_play_beep(0.8 if value > 0 else 1.35)
	_countdown.pivot_offset = _countdown.size / 2.0
	_countdown.scale = Vector2.ONE * 1.6
	create_tween().tween_property(_countdown, ^"scale", Vector2.ONE, 0.3) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if value == 0:
		await get_tree().create_timer(GO_DISPLAY_TIME).timeout
		_countdown.hide()


func _on_round_finished(winner_peer_id: int) -> void:
	_countdown.hide()
	var winner := Network.get_player(winner_peer_id)
	if winner:
		_result_label.text = tr(&"GAME_ROUND_WINNER") % winner.display_name
		_result_label.modulate = winner.color.lightened(0.3)
	else:
		_result_label.text = tr(&"GAME_ROUND_DRAW")
		_result_label.modulate = Color.WHITE
	_result_panel.show()
	_play_beep(1.6)


func _on_match_ended(winner_peer_id: int) -> void:
	for panel in [_intro_panel, _countdown, _result_panel]:
		panel.hide()
	var winner := Network.get_player(winner_peer_id)
	var ranking: Array[PlayerInfo] = []
	if winner:
		ranking.append(winner)
	for info in MatchManager.get_sorted_scores():
		if info != winner:
			ranking.append(info)
	# Le mini-jeu de la dernière manche laisse la place au podium.
	MatchManager.unload_minigame()
	_close_match_end()
	_podium = PodiumStage.new()
	_podium.name = "Podium"
	_world.add_child(_podium)
	_podium.build(ranking)
	_podium.winner_revealed.connect(_play_beep.bind(1.6))
	_end_screen.open(winner, MatchAwards.compute(ranking, MatchManager.round_history, Reactions.counts))


## Revanche : on reste sur cette scène, la manche 1 est annoncée juste après.
func _on_match_restarted() -> void:
	_close_match_end()
	_rebuild_scoreboard()


func _close_match_end() -> void:
	_end_screen.hide()
	if is_instance_valid(_podium):
		_podium.queue_free()
	_podium = null


func _rebuild_scoreboard() -> void:
	for child in _scoreboard.get_children():
		child.queue_free()
	_entries.clear()
	for info in Network.get_players_sorted():
		var entry := ScoreboardEntry.new()
		_scoreboard.add_child(entry)
		entry.set_score(info, MatchManager.scores.get(info.peer_id, 0), MatchManager.wins_to_win)
		_entries[info.peer_id] = entry


# --- Réactions -----------------------------------------------------------------------------

func _build_reaction_layer() -> void:
	_reaction_layer = Control.new()
	_reaction_layer.name = "Reactions"
	_reaction_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reaction_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	$UI.add_child(_reaction_layer)
	$UI.move_child(_reaction_layer, _scoreboard.get_index() + 1)
	_reaction_sound = AudioStreamPlayer.new()
	_reaction_sound.stream = REACTION_SOUND
	_reaction_sound.bus = &"SFX"
	_reaction_sound.volume_db = -6.0
	add_child(_reaction_sound)


## Bulle de réaction sous la pastille du joueur : apparaît en rebondissant, se dandine, puis
## s'envole en s'effaçant.
func _on_reaction_shown(peer_id: int, reaction: int) -> void:
	var entry: ScoreboardEntry = _entries.get(peer_id)
	var info := Network.get_player(peer_id)
	if entry == null or not is_instance_valid(entry) or info == null:
		return
	if _bubbles.has(peer_id) and is_instance_valid(_bubbles[peer_id]):
		_bubbles[peer_id].queue_free()
	var bubble := ReactionIcon.new(reaction, REACTION_SIZE)
	bubble.accent = info.color
	_reaction_layer.add_child(bubble)
	_bubbles[peer_id] = bubble
	var rect := entry.get_global_rect()
	var target := Vector2(rect.get_center().x, rect.end.y + 4.0) - Vector2(REACTION_SIZE * 0.5, 0.0)
	bubble.position = target
	bubble.scale = Vector2.ZERO
	var tween := bubble.create_tween()
	tween.tween_property(bubble, ^"scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	for i in 3:
		tween.tween_property(bubble, ^"rotation", 0.14 if i % 2 == 0 else -0.14, 0.12)
	tween.tween_property(bubble, ^"rotation", 0.0, 0.1)
	tween.tween_interval(1.4)
	tween.set_parallel()
	tween.tween_property(bubble, ^"position:y", target.y + 30.0, 0.45).set_ease(Tween.EASE_IN)
	tween.tween_property(bubble, ^"modulate:a", 0.0, 0.45)
	tween.chain().tween_callback(bubble.queue_free)
	_reaction_sound.pitch_scale = [1.5, 0.9, 0.75, 1.25][reaction % 4] * randf_range(0.95, 1.05)
	_reaction_sound.play()


func _play_beep(pitch: float) -> void:
	_beep_sound.pitch_scale = pitch
	_beep_sound.play()
