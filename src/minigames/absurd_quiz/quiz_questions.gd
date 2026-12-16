class_name QuizQuestions
extends RefCounted
## Banque de questions absurdes (la réponse est dans la question !).
##
## Textes dans translations.csv : QUIZ_Qnn (question), QUIZ_Ann (bonne réponse) et,
## facultatif, QUIZ_Rnn (trois rimes « Flanc|Grand|Plan »). Les mauvaises réponses sont
## générées sur chaque pair, dans sa langue, à partir d'une graine commune : soit les rimes,
## soit des fautes d'orthographe de la bonne réponse (« Blancs », « Bllanc », « Blenc »…).

const COUNT: int = 20
const VOWELS: String = "aeiouéèy"
const LOOKALIKES: Dictionary[String, String] = {
	"b": "d", "d": "b", "m": "n", "n": "m", "u": "v", "v": "u", "i": "l", "l": "i",
	"c": "k", "k": "c", "t": "f", "f": "t", "é": "e", "e": "é", "s": "z", "z": "s",
}


static func question_key(id: int) -> StringName:
	return StringName("QUIZ_Q%02d" % (id + 1))


static func answer_key(id: int) -> StringName:
	return StringName("QUIZ_A%02d" % (id + 1))


static func rhymes_key(id: int) -> StringName:
	return StringName("QUIZ_R%02d" % (id + 1))


## Les 4 propositions (bonne réponse à l'emplacement [param correct_slot]).
static func build_options(id: int, seed_value: int, correct_slot: int) -> PackedStringArray:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var answer := TranslationServer.translate(answer_key(id))
	var rhymes := TranslationServer.translate(rhymes_key(id)).split("|", false)
	var use_rhymes := rhymes.size() >= 3 and String(rhymes_key(id)) not in rhymes
	var distractors := rhymes if use_rhymes and rng.randf() < 0.5 else misspellings(answer, 3, rng)
	for i in range(distractors.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := distractors[i]
		distractors[i] = distractors[j]
		distractors[j] = tmp
	var options := PackedStringArray()
	var next := 0
	for slot in 4:
		if slot == correct_slot:
			options.append(answer)
		else:
			options.append(distractors[next])
			next += 1
	return options


## [param count] fautes d'orthographe distinctes de [param word] (déterministe selon [param rng]).
static func misspellings(word: String, count: int, rng: RandomNumberGenerator) -> PackedStringArray:
	var result := PackedStringArray()
	var seen := PackedStringArray([word.to_lower()])
	var tries := 0
	while result.size() < count and tries < 300:
		tries += 1
		var candidate := _mutate(word, rng.randi_range(0, 5), rng)
		if candidate == "" or candidate.to_lower() in seen:
			continue
		seen.append(candidate.to_lower())
		result.append(candidate)
	while result.size() < count:
		result.append(word + "e".repeat(result.size() + 1))
	return result


static func _mutate(word: String, operation: int, rng: RandomNumberGenerator) -> String:
	var n := word.length()
	if n < 3:
		return word + "s" if operation == 2 else ""
	match operation:
		0: # Lettre doublée : « Bllanc ».
			var i := rng.randi_range(1, n - 1)
			return word.insert(i, word[i]) if _is_letter(word[i]) else ""
		1: # Voyelle changée : « Blenc ».
			var indices: Array[int] = []
			for i in n:
				if VOWELS.contains(word[i].to_lower()):
					indices.append(i)
			if indices.is_empty():
				return ""
			var i: int = indices[rng.randi() % indices.size()]
			var vowel := VOWELS[rng.randi() % VOWELS.length()]
			return "" if vowel == word[i].to_lower() else _replace_at(word, i, vowel)
		2: # Pluriel ajouté ou retiré : « Blancs ».
			if word.to_lower().ends_with("s"):
				return word.substr(0, n - 1)
			return word + ("S" if word == word.to_upper() else "s")
		3: # Deux lettres inversées : « Balnc ».
			var i := rng.randi_range(1, n - 2)
			var pair := word.substr(i, 2)
			if word[i] == word[i + 1] or pair != pair.to_lower() or pair.to_lower() == pair.to_upper() or not _is_letter(word[i]) or not _is_letter(word[i + 1]):
				return ""
			return word.substr(0, i) + word[i + 1] + word[i] + word.substr(i + 2)
		4: # Lettre qui se ressemble : « Dlanc ».
			var indices: Array[int] = []
			for i in n:
				if LOOKALIKES.has(word[i].to_lower()):
					indices.append(i)
			if indices.is_empty():
				return ""
			var i: int = indices[rng.randi() % indices.size()]
			return _replace_at(word, i, LOOKALIKES[word[i].to_lower()])
		_: # Lettre oubliée : « Blnc ».
			var i := rng.randi_range(1, n - 1)
			return word.substr(0, i) + word.substr(i + 1) if _is_letter(word[i]) else ""


## Remplace le caractère [param i] en conservant sa casse.
static func _replace_at(word: String, i: int, lower_char: String) -> String:
	var upper := word[i] != word[i].to_lower()
	return word.substr(0, i) + (lower_char.to_upper() if upper else lower_char) + word.substr(i + 1)


static func _is_letter(character: String) -> bool:
	return character.to_lower() != character.to_upper()
