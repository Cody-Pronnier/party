class_name TideBotBrain
extends Node
## IA d'un grimpeur. N'existe que sur le serveur.
## Au sol, elle choisit une plateforme accessible au-dessus d'elle (de préférence haute et
## proche), se place sous elle ou à portée de saut, saute en maintenant la touche et se dirige
## vers son centre en l'air. Réflexes, précision et vitesse dépendent de la difficulté.

class Profile:
	var think_time: float
	var aim_noise: float ## Erreur de placement (m).
	var speed_factor: float
	var blunder: float ## Probabilité de choisir une cible au hasard.

	func _init(p_think: float, p_noise: float, p_speed: float, p_blunder: float) -> void:
		think_time = p_think
		aim_noise = p_noise
		speed_factor = p_speed
		blunder = p_blunder

## Hauteur atteignable (un peu moins que le sommet du saut, par prudence).
const REACH_HEIGHT: float = 2.3
## Distance horizontale à partir de laquelle on saute vers une plateforme décalée.
const JUMP_REACH: float = 2.6
const TARGET_TIMEOUT: float = 3.0
## Temps approximatif avant d'arriver à hauteur de la cible (anticipation des plateformes mobiles).
const LEAD_TIME: float = 0.35

var _climber: TideClimber
var _profile: Profile
var _rng := RandomNumberGenerator.new()
var _think_left: float = 0.0
var _target: int = -1
var _target_age: float = 0.0
var _offset: float = 0.0
var _jumping: bool = false


static func profile_for(difficulty: PlayerInfo.BotDifficulty) -> Profile:
	match difficulty:
		PlayerInfo.BotDifficulty.EASY:
			return Profile.new(0.24, 0.45, 0.85, 0.12)
		PlayerInfo.BotDifficulty.HARD:
			return Profile.new(0.07, 0.12, 1.0, 0.02)
	return Profile.new(0.15, 0.35, 0.9, 0.1)


func setup(climber: TideClimber, difficulty: PlayerInfo.BotDifficulty) -> void:
	_climber = climber
	_profile = profile_for(difficulty)
	_rng.randomize()


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		return
	var input := _climber.input
	if not _climber.controls_enabled or _climber.is_out or not _climber.tower.is_built():
		input.move_direction = Vector2.ZERO
		input.set_held(&"action_primary", false)
		return
	_target_age += delta
	if _climber.grounded and _jumping:
		_jumping = false
		input.set_held(&"action_primary", false)
	# Décisions (choix de la cible, saut) au rythme des réflexes ; pilotage à chaque image.
	_think_left -= delta
	var decide := _think_left <= 0.0
	if decide:
		_think_left = _profile.think_time * _rng.randf_range(0.8, 1.2)
	var tower := _climber.tower
	var time := _climber.time()
	var x := _climber.position.x
	var y := _climber.position.y
	if _climber.grounded:
		if decide and (_target < 0 or tower.py[_target] <= y + 0.1 or _target_age > TARGET_TIMEOUT):
			_pick_target()
		if _target < 0:
			# Rien d'accessible : descend d'un étage (ou s'écarte du mur au sol).
			input.move_direction = Vector2(0.0, 1.0) if _climber.platform_index > 0 else Vector2(-signf(x) * 0.5, 0.0)
			return
		var target_x := tower.platform_x(_target, time + LEAD_TIME)
		var margin := maxf(tower.hw[_target] - 0.35, 0.0)
		var desired := clampf(x, target_x - margin, target_x + margin) + _offset
		# On reste sur sa plateforme : au pire, on se place au bord pour sauter.
		var own := _climber.platform_index
		var own_x := tower.platform_x(own, time)
		var own_margin := maxf(tower.hw[own] - 0.3, 0.0)
		var stand := clampf(desired, own_x - own_margin, own_x + own_margin)
		var dx := stand - x
		# Freine à l'approche (la vitesse actuelle compte pour ne pas dépasser le bord).
		var braking := dx - _climber.velocity.x * 0.08
		input.move_direction = Vector2(clampf(braking * 2.5, -1.0, 1.0) * _profile.speed_factor, 0.0)
		# Hors de portée (cul-de-sac) : tente quand même le saut après un moment au bord.
		var in_reach := absf(desired - x) < JUMP_REACH * _profile.speed_factor or _target_age > 1.0
		if decide and in_reach and absf(dx) < 0.45:
			input.press_action(&"action_primary")
			input.set_held(&"action_primary", true)
			_jumping = true
	elif _target >= 0:
		# En l'air : vers le centre de la cible.
		var center := tower.platform_x(_target, time + 0.1) + _offset * 0.5
		input.move_direction = Vector2(clampf((center - x) * 2.5, -1.0, 1.0) * _profile.speed_factor, 0.0)


func _pick_target() -> void:
	var tower := _climber.tower
	var x := _climber.position.x
	var y := _climber.position.y
	var time := _climber.time()
	var candidates: Array[int] = []
	var best := -1
	var best_score := -INF
	var own := _climber.platform_index
	var own_x := tower.platform_x(own, time)
	var index := tower.first_at_or_above(y + 0.5)
	while index < tower.count() and tower.py[index] <= y + REACH_HEIGHT:
		# Écart horizontal entre sa plateforme et la cible : trop loin = inaccessible.
		var span_gap := absf(tower.platform_x(index, time) - own_x) - tower.hw[index] - tower.hw[own]
		if span_gap > JUMP_REACH - 0.6:
			index += 1
			continue
		candidates.append(index)
		var gap := maxf(absf(tower.platform_x(index, time) - x) - tower.hw[index], 0.0)
		var score := (tower.py[index] - y) - gap * 0.45
		if score > best_score:
			best_score = score
			best = index
		index += 1
	if not candidates.is_empty() and _rng.randf() < _profile.blunder:
		best = candidates[_rng.randi_range(0, candidates.size() - 1)]
	if best < 0:
		best = _fallback_target(y, own_x, time)
	_target = best
	_target_age = 0.0
	_offset = _rng.randfn(0.0, _profile.aim_noise)


## Cul-de-sac : la plateforme au-dessus la moins éloignée, même hors de portée (on tentera le
## saut depuis le bord). -1 s'il n'y a rien au-dessus (le bot redescend alors d'un étage).
func _fallback_target(y: float, own_x: float, time: float) -> int:
	var tower := _climber.tower
	var best := -1
	var best_gap := INF
	var index := tower.first_at_or_above(y + 0.5)
	while index < tower.count() and tower.py[index] <= y + REACH_HEIGHT + 0.3:
		var gap := absf(tower.platform_x(index, time) - own_x) - tower.hw[index]
		if gap < best_gap:
			best_gap = gap
			best = index
		index += 1
	return best
