class_name FreezeBotBrain
extends Node
## IA d'un coureur contrôlé par l'ordinateur. N'existe que sur le serveur.
##
## Pendant le décompte, elle alterne les deux touches d'action à sa cadence, et s'arrête
## un peu avant la fin estimée (plus ou moins prudemment selon la difficulté).
## Quand la statue regarde, elle tape sa combinaison touche par touche, avec un temps de
## réaction et un risque de faute de frappe.

class Profile:
	var mash_rate: float ## Appuis par seconde.
	var stop_margin: float ## S'arrête quand il reste moins de ce temps de décompte…
	var timing_error: float ## Erreur relative d'estimation de la durée du décompte (écart-type).
	var reaction: float ## Délai avant la première touche de la combinaison.
	var key_delay: float ## Délai entre deux touches.
	var mistake_chance: float

	func _init(p_rate: float, p_margin: float, p_error: float, p_reaction: float,
			p_key_delay: float, p_mistake: float) -> void:
		mash_rate = p_rate
		stop_margin = p_margin
		timing_error = p_error
		reaction = p_reaction
		key_delay = p_key_delay
		mistake_chance = p_mistake

const ACTIONS: Array[StringName] = [&"action_primary", &"action_secondary"]

var _runner: FreezeRunner
var _race: FreezeRace
var _profile: Profile
var _rng := RandomNumberGenerator.new()
var _seen_serial: int = -1
var _mash_left: float = 0.0
var _next_action: int = 0
var _stop_at: float = 0.0
var _key_left: float = 0.0
## Temps pendant lequel le bot continue de courir après « Soleil ! » (il ne s'y attendait pas).
var _overshoot: float = 0.0


static func profile_for(difficulty: PlayerInfo.BotDifficulty) -> Profile:
	match difficulty:
		PlayerInfo.BotDifficulty.EASY:
			return Profile.new(6.9, 0.15, 0.22, 0.7, 0.3, 0.12)
		PlayerInfo.BotDifficulty.HARD:
			return Profile.new(7.4, 0.2, 0.13, 0.3, 0.14, 0.03)
	return Profile.new(7.2, 0.2, 0.16, 0.5, 0.2, 0.07)


func setup(runner: FreezeRunner, race: FreezeRace, difficulty: PlayerInfo.BotDifficulty) -> void:
	_runner = runner
	_race = race
	_profile = profile_for(difficulty)
	_rng.randomize()


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server() or not _runner.controls_enabled or _runner.is_caught:
		return
	if _race.phase_serial != _seen_serial:
		_seen_serial = _race.phase_serial
		_on_new_phase()
	match _race.phase:
		FreezeRace.PHASE_COUNTING:
			_mash(delta, false)
		FreezeRace.PHASE_WATCHING:
			if _race.phase_time < _overshoot:
				_mash(delta, true)
			else:
				_type_combo(delta)


func _on_new_phase() -> void:
	if _race.phase == FreezeRace.PHASE_WATCHING:
		# Encore lancé au moment du retournement : il faut le temps de réagir.
		_overshoot = (-_stop_at + _profile.reaction * 0.5) if _stop_at < 0.0 else 0.0
	# Comme un humain, le bot ne connaît pas la durée exacte : il l'estime, plus ou moins bien.
	_stop_at = _profile.stop_margin + _race.phase_duration * _rng.randfn(0.0, _profile.timing_error)
	_mash_left = _rng.randf_range(0.05, 0.2)
	_key_left = _profile.reaction * _rng.randf_range(0.8, 1.3)


func _mash(delta: float, surprised: bool) -> void:
	if not surprised and _race.phase_time_left() < _stop_at:
		return # Prudence : la statue va se retourner.
	_mash_left -= delta
	if _mash_left > 0.0:
		return
	_mash_left = 1.0 / _profile.mash_rate * _rng.randf_range(0.85, 1.15)
	_runner.input.press_action(ACTIONS[_next_action])
	_next_action = 1 - _next_action


func _type_combo(delta: float) -> void:
	if _runner.combo_done or _runner.combo_letters.is_empty():
		return
	_key_left -= delta
	if _key_left > 0.0:
		return
	_key_left = _profile.key_delay * _rng.randf_range(0.8, 1.25)
	var letter := _runner.combo_letters[_runner.combo_step]
	if _rng.randf() < _profile.mistake_chance:
		letter = FreezeRace.LETTERS[_rng.randi() % FreezeRace.LETTERS.length()]
	_race.server_combo_input(_runner.peer_id, letter, -1)
