class_name ClickConfetti
extends Control
## Gerbes de confettis du menu principal (clic dans le vide, lettres du titre, mode fête),
## avec un compteur de combo quand on enchaîne les clics.

const POP_SOUND: AudioStream = preload("res://assets/audio/sfx/jump.ogg")
const COMBO_SOUND: AudioStream = preload("res://assets/audio/sfx/coin.ogg")
## Écart maximal entre deux clics pour prolonger le combo.
const COMBO_WINDOW: float = 0.7

var _combo: int = 0
var _last_burst_msec: int = 0
var _combo_label: Label
var _sound := AudioStreamPlayer.new()
var _combo_sound := AudioStreamPlayer.new()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for player: AudioStreamPlayer in [_sound, _combo_sound]:
		player.bus = &"SFX"
		add_child(player)
	_sound.stream = POP_SOUND
	_combo_sound.stream = COMBO_SOUND
	_combo_label = Label.new()
	_combo_label.theme_type_variation = &"HeaderMedium"
	_combo_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_combo_label.add_theme_color_override(&"font_color", Color("#ffd23f"))
	_combo_label.modulate.a = 0.0
	add_child(_combo_label)


## Clic du joueur : gerbe + combo. Renvoie la longueur du combo en cours.
func click_burst(at: Vector2) -> int:
	var now := Time.get_ticks_msec()
	_combo = _combo + 1 if now - _last_burst_msec < COMBO_WINDOW * 1000.0 else 1
	_last_burst_msec = now
	burst(at, 1.0 + minf(_combo * 0.06, 1.0))
	_sound.pitch_scale = 1.0 + minf(_combo * 0.04, 0.8) + randf_range(-0.05, 0.05)
	_sound.play()
	if _combo >= 3:
		_show_combo(at)
	if _combo > 0 and _combo % 10 == 0:
		_combo_sound.pitch_scale = 1.0 + _combo / 100.0
		_combo_sound.play()
	return _combo


## Gerbe de confettis en [param at] (coordonnées globales).
func burst(at: Vector2, strength: float = 1.0) -> void:
	var particles := CPUParticles2D.new()
	particles.position = at - global_position
	particles.one_shot = true
	particles.explosiveness = 0.95
	particles.amount = int(26 * strength)
	particles.lifetime = 1.1
	particles.direction = Vector2.UP
	particles.spread = 75.0
	particles.initial_velocity_min = 260.0 * strength
	particles.initial_velocity_max = 520.0 * strength
	particles.gravity = Vector2(0.0, 900.0)
	particles.damping_min = 40.0
	particles.damping_max = 90.0
	particles.angular_velocity_min = -540.0
	particles.angular_velocity_max = 540.0
	particles.scale_amount_min = 6.0
	particles.scale_amount_max = 12.0
	var colors := Gradient.new()
	var offsets := PackedFloat32Array()
	var values := PackedColorArray()
	for i in MenuConfetti.COLORS.size():
		offsets.append(float(i) / (MenuConfetti.COLORS.size() - 1))
		values.append(MenuConfetti.COLORS[i])
	colors.offsets = offsets
	colors.colors = values
	particles.color_initial_ramp = colors
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0.0, 0.75, 1.0])
	fade.colors = PackedColorArray([Color.WHITE, Color.WHITE, Color(1, 1, 1, 0)])
	particles.color_ramp = fade
	add_child(particles)
	particles.emitting = true
	particles.finished.connect(particles.queue_free)


## Pluie de confettis sur tout l'écran (mode fête).
func shower() -> void:
	for i in 14:
		var at := global_position + Vector2(randf() * size.x, size.y + 20.0)
		get_tree().create_timer(i * 0.08).timeout.connect(burst.bind(at, 2.2))
	_combo_sound.pitch_scale = 1.3
	_combo_sound.play()


func _show_combo(at: Vector2) -> void:
	_combo_label.text = "x%d" % _combo
	_combo_label.reset_size()
	_combo_label.position = at - global_position + Vector2(-_combo_label.size.x * 0.5, -110.0)
	_combo_label.pivot_offset = _combo_label.size * 0.5
	_combo_label.modulate.a = 1.0
	_combo_label.scale = Vector2.ONE * (1.5 + minf(_combo * 0.02, 0.8))
	_combo_label.rotation = randf_range(-0.15, 0.15)
	var tween := _combo_label.create_tween()
	tween.tween_property(_combo_label, ^"scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_interval(0.5)
	tween.tween_property(_combo_label, ^"modulate:a", 0.0, 0.3)
