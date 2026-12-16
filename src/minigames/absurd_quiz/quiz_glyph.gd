class_name QuizGlyph
extends RefCounted
## Symboles abstraits pour les questions « Trouvez le symbole identique ».
##
## Un symbole = [constant ELEMENTS] formes posées sur une grille 3 × 3. Chaque forme est
## codée par 4 entiers : [type, case, couleur, rotation]. Le jeu complet (modèle + 4
## propositions) est généré à partir d'une graine : tous les pairs obtiennent le même.
## Chaque intrus ne diffère du modèle que par UN détail (couleur voisine, forme proche,
## rotation, forme déplacée ou deux formes échangées).

enum Kind { CIRCLE, RING, SQUARE, TRIANGLE, HALF_DISC, BAR, ELL, CROSS }

const ELEMENTS: int = 4
const STRIDE: int = 4
const PALETTE: Array[Color] = [
	Color(0.9, 0.25, 0.25), Color(0.98, 0.55, 0.15), Color(0.95, 0.82, 0.15),
	Color(0.3, 0.72, 0.35), Color(0.25, 0.5, 0.95), Color(0.62, 0.35, 0.9),
]
## Couleurs voisines (faciles à confondre d'un coup d'œil).
const CLOSE_COLORS: Array[Array] = [[1, 5], [0, 2], [1, 3], [2, 4], [3, 5], [4, 0]]
## Forme qui ressemble à chaque forme.
const SIMILAR_KINDS: Array[int] = [Kind.RING, Kind.CIRCLE, Kind.CROSS, Kind.HALF_DISC, Kind.TRIANGLE, Kind.ELL, Kind.BAR, Kind.SQUARE]
## Nombre d'orientations différentes de chaque forme.
const ROTATIONS: Array[int] = [1, 1, 1, 4, 4, 2, 4, 2]

enum Mutation { COLOR, KIND, ROTATE, MOVE, SWAP }


## Renvoie [modèle, proposition 0, …, proposition 3] ; la copie exacte est en [param correct_slot].
static func generate_set(seed_value: int, correct_slot: int) -> Array[PackedInt32Array]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var model := _random_glyph(rng)
	var seen: Array[PackedInt32Array] = [model]
	var mutations: Array[int] = [Mutation.COLOR, Mutation.KIND, Mutation.ROTATE, Mutation.MOVE, Mutation.SWAP]
	_shuffle(mutations, rng)
	var result: Array[PackedInt32Array] = [model]
	var next := 0
	for slot in 4:
		if slot == correct_slot:
			result.append(model)
			continue
		var variant := PackedInt32Array()
		for attempt in 40:
			variant = _mutate(model, mutations[(next + attempt) % mutations.size()], rng)
			if not variant.is_empty() and variant not in seen:
				break
		next += 1
		seen.append(variant)
		result.append(variant)
	return result


static func _random_glyph(rng: RandomNumberGenerator) -> PackedInt32Array:
	var cells: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7, 8]
	_shuffle(cells, rng)
	var glyph := PackedInt32Array()
	var looks: Array[Vector3i] = []
	var i := 0
	while looks.size() < ELEMENTS:
		var kind := rng.randi_range(0, Kind.size() - 1)
		var look := Vector3i(kind, rng.randi_range(0, PALETTE.size() - 1), rng.randi_range(0, ROTATIONS[kind] - 1))
		# Formes toutes différentes : un échange de places reste visible.
		if look in looks:
			continue
		looks.append(look)
		glyph.append_array([look.x, cells[i], look.y, look.z])
		i += 1
	return glyph


static func _mutate(model: PackedInt32Array, mutation: int, rng: RandomNumberGenerator) -> PackedInt32Array:
	var glyph := model.duplicate()
	var e := rng.randi_range(0, ELEMENTS - 1) * STRIDE
	match mutation:
		Mutation.COLOR:
			glyph[e + 2] = CLOSE_COLORS[glyph[e + 2]][rng.randi() % 2]
		Mutation.KIND:
			glyph[e] = SIMILAR_KINDS[glyph[e]]
			glyph[e + 3] = glyph[e + 3] % ROTATIONS[glyph[e]]
		Mutation.ROTATE:
			var rotatable: Array[int] = []
			for k in ELEMENTS:
				if ROTATIONS[glyph[k * STRIDE]] > 1:
					rotatable.append(k * STRIDE)
			if rotatable.is_empty():
				return PackedInt32Array()
			e = rotatable[rng.randi() % rotatable.size()]
			var steps := ROTATIONS[glyph[e]]
			glyph[e + 3] = (glyph[e + 3] + rng.randi_range(1, steps - 1)) % steps
		Mutation.MOVE:
			var cell := glyph[e + 1]
			var free: Array[int] = []
			for offset: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				var target := Vector2i(cell % 3, cell / 3) + offset
				var index := target.y * 3 + target.x
				if target.x >= 0 and target.x < 3 and target.y >= 0 and target.y < 3 and not _is_occupied(glyph, index):
					free.append(index)
			if free.is_empty():
				return PackedInt32Array()
			glyph[e + 1] = free[rng.randi() % free.size()]
		Mutation.SWAP:
			var other := (e / STRIDE + rng.randi_range(1, ELEMENTS - 1)) % ELEMENTS * STRIDE
			var cell := glyph[e + 1]
			glyph[e + 1] = glyph[other + 1]
			glyph[other + 1] = cell
	return glyph


static func _is_occupied(glyph: PackedInt32Array, cell: int) -> bool:
	for k in ELEMENTS:
		if glyph[k * STRIDE + 1] == cell:
			return true
	return false


## Mélange déterministe (Array.shuffle() utilise le générateur global).
static func _shuffle(array: Array, rng: RandomNumberGenerator) -> void:
	for i in range(array.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Variant = array[i]
		array[i] = array[j]
		array[j] = tmp
