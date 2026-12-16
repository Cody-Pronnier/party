class_name AbsurdQuiz
extends Minigame
## Mini-jeu « Quiz absurde ».
##
## Des questions dont la réponse est dans l'énoncé (« De quelle couleur est le cheval blanc
## d'Henri IV ? ») avec des propositions piégeuses, ou un symbole à retrouver parmi quatre
## presque identiques. Le premier à répondre juste fait perdre une vie à l'adversaire de son
## choix ; une mauvaise réponse bloque jusqu'à la question suivante. Dernier en vie = vainqueur.
##
## Phases gérées par une [StateMachine] côté serveur (Idle, Question, Target, Reveal) ;
## les clients reçoivent tout par RPC. Les propositions sont générées sur chaque pair à
## partir d'une graine commune (texte dans la langue de chacun).

const PHASE_IDLE: StringName = &"Idle"
const PHASE_READY: StringName = &"Ready"
const PHASE_QUESTION: StringName = &"Question"
const PHASE_TARGET: StringName = &"Target"
const PHASE_REVEAL: StringName = &"Reveal"

enum Kind { TEXT, GLYPH }
enum CardState { NORMAL, PICKED, RIGHT, WRONG, DIM }

const SLOT_COUNT: int = 4
## Emplacements des propositions en losange : 0 = haut, 1 = droite, 2 = bas, 3 = gauche.
const SLOT_ACTIONS: Array[StringName] = [&"move_up", &"move_right", &"move_down", &"move_left"]
const SLOT_ARROWS: PackedStringArray = ["↑", "→", "↓", "←"]
## Couleurs des boutons de façade à la même place (Y jaune, B rouge, A vert, X bleu).
const SLOT_COLORS: Array[Color] = [Color(0.98, 0.78, 0.2), Color(0.95, 0.32, 0.32), Color(0.35, 0.82, 0.42), Color(0.3, 0.55, 1.0)]
## Croix directionnelle et boutons de façade (disposés eux aussi en losange).
const SLOT_PAD_BUTTONS: Array[Array] = [
	[JOY_BUTTON_DPAD_UP, JOY_BUTTON_Y], [JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_B],
	[JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_A], [JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_X],
]
const CARD_SIZE := Vector2(380, 150)
const CARD_POSITIONS: Array[Vector2] = [Vector2(400, 0), Vector2(800, 140), Vector2(400, 280), Vector2(0, 140)]

const COLOR_RIGHT := Color(0.55, 1.0, 0.6)
const COLOR_WRONG := Color(1.0, 0.45, 0.45)
const COLOR_DIM := Color(0.6, 0.6, 0.65)
## Fantômes : durée de l'encre sur les réponses, et plan (z) où ils flottent devant la caméra.
const INK_TIME: float = 3.0
const GHOST_PLANE_Z: float = -18.0

@export_group("Rules")
## Décompte « 3, 2, 1 » avant chaque question.
@export var ready_time: float = 2.4
@export var question_time: float = 12.0
@export var target_time: float = 6.0
@export var reveal_time: float = 2.6
## Proportion de questions « symbole identique ».
@export var glyph_chance: float = 0.4
## Au-delà, le joueur avec le plus de vies l'emporte (égalité possible).
@export var max_questions: int = 25

var rng := RandomNumberGenerator.new()
## Vies restantes de chaque joueur (tous les pairs, tenues à jour par RPC).
var lives: Dictionary[int, int] = {}

# Serveur.
var question_serial: int = 0
var correct_slot: int = -1
var _text_bag: Array[int] = []
var _brains: Array[QuizBotBrain] = []

# Affichage local.
var _phase: StringName = PHASE_IDLE
var _phase_time: float = 0.0
var _phase_duration: float = 0.0
var _local_serial: int = 0
var _locked: bool = false
var _choosing: bool = false
var _target_candidates: Array[int] = []
var _target_index: int = 0
var _cards: Array[Button] = []
var _card_labels: Array[Label] = []
var _card_glyphs: Array[QuizGlyphView] = []
var _life_cards: Dictionary[int, Button] = {}
var _countdown_value: int = 0
var _time_fill: StyleBoxFlat
var _ink_pending: bool = false
var _ink_color: Color = Color.WHITE

@onready var _phases: StateMachine = $Phases
@onready var _backdrop: Node3D = $Backdrop
@onready var _question_panel: PanelContainer = %QuestionPanel
@onready var _question_label: Label = %QuestionLabel
@onready var _reference_glyph: QuizGlyphView = %ReferenceGlyph
@onready var _time_bar: ProgressBar = %TimeBar
@onready var _diamond: Control = %Diamond
@onready var _status_label: Label = %StatusLabel
@onready var _lives_row: HBoxContainer = %LivesRow
@onready var _countdown_label: Label = %CountdownLabel
@onready var _question_sound: AudioStreamPlayer = $QuestionSound
@onready var _right_sound: AudioStreamPlayer = $RightSound
@onready var _wrong_sound: AudioStreamPlayer = $WrongSound
@onready var _hit_sound: AudioStreamPlayer = $HitSound


func _on_setup() -> void:
	($Scenery as AbsurdQuizScenery).build()
	rng.randomize()
	_phases.active = multiplayer.is_server()
	var start_lives := 3 if players.size() <= 4 else 2
	for info in players:
		lives[info.peer_id] = start_lives
	_style_static_hud()
	_build_cards()
	_build_life_cards()
	_question_label.text = ""
	_status_label.text = ""
	_reference_glyph.visible = false
	_diamond.modulate.a = 0.0


func _on_server_spawn() -> void:
	for info in players:
		if info.is_bot:
			var brain := QuizBotBrain.new()
			brain.name = "Bot_%d" % absi(info.peer_id)
			brain.setup(info.peer_id, self, info.bot_difficulty)
			add_child(brain)
			_brains.append(brain)


func _on_begin() -> void:
	if multiplayer.is_server():
		# Le jeu vient déjà de compter « 3, 2, 1, Partez ! » : première question directe.
		_phases.transition_to(PHASE_QUESTION)


func _on_stop() -> void:
	_choosing = false
	if multiplayer.is_server():
		_phases.transition_to(PHASE_IDLE)


func _on_server_player_left(peer_id: int) -> void:
	if lives.get(peer_id, 0) > 0:
		_rpc_set_lives.rpc(peer_id, 0)
	_server_check_end()


func _process(delta: float) -> void:
	_backdrop.rotate_y(delta * 0.08)
	_phase_time += delta
	var timed := is_running and (_phase == PHASE_QUESTION or _phase == PHASE_TARGET) and _phase_duration > 0.0
	# Transparence plutôt que visible = false : la mise en page ne bouge pas.
	_time_bar.modulate.a = 1.0 if timed else 0.0
	if timed:
		var left := clampf(1.0 - _phase_time / _phase_duration, 0.0, 1.0)
		_time_bar.value = left * 100.0
		_time_fill.bg_color = Color.from_hsv(0.33 * left, 0.7, 0.95)
	if _phase == PHASE_READY and is_running:
		_update_countdown()
	if not is_running or PlayerInput.blocked:
		return
	if _can_answer():
		for slot in SLOT_COUNT:
			if Input.is_action_just_pressed(SLOT_ACTIONS[slot]):
				_submit_answer(slot)
				break
	elif _choosing:
		if Input.is_action_just_pressed(&"move_left"):
			_move_target_selection(-1)
		elif Input.is_action_just_pressed(&"move_right"):
			_move_target_selection(1)
		# Le clic gauche est géré par les boutons eux-mêmes.
		elif Input.is_action_just_pressed(&"action_primary") and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_submit_target(_target_candidates[_target_index])


func _unhandled_input(event: InputEvent) -> void:
	if not is_running or PlayerInput.blocked or not event is InputEventJoypadButton or not event.pressed:
		return
	var button := (event as InputEventJoypadButton).button_index
	if _can_answer():
		for slot in SLOT_COUNT:
			if button in SLOT_PAD_BUTTONS[slot]:
				_submit_answer(slot)
				get_viewport().set_input_as_handled()
				return
	elif _choosing and (button == JOY_BUTTON_DPAD_LEFT or button == JOY_BUTTON_DPAD_RIGHT):
		_move_target_selection(-1 if button == JOY_BUTTON_DPAD_LEFT else 1)
		get_viewport().set_input_as_handled()


# --- Requêtes ----------------------------------------------------------------------------

func is_alive(peer_id: int) -> bool:
	return lives.get(peer_id, 0) > 0


func alive_players() -> Array[int]:
	var alive: Array[int] = []
	for peer_id in lives:
		if lives[peer_id] > 0:
			alive.append(peer_id)
	return alive


## Adversaires encore en lice que [param chooser] peut viser.
func target_candidates(chooser: int) -> Array[int]:
	return alive_players().filter(func(p: int) -> bool: return p != chooser)


## Cible par défaut : l'adversaire qui a le plus de vies (au hasard en cas d'égalité).
func auto_target(chooser: int) -> int:
	var best: Array[int] = []
	var best_lives := 0
	for peer_id in target_candidates(chooser):
		if lives[peer_id] > best_lives:
			best_lives = lives[peer_id]
			best = [peer_id]
		elif lives[peer_id] == best_lives:
			best.append(peer_id)
	return best[rng.randi() % best.size()] if not best.is_empty() else 0


# --- Serveur -----------------------------------------------------------------------------

func server_ask_question() -> void:
	question_serial += 1
	if question_serial > max_questions:
		server_finish_by_lives()
		return
	var kind := Kind.GLYPH if rng.randf() < glyph_chance else Kind.TEXT
	var text_id := -1
	if kind == Kind.TEXT:
		if _text_bag.is_empty():
			for id in QuizQuestions.COUNT:
				_text_bag.append(id)
			_text_bag.shuffle()
		text_id = _text_bag.pop_back()
	correct_slot = rng.randi_range(0, SLOT_COUNT - 1)
	_rpc_question.rpc(question_serial, kind, text_id, rng.randi(), correct_slot, question_time)
	for brain in _brains:
		brain.on_question(question_serial, kind, correct_slot)


func server_get_ready() -> void:
	_rpc_get_ready.rpc(question_serial + 1, ready_time)


func server_answer(peer_id: int, serial: int, slot: int) -> void:
	if is_running and _phases.current_state is QuizPhaseState:
		(_phases.current_state as QuizPhaseState).on_answer(peer_id, serial, slot)


func server_pick_target(peer_id: int, target: int) -> void:
	if is_running and _phases.current_state is QuizPhaseState:
		(_phases.current_state as QuizPhaseState).on_target(peer_id, target)


func server_answer_result(peer_id: int, slot: int, correct: bool) -> void:
	_rpc_answer_result.rpc(peer_id, slot, correct)


func server_nobody() -> void:
	_rpc_nobody.rpc(correct_slot)


func server_open_target_choice(chooser: int, duration: float) -> void:
	_rpc_target_choice.rpc(chooser, target_candidates(chooser), duration)
	for brain in _brains:
		brain.on_target_choice(chooser)


## Retire une vie à [param target]. Renvoie true si la partie est terminée.
func server_hit(attacker: int, target: int) -> bool:
	var left := maxi(lives.get(target, 0) - 1, 0)
	_rpc_hit.rpc(attacker, target, left)
	if left == 0:
		server_make_ghost(target, Vector3(rng.randf_range(-9.0, 9.0), -5.0, GHOST_PLANE_Z))
	return _server_check_end()


func _server_check_end() -> bool:
	if not is_running:
		return true
	var alive := alive_players()
	if alive.size() > 1:
		return false
	server_finish(alive[0] if alive.size() == 1 else DRAW)
	return true


func server_finish_by_lives() -> void:
	var best: Array[int] = []
	var best_lives := 0
	for peer_id in alive_players():
		if lives[peer_id] > best_lives:
			best_lives = lives[peer_id]
			best = [peer_id]
		elif lives[peer_id] == best_lives:
			best.append(peer_id)
	server_finish(best[0] if best.size() == 1 else DRAW)


# --- Commandes du joueur local -----------------------------------------------------------

func _can_answer() -> bool:
	return _phase == PHASE_QUESTION and not _locked and is_alive(multiplayer.get_unique_id())


func _submit_answer(slot: int) -> void:
	_locked = true
	_set_card_state(slot, CardState.PICKED)
	if multiplayer.is_server():
		server_answer(multiplayer.get_unique_id(), _local_serial, slot)
	else:
		_rpc_submit_answer.rpc_id(Network.SERVER_ID, _local_serial, slot)


func _submit_target(target: int) -> void:
	if not _choosing:
		return
	_choosing = false
	_refresh_life_cards()
	if multiplayer.is_server():
		server_pick_target(multiplayer.get_unique_id(), target)
	else:
		_rpc_submit_target.rpc_id(Network.SERVER_ID, target)


func _move_target_selection(step: int) -> void:
	_target_index = posmod(_target_index + step, _target_candidates.size())
	_refresh_life_cards()


func _on_card_pressed(slot: int) -> void:
	if is_running and not PlayerInput.blocked and _can_answer():
		_submit_answer(slot)


func _on_life_card_pressed(peer_id: int) -> void:
	if is_running and _choosing and peer_id in _target_candidates:
		_submit_target(peer_id)
	else:
		_refresh_life_cards()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_submit_answer(serial: int, slot: int) -> void:
	if multiplayer.is_server():
		server_answer(multiplayer.get_remote_sender_id(), serial, slot)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_submit_target(target: int) -> void:
	if multiplayer.is_server():
		server_pick_target(multiplayer.get_remote_sender_id(), target)


# --- Événements (tous les pairs) ---------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _rpc_get_ready(number: int, duration: float) -> void:
	_set_phase(PHASE_READY, duration)
	_choosing = false
	_countdown_value = 0
	_diamond.modulate.a = 0.0
	_reference_glyph.visible = false
	_question_label.text = tr(&"QUIZ_QUESTION_N") % number
	_status_label.text = "" if is_alive(multiplayer.get_unique_id()) else tr(&"QUIZ_SPECTATOR")
	_status_label.modulate = Color.WHITE
	for peer_id in _life_cards:
		_set_life_mark(peer_id, "")
	_refresh_life_cards()


@rpc("authority", "call_local", "reliable")
func _rpc_question(serial: int, kind: int, text_id: int, seed_value: int, slot: int, duration: float) -> void:
	_set_phase(PHASE_QUESTION, duration)
	_local_serial = serial
	_locked = false
	_choosing = false
	_countdown_label.visible = false
	_diamond.modulate.a = 1.0
	if kind == Kind.TEXT:
		_question_label.text = tr(QuizQuestions.question_key(text_id))
		_reference_glyph.visible = false
		var options := QuizQuestions.build_options(text_id, seed_value, slot)
		for i in SLOT_COUNT:
			_card_labels[i].text = options[i]
	else:
		_question_label.text = tr(&"QUIZ_FIND_SAME")
		var glyphs := QuizGlyph.generate_set(seed_value, slot)
		_reference_glyph.glyph = glyphs[0]
		_reference_glyph.visible = true
		for i in SLOT_COUNT:
			_card_glyphs[i].glyph = glyphs[i + 1]
	for i in SLOT_COUNT:
		_card_labels[i].visible = kind == Kind.TEXT
		_card_glyphs[i].visible = kind == Kind.GLYPH
		_set_card_state(i, CardState.NORMAL)
	_pop_cards()
	_question_sound.pitch_scale = 1.6
	_question_sound.play()
	if _ink_pending:
		_ink_pending = false
		_show_ink()


@rpc("authority", "call_local", "reliable")
func _rpc_answer_result(peer_id: int, slot: int, correct: bool) -> void:
	var me := peer_id == multiplayer.get_unique_id()
	if me and correct and Achievements.bump_round(&"quiz_correct") >= Achievements.QUIZ_BRAIN_ANSWERS:
		Achievements.unlock(Achievements.QUIZ_BRAIN)
	_set_life_mark(peer_id, "✓" if correct else "✗")
	if correct:
		_reveal(slot)
		_status_label.text = tr(&"QUIZ_FOUND") % _player_name(peer_id)
		_status_label.modulate = COLOR_RIGHT
		_right_sound.pitch_scale = 1.0 if me else 0.85
		_right_sound.play()
		_phase = PHASE_REVEAL
	elif me:
		_set_card_state(slot, CardState.WRONG)
		_status_label.text = tr(&"QUIZ_WRONG")
		_status_label.modulate = COLOR_WRONG
		_wrong_sound.play()
		Settings.vibrate(0.4, 0.4, 0.2)


@rpc("authority", "call_local", "reliable")
func _rpc_nobody(slot: int) -> void:
	_set_phase(PHASE_REVEAL, 0.0)
	_reveal(slot)
	_status_label.text = tr(&"QUIZ_NOBODY")
	_status_label.modulate = Color.WHITE


@rpc("authority", "call_local", "reliable")
func _rpc_target_choice(chooser: int, candidates: Array, duration: float) -> void:
	_set_phase(PHASE_TARGET, duration)
	_choosing = chooser == multiplayer.get_unique_id()
	_target_candidates.assign(candidates)
	_target_index = 0
	if _choosing:
		# Présélection : l'adversaire qui a le plus de vies.
		var best := 0
		for i in candidates.size():
			if lives.get(candidates[i], 0) > lives.get(candidates[best], 0):
				best = i
		_target_index = best
		_status_label.text = tr(&"QUIZ_CHOOSE")
	else:
		_status_label.text = tr(&"QUIZ_CHOOSING") % _player_name(chooser)
	_status_label.modulate = COLOR_RIGHT
	_refresh_life_cards()


@rpc("authority", "call_local", "reliable")
func _rpc_hit(attacker: int, target: int, lives_left: int) -> void:
	_set_phase(PHASE_REVEAL, 0.0)
	_choosing = false
	lives[target] = lives_left
	var text := tr(&"QUIZ_HIT") % [_player_name(attacker), _player_name(target)]
	if lives_left == 0:
		text += "  " + tr(&"QUIZ_OUT") % _player_name(target)
	_status_label.text = text
	_status_label.modulate = Color(1.0, 0.8, 0.5)
	_hit_sound.play()
	if target == multiplayer.get_unique_id():
		Settings.vibrate(0.8, 0.8, 0.4)
	_refresh_life_cards()
	var card: Button = _life_cards.get(target)
	if card:
		var tween := create_tween()
		card.pivot_offset = card.size * 0.5
		tween.tween_property(card, ^"scale", Vector2(1.15, 1.15), 0.1)
		tween.tween_property(card, ^"scale", Vector2.ONE, 0.25)


@rpc("authority", "call_local", "reliable")
func _rpc_set_lives(peer_id: int, value: int) -> void:
	lives[peer_id] = value
	_refresh_life_cards()


# --- Interface ---------------------------------------------------------------------------

func _set_phase(new_phase: StringName, duration: float) -> void:
	_phase = new_phase
	_phase_time = 0.0
	_phase_duration = duration


func _reveal(slot: int) -> void:
	for i in SLOT_COUNT:
		_set_card_state(i, CardState.RIGHT if i == slot else CardState.DIM)


func _player_name(peer_id: int) -> String:
	var info := get_player_info(peer_id)
	return info.display_name if info else "?"


## Décompte « 3, 2, 1 » de la phase de préparation.
func _update_countdown() -> void:
	var beat := clampi(3 - int(_phase_time / maxf(_phase_duration / 3.0, 0.01)), 1, 3)
	if beat == _countdown_value:
		return
	_countdown_value = beat
	_countdown_label.text = str(beat)
	_countdown_label.visible = true
	_countdown_label.pivot_offset = _countdown_label.size * 0.5
	_countdown_label.scale = Vector2(1.6, 1.6)
	_countdown_label.modulate = Color(1, 1, 1, 0)
	var tween := create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(_countdown_label, ^"scale", Vector2.ONE, 0.35)
	tween.tween_property(_countdown_label, ^"modulate", Color.WHITE, 0.2)
	_question_sound.pitch_scale = 0.9 + (3 - beat) * 0.15
	_question_sound.play()


func _set_card_state(slot: int, state: CardState) -> void:
	var card := _cards[slot]
	var color := SLOT_COLORS[slot]
	card.modulate = Color.WHITE
	match state:
		CardState.NORMAL:
			_apply_button_styles(card, _card_box(color.darkened(0.72), color, 5),
					_card_box(color.darkened(0.55), color.lightened(0.25), 6))
		CardState.PICKED:
			var picked := _card_box(color.darkened(0.4), Color.WHITE, 6)
			_apply_button_styles(card, picked, picked)
		CardState.RIGHT:
			var right := _card_box(Color(0.12, 0.45, 0.22), COLOR_RIGHT, 7)
			_apply_button_styles(card, right, right)
			var tween := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tween.tween_property(card, ^"scale", Vector2(1.08, 1.08), 0.12)
			tween.tween_property(card, ^"scale", Vector2.ONE, 0.25)
		CardState.WRONG:
			var wrong := _card_box(Color(0.45, 0.1, 0.12), COLOR_WRONG, 6)
			_apply_button_styles(card, wrong, wrong)
			var tween := create_tween()
			for offset in [12.0, -10.0, 7.0, -4.0, 0.0]:
				tween.tween_property(card, ^"position:x", CARD_POSITIONS[slot].x + offset, 0.05)
		CardState.DIM:
			card.modulate = Color(1, 1, 1, 0.35)


## Petite animation d'apparition des propositions, l'une après l'autre.
func _pop_cards() -> void:
	for slot in SLOT_COUNT:
		var card := _cards[slot]
		card.scale = Vector2(0.6, 0.6)
		card.modulate.a = 0.0
		var tween := create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.tween_property(card, ^"scale", Vector2.ONE, 0.3).set_delay(slot * 0.05)
		tween.tween_property(card, ^"modulate:a", 1.0, 0.2).set_delay(slot * 0.05)


static func _box(bg: Color, border: Color, border_width: int, radius: int, shadow: int = 8) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(border_width)
	box.set_corner_radius_all(radius)
	box.shadow_color = Color(0, 0, 0, 0.35)
	box.shadow_size = shadow
	box.shadow_offset = Vector2(0, 5)
	box.set_content_margin_all(14)
	box.anti_aliasing = true
	return box


static func _card_box(bg: Color, border: Color, border_width: int) -> StyleBoxFlat:
	return _box(Color(bg, 0.96), border, border_width, 26, 10)


static func _apply_button_styles(button: Button, normal: StyleBox, hover: StyleBox) -> void:
	for style_name: StringName in [&"normal", &"pressed", &"disabled", &"hover_pressed"]:
		button.add_theme_stylebox_override(style_name, normal)
	button.add_theme_stylebox_override(&"hover", hover)
	button.add_theme_stylebox_override(&"focus", StyleBoxEmpty.new())


func _style_static_hud() -> void:
	var panel := _box(Color(0.1, 0.07, 0.2, 0.88), Color(0.72, 0.52, 1.0), 4, 30, 16)
	panel.content_margin_top = 18
	panel.content_margin_bottom = 18
	_question_panel.add_theme_stylebox_override(&"panel", panel)
	_time_bar.add_theme_stylebox_override(&"background", _box(Color(0, 0, 0, 0.45), Color.TRANSPARENT, 0, 9, 0))
	_time_fill = _box(COLOR_RIGHT, Color.TRANSPARENT, 0, 9, 0)
	_time_fill.set_content_margin_all(0)
	_time_bar.add_theme_stylebox_override(&"fill", _time_fill)
	_countdown_label.visible = false
	_countdown_label.add_theme_color_override(&"font_color", Color(1.0, 0.85, 0.3))


func _build_cards() -> void:
	for slot in SLOT_COUNT:
		var color := SLOT_COLORS[slot]
		var card := Button.new()
		card.focus_mode = Control.FOCUS_NONE
		card.position = CARD_POSITIONS[slot]
		card.size = CARD_SIZE
		card.pivot_offset = CARD_SIZE * 0.5
		card.pressed.connect(_on_card_pressed.bind(slot))
		var label := Label.new()
		label.theme_type_variation = &"HeaderMedium"
		label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		label.offset_left = 74.0
		label.offset_right = -24.0
		card.add_child(label)
		var glyph := QuizGlyphView.new()
		glyph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		glyph.offset_top = 14.0
		glyph.offset_bottom = -14.0
		card.add_child(glyph)
		# Pastille de la couleur du bouton de manette correspondant, avec la flèche.
		var badge := Panel.new()
		badge.position = Vector2(16, 16)
		badge.size = Vector2(52, 52)
		badge.add_theme_stylebox_override(&"panel", _box(color, Color.WHITE, 3, 26, 4))
		card.add_child(badge)
		var arrow := Label.new()
		arrow.text = SLOT_ARROWS[slot]
		arrow.theme_type_variation = &"HeaderSmall"
		arrow.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		arrow.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		arrow.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		arrow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		arrow.add_theme_color_override(&"font_color", Color(0.12, 0.08, 0.2))
		arrow.add_theme_constant_override(&"outline_size", 0)
		badge.add_child(arrow)
		for child: Control in [label, glyph, badge, arrow]:
			child.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_diamond.add_child(card)
		_cards.append(card)
		_card_labels.append(label)
		_card_glyphs.append(glyph)
		_set_card_state(slot, CardState.NORMAL)


func _build_life_cards() -> void:
	for info in players:
		var card := Button.new()
		card.toggle_mode = true
		card.focus_mode = Control.FOCUS_NONE
		card.custom_minimum_size = Vector2(200, 132)
		card.pressed.connect(_on_life_card_pressed.bind(info.peer_id))
		var normal := _box(Color(0.11, 0.08, 0.2, 0.92), info.color, 0, 20)
		normal.border_width_top = 8
		var selected := _box(Color(0.3, 0.22, 0.45, 0.95), Color(1.0, 0.85, 0.3), 5, 20, 14)
		selected.border_width_top = 8
		for style_name: StringName in [&"normal", &"disabled"]:
			card.add_theme_stylebox_override(style_name, normal)
		for style_name: StringName in [&"pressed", &"hover", &"hover_pressed"]:
			card.add_theme_stylebox_override(style_name, selected)
		card.add_theme_stylebox_override(&"focus", StyleBoxEmpty.new())
		var box := VBoxContainer.new()
		box.name = "VBoxContainer"
		box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		box.alignment = BoxContainer.ALIGNMENT_CENTER
		box.add_theme_constant_override(&"separation", 0)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(box)
		for part in ["Name", "Hearts", "Mark"]:
			var label := Label.new()
			label.name = part
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
			label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			box.add_child(label)
		var name_label := box.get_node(^"Name") as Label
		name_label.text = info.display_name
		name_label.theme_type_variation = &"HeaderSmall"
		name_label.add_theme_color_override(&"font_color", info.color.lightened(0.3))
		var hearts := box.get_node(^"Hearts") as Label
		hearts.theme_type_variation = &"HeaderMedium"
		hearts.add_theme_color_override(&"font_color", Color(1.0, 0.32, 0.42))
		(box.get_node(^"Mark") as Label).theme_type_variation = &"HeaderSmall"
		_lives_row.add_child(card)
		_life_cards[info.peer_id] = card
	_refresh_life_cards()


func _set_life_mark(peer_id: int, mark: String) -> void:
	var card: Button = _life_cards.get(peer_id)
	if card:
		var label := card.get_node(^"VBoxContainer/Mark") as Label
		label.text = mark
		label.add_theme_color_override(&"font_color", COLOR_RIGHT if mark == "✓" else COLOR_WRONG)


func _refresh_life_cards() -> void:
	var selected := _target_candidates[_target_index] if _choosing and not _target_candidates.is_empty() else 0
	for peer_id in _life_cards:
		var card := _life_cards[peer_id]
		var left: int = lives.get(peer_id, 0)
		(card.get_node(^"VBoxContainer/Hearts") as Label).text = "♥".repeat(left) if left > 0 else "✗"
		card.modulate.a = 1.0 if left > 0 else 0.35
		card.set_pressed_no_signal(peer_id == selected)
		card.mouse_filter = Control.MOUSE_FILTER_STOP if _choosing and peer_id in _target_candidates else Control.MOUSE_FILTER_IGNORE


# --- Fantômes farceurs ---------------------------------------------------------------------
# Les éliminés flottent devant le décor ; leur souffle tache d'encre les réponses du joueur
# en tête (ou de l'un d'eux en cas d'égalité) pendant [constant INK_TIME] s.

func ghosts_enabled() -> bool:
	return true


func ghost_side_view() -> bool:
	return true


func ghost_bounds() -> Rect2:
	return Rect2(-13.0, -5.5, 26.0, 11.0)


func ghost_blast_radius() -> float:
	return 1.6


## Les fantômes des bots se baladent entre quelques points du décor.
func ghost_targets() -> Array[Vector3]:
	var targets: Array[Vector3] = []
	for spot: Vector2 in [Vector2(-10.0, 3.5), Vector2(10.0, -3.0), Vector2(0.0, 4.5), Vector2(-7.0, -4.5), Vector2(7.5, 4.0)]:
		targets.append(Vector3(spot.x, spot.y, GHOST_PLANE_Z))
	return targets


func _server_ghost_blast(ghost_peer_id: int, _at: Vector3) -> void:
	var leaders: Array[int] = []
	var best := 0
	for peer_id in alive_players():
		if lives[peer_id] > best:
			best = lives[peer_id]
			leaders = [peer_id]
		elif lives[peer_id] == best:
			leaders.append(peer_id)
	if leaders.is_empty():
		return
	var target := leaders[rng.randi() % leaders.size()]
	_rpc_ink.rpc(ghost_peer_id, target)
	for brain in _brains:
		if brain.is_for(target):
			brain.on_ink(INK_TIME)


@rpc("authority", "call_local", "reliable")
func _rpc_ink(ghost_peer_id: int, target: int) -> void:
	if target != multiplayer.get_unique_id():
		return
	_hit_sound.play()
	Settings.vibrate(0.4, 0.4, 0.2)
	var info := get_player_info(ghost_peer_id)
	_ink_color = info.color if info else Color.WHITE
	if _phase == PHASE_QUESTION and not _locked:
		_show_ink()
	else:
		_ink_pending = true # Pour la prochaine question.


## (Local) Taches d'encre sur les quatre cartes-réponses, qui s'effacent peu à peu.
func _show_ink() -> void:
	for card in _cards:
		var splat := InkSplat.new()
		splat.tint = _ink_color
		splat.seed_value = randi()
		splat.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		splat.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(splat)
		splat.scale = Vector2(0.2, 0.2)
		splat.pivot_offset = CARD_SIZE * 0.5
		var tween := splat.create_tween()
		tween.tween_property(splat, ^"scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.tween_interval(INK_TIME - 0.9)
		tween.tween_property(splat, ^"modulate:a", 0.0, 0.7)
		tween.tween_callback(splat.queue_free)


## Tache d'encre (quelques gros pâtés et des gouttelettes), teintée par la couleur du fantôme.
class InkSplat extends Control:
	var tint: Color = Color.WHITE
	var seed_value: int = 0

	func _draw() -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		var ink := Color(0.1, 0.05, 0.16).lerp(tint, 0.18)
		var shine := ink.lightened(0.25)
		for i in 9:
			var at := Vector2(size.x * (0.08 + 0.84 * i / 8.0), size.y * rng.randf_range(0.3, 0.7))
			draw_circle(at, rng.randf_range(42.0, 66.0), ink)
		for i in 12:
			var angle := rng.randf() * TAU
			var at := size * 0.5 + Vector2(cos(angle) * size.x * 0.56, sin(angle) * size.y * 0.62)
			draw_circle(at, rng.randf_range(5.0, 13.0), ink)
		for i in 3:
			draw_circle(Vector2(size.x * rng.randf_range(0.2, 0.8), size.y * rng.randf_range(0.3, 0.5)), rng.randf_range(6.0, 10.0), shine)


func ghost_hint_key() -> StringName:
	return &"GHOST_HINT_QUIZ"
