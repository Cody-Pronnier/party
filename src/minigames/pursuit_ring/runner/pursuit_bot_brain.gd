class_name PursuitBotBrain
extends Node
## IA d'un coureur contrôlé par l'ordinateur. N'existe que sur le serveur.
##
## Elle alterne les deux touches d'action à sa cadence, avec des accélérations (quand la cible
## est proche ou qu'un poursuivant menace) et des coups de mou. De temps en temps elle se
## trompe de touche et trébuche, comme un humain trop pressé.

class Profile:
	var mash_rate: float ## Appuis par seconde en régime normal.
	var burst_rate: float ## Appuis par seconde quand ça devient serré.
	var mistake_chance: float ## Probabilité d'appuyer deux fois sur la même touche.
	var slump_chance: float ## Probabilité (par seconde) d'un coup de mou.

	func _init(p_rate: float, p_burst: float, p_mistake: float, p_slump: float) -> void:
		mash_rate = p_rate
		burst_rate = p_burst
		mistake_chance = p_mistake
		slump_chance = p_slump

## Distance en dessous de laquelle le bot donne tout (cible ou poursuivant).
const PRESSURE_RANGE: float = 6.0
const SLUMP_DURATION: float = 1.2

var _runner: PursuitRunner
var _ring: PursuitRing
var _profile: Profile
var _rng := RandomNumberGenerator.new()
var _press_left: float = 0.0
var _next_action: int = 0
var _slump_left: float = 0.0


static func profile_for(difficulty: PlayerInfo.BotDifficulty) -> Profile:
	match difficulty:
		PlayerInfo.BotDifficulty.EASY:
			return Profile.new(6.0, 7.0, 0.05, 0.12)
		PlayerInfo.BotDifficulty.HARD:
			return Profile.new(8.2, 9.6, 0.008, 0.03)
	return Profile.new(7.1, 8.3, 0.02, 0.07)


func setup(runner: PursuitRunner, ring: PursuitRing, difficulty: PlayerInfo.BotDifficulty) -> void:
	_runner = runner
	_ring = ring
	_profile = profile_for(difficulty)
	_rng.randomize()
	_next_action = _rng.randi() % 2


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server() or not _runner.controls_enabled or _runner.is_out:
		return
	if _slump_left > 0.0:
		_slump_left -= delta
	elif _rng.randf() < _profile.slump_chance * delta:
		_slump_left = SLUMP_DURATION * _rng.randf_range(0.6, 1.3)
	_press_left -= delta
	if _press_left > 0.0:
		return
	var rate := _profile.mash_rate
	var pressure := minf(_ring.gap_to_target(_runner), _ring.gap_to_chaser(_runner))
	if pressure < PRESSURE_RANGE:
		rate = _profile.burst_rate
	if _slump_left > 0.0:
		rate *= 0.6
	_press_left = 1.0 / rate * _rng.randf_range(0.8, 1.2)
	if _rng.randf() >= _profile.mistake_chance:
		_next_action = 1 - _next_action
	_runner.input.press_action(PlayerInput.ACTIONS[_next_action])
