class_name BouncyTitle
extends HBoxContainer
## Titre du menu principal, lettre par lettre : chaque lettre saute quand on la survole et
## s'écrase comme de la gelée quand on clique dessus. Taper les lettres du titre dans l'ordre
## déclenche [signal secret_found] (le menu lance alors le « mode fête »).

signal letter_clicked(global_center: Vector2)
signal secret_found

const POP_SOUND: AudioStream = preload("res://assets/audio/sfx/jump.ogg")
## Délai maximal entre deux lettres de la combinaison secrète.
const SECRET_TIMEOUT: float = 1.6

var _letters: Array[Label] = []
var _sequence: Array[int] = [] ## Indices des lettres (hors espaces / ponctuation) dans l'ordre.
var _progress: int = 0
var _last_click_msec: int = 0
var _sound := AudioStreamPlayer.new()


func _ready() -> void:
	alignment = BoxContainer.ALIGNMENT_CENTER
	add_theme_constant_override(&"separation", 0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sound.stream = POP_SOUND
	_sound.bus = &"SFX"
	add_child(_sound)
	_build()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_build()


func _build() -> void:
	for child in get_children():
		if child != _sound:
			remove_child(child)
			child.queue_free()
	_letters.clear()
	_sequence.clear()
	_progress = 0
	var text := tr(&"GAME_TITLE")
	for index in text.length():
		var character := text[index]
		# Un support à taille fixe par lettre : la lettre peut bouger sans déranger la mise en page.
		var slot := Control.new()
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(slot)
		var letter := Label.new()
		letter.text = character
		letter.theme_type_variation = &"TitleLabel"
		letter.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		slot.add_child(letter)
		var letter_size := letter.get_combined_minimum_size()
		if character == " ":
			letter_size.x *= 0.6
		# Les lettres se chevauchent un peu (gros contour) : rendu plus compact.
		slot.custom_minimum_size = Vector2(maxf(letter_size.x - 14.0, 8.0), letter_size.y)
		letter.size = letter_size
		letter.position = Vector2((slot.custom_minimum_size.x - letter_size.x) * 0.5, 0.0)
		letter.pivot_offset = Vector2(letter_size.x * 0.5, letter_size.y * 0.75)
		_letters.append(letter)
		if character.to_upper() == character.to_lower(): # Espace, ponctuation : pas cliquable.
			continue
		var letter_index := _letters.size() - 1
		_sequence.append(letter_index)
		letter.mouse_filter = Control.MOUSE_FILTER_STOP
		letter.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		letter.mouse_entered.connect(_hop.bind(letter_index))
		letter.gui_input.connect(_on_letter_input.bind(letter_index))


## Petite vague qui traverse le titre (intro, mode fête).
func wave(height: float = 30.0, step: float = 0.07) -> void:
	for index in _letters.size():
		var letter := _letters[index]
		var tween := letter.create_tween()
		tween.tween_interval(index * step)
		tween.tween_property(letter, ^"position:y", -height, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(letter, ^"position:y", 0.0, 0.4).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)


func _hop(index: int) -> void:
	var letter := _letters[index]
	if letter.has_meta(&"busy"):
		return
	letter.set_meta(&"busy", true)
	var tween := letter.create_tween()
	tween.tween_property(letter, ^"position:y", -22.0, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(letter, ^"rotation", deg_to_rad(randf_range(-8.0, 8.0)), 0.12)
	tween.tween_property(letter, ^"position:y", 0.0, 0.35).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(letter, ^"rotation", 0.0, 0.35)
	tween.tween_callback(letter.remove_meta.bind(&"busy"))


func _on_letter_input(event: InputEvent, index: int) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	accept_event()
	var letter := _letters[index]
	# Écrasement façon gelée.
	var tween := letter.create_tween()
	tween.tween_property(letter, ^"scale", Vector2(1.45, 0.6), 0.07)
	tween.tween_property(letter, ^"scale", Vector2.ONE, 0.6).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_sound.pitch_scale = 0.8 + _sequence.find(index) * 0.12 + randf_range(-0.03, 0.03)
	_sound.play()
	letter_clicked.emit(letter.get_global_rect().get_center())
	_advance_secret(index)


## Combinaison secrète : toutes les lettres du titre, dans l'ordre, sans traîner.
func _advance_secret(index: int) -> void:
	var now := Time.get_ticks_msec()
	if now - _last_click_msec > SECRET_TIMEOUT * 1000.0:
		_progress = 0
	_last_click_msec = now
	if _sequence.is_empty():
		return
	if index == _sequence[_progress]:
		_progress += 1
		if _progress >= _sequence.size():
			_progress = 0
			secret_found.emit()
	else:
		_progress = 1 if index == _sequence[0] else 0
