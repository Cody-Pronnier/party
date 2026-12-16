class_name MatchAwards
extends RefCounted
## Distinctions humoristiques de fin de partie, calculées à partir de l'historique des manches
## ([member MatchManager.round_history]) et des réactions envoyées. Calcul identique sur tous
## les pairs (mêmes données reçues du serveur).

const MAX_AWARDS: int = 4


## Retourne une liste de { "peer_id", "title", "text" } (textes déjà traduits).
static func compute(ranking: Array[PlayerInfo], history: Array[Dictionary], reactions: Dictionary[int, int]) -> Array[Dictionary]:
	var awards: Array[Dictionary] = []
	var present := func(peer_id: int) -> bool: return Network.players.has(peer_id)

	# Premier sang : vainqueur de la première manche.
	if not history.is_empty() and present.call(history[0].winner):
		awards.append(_award(history[0].winner, &"AWARD_FIRST_TITLE", TranslationServer.translate(&"AWARD_FIRST_TEXT")))

	# Inarrêtable : plus longue série de manches gagnées d'affilée (au moins 2).
	var best_streak := 1
	var streak_holder := 0
	var streak := 0
	var previous := Minigame.DRAW
	for entry in history:
		var winner: int = entry.winner
		streak = streak + 1 if winner == previous and winner != Minigame.DRAW else 1
		previous = winner
		if winner != Minigame.DRAW and streak > best_streak:
			best_streak = streak
			streak_holder = winner
	if best_streak >= 2 and present.call(streak_holder):
		awards.append(_award(streak_holder, &"AWARD_STREAK_TITLE", TranslationServer.translate(&"AWARD_STREAK_TEXT") % best_streak))

	# Spécialiste : a gagné plusieurs fois le même mini-jeu.
	var per_game: Dictionary[String, int] = {}
	for entry in history:
		if entry.winner != Minigame.DRAW:
			var key := "%d|%s" % [entry.winner, entry.minigame]
			per_game[key] = per_game.get(key, 0) + 1
	var best_key := ""
	for key in per_game:
		if per_game[key] >= 2 and (best_key.is_empty() or per_game[key] > per_game[best_key]):
			best_key = key
	if not best_key.is_empty():
		var parts := best_key.split("|")
		var definition := MatchManager.catalog.get_definition(StringName(parts[1]))
		if present.call(int(parts[0])) and definition:
			awards.append(_award(int(parts[0]), &"AWARD_SPECIALIST_TITLE",
				TranslationServer.translate(&"AWARD_SPECIALIST_TEXT") % [per_game[best_key], TranslationServer.translate(definition.title_key)]))

	# Moulin à paroles : le plus de réactions envoyées (au moins 3).
	var chatty := 0
	for peer_id in reactions:
		if present.call(peer_id) and reactions[peer_id] >= 3 and (chatty == 0 or reactions[peer_id] > reactions[chatty]):
			chatty = peer_id
	if chatty != 0:
		awards.append(_award(chatty, &"AWARD_CHATTY_TITLE", TranslationServer.translate(&"AWARD_CHATTY_TEXT") % reactions[chatty]))

	# Touriste : n'a gagné aucune manche (le dernier du classement).
	for i in range(ranking.size() - 1, 0, -1):
		if MatchManager.scores.get(ranking[i].peer_id, 0) == 0:
			awards.append(_award(ranking[i].peer_id, &"AWARD_TOURIST_TITLE", TranslationServer.translate(&"AWARD_TOURIST_TEXT")))
			break

	# Éternel second : deuxième du classement, s'il a marqué.
	if awards.size() < MAX_AWARDS and ranking.size() >= 2 and MatchManager.scores.get(ranking[1].peer_id, 0) > 0:
		awards.append(_award(ranking[1].peer_id, &"AWARD_SECOND_TITLE", TranslationServer.translate(&"AWARD_SECOND_TEXT")))

	return awards.slice(0, MAX_AWARDS)


static func _award(peer_id: int, title_key: StringName, text: String) -> Dictionary:
	return { "peer_id": peer_id, "title": TranslationServer.translate(title_key), "text": text }
