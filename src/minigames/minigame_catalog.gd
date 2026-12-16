class_name MinigameCatalog
extends Resource
## Liste des mini-jeux disponibles et tirage aléatoire « en sac » :
## un mini-jeu ne revient pas tant que tous les autres n'ont pas été joués.

@export var minigames: Array[MinigameDefinition] = []

var _bag: Array[StringName] = []


func get_definition(id: StringName) -> MinigameDefinition:
	for definition in minigames:
		if definition.id == id:
			return definition
	return null


func reset_bag() -> void:
	_bag.clear()


func pick_next(player_count: int, rng: RandomNumberGenerator, previous: StringName = &"") -> MinigameDefinition:
	var eligible := minigames.filter(func(d: MinigameDefinition) -> bool: return d.min_players <= player_count)
	if eligible.is_empty():
		return null
	if _bag.is_empty():
		for definition: MinigameDefinition in eligible:
			_bag.append(definition.id)
		# Évite de rejouer immédiatement le même mini-jeu lors d'un nouveau sac.
		if _bag.size() > 1:
			_bag.erase(previous)
	var index := rng.randi_range(0, _bag.size() - 1)
	var id := _bag[index]
	_bag.remove_at(index)
	var definition := get_definition(id)
	return definition if definition and definition.min_players <= player_count else pick_next(player_count, rng, previous)


## Tire [param count] mini-jeux différents pour un vote, dans le sac (sans les en retirer :
## seul le gagnant du vote est consommé via [method mark_played]). [param previous] n'est
## proposé que s'il n'y a pas assez d'autres mini-jeux.
func pick_candidates(count: int, player_count: int, rng: RandomNumberGenerator, previous: StringName = &"") -> Array[MinigameDefinition]:
	var eligible: Array[StringName] = []
	for definition in minigames:
		if definition.min_players <= player_count:
			eligible.append(definition.id)
	_bag = _bag.filter(func(id: StringName) -> bool: return id in eligible)
	var pool: Array[StringName] = _bag.filter(func(id: StringName) -> bool: return id != previous)
	# Sac presque vide : on complète avec les autres mini-jeux (le précédent en dernier recours).
	if pool.size() < count:
		var extra: Array[StringName] = eligible.filter(func(id: StringName) -> bool:
			return id not in pool and id != previous)
		_shuffle(extra, rng)
		while pool.size() < count and not extra.is_empty():
			pool.append(extra.pop_back())
		if pool.size() < count and previous in eligible:
			pool.append(previous)
	_shuffle(pool, rng)
	var picked: Array[MinigameDefinition] = []
	for id in pool.slice(0, count):
		picked.append(get_definition(id))
	return picked


## Le mini-jeu choisi sort du sac (le sac se remplit à nouveau quand il est vide).
func mark_played(id: StringName, player_count: int) -> void:
	_bag.erase(id)
	if _bag.is_empty():
		for definition in minigames:
			if definition.min_players <= player_count and definition.id != id:
				_bag.append(definition.id)


func _shuffle(list: Array, rng: RandomNumberGenerator) -> void:
	for i in range(list.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap: Variant = list[i]
		list[i] = list[j]
		list[j] = swap
