extends Node
## Autoload « Achievements » : succès Steam du joueur local.
##
## Chaque pair détecte SES succès à partir d'événements déjà diffusés à tous (fin de manche,
## RPC des mini-jeux…) : aucun échange réseau supplémentaire. Les succès et compteurs sont
## aussi gardés dans [constant SAVE_PATH], ce qui permet de rattraper Steam plus tard (succès
## gagné hors ligne) et d'afficher une notification en jeu quand Steam n'est pas lancé.
##
## Les noms d'API ci-dessous doivent exister à l'identique dans Steamworks
## (App Admin → Stats & Achievements), avec le nom/la description de [constant LIST].

signal unlocked(id: StringName)

const SAVE_PATH: String = "user://achievements.cfg"

const FIRST_WIN: StringName = &"ACH_FIRST_WIN"
const CHAMPION: StringName = &"ACH_CHAMPION"
const PARTY_ANIMAL: StringName = &"ACH_PARTY_ANIMAL"
const TOURIST: StringName = &"ACH_TOURIST"
const POLTERGEIST: StringName = &"ACH_POLTERGEIST"
const GOLF_SNIPER: StringName = &"ACH_GOLF_SNIPER"
const JOUST_UNTOUCHED: StringName = &"ACH_JOUST_UNTOUCHED"
const BOMBER: StringName = &"ACH_BOMBER"
const TIDE_CLIMBER: StringName = &"ACH_TIDE_CLIMBER"
const QUIZ_BRAIN: StringName = &"ACH_QUIZ_BRAIN"
const CONFETTI: StringName = &"ACH_CONFETTI"

## Ordre d'affichage. Nom et description traduits : <ID>_NAME / <ID>_DESC.
const LIST: Array[StringName] = [FIRST_WIN, CHAMPION, PARTY_ANIMAL, TOURIST, POLTERGEIST,
		GOLF_SNIPER, JOUST_UNTOUCHED, BOMBER, TIDE_CLIMBER, QUIZ_BRAIN, CONFETTI]
## Succès cachés (à cocher « caché » dans Steamworks) : la garde-robe ne dévoile pas comment les obtenir.
const SECRET: Array[StringName] = [CONFETTI]

const PARTY_ANIMAL_ROUNDS: int = 50
const POLTERGEIST_BLASTS: int = 25
const GOLF_SNIPER_EJECTS: int = 3
const BOMBER_KILLS: int = 3
const TIDE_CLIMBER_HEIGHT: float = 40.0
const QUIZ_BRAIN_ANSWERS: int = 5
const CONFETTI_BURSTS: int = 100

var _save := ConfigFile.new()
## Compteurs de la manche en cours (remis à zéro à chaque mini-jeu).
var _round: Dictionary[StringName, int] = {}
var _round_minigame: StringName = &""
var _toast_layer: CanvasLayer
var _toast_queue: Array[StringName] = []
var _toast_busy: bool = false


func _ready() -> void:
	_save.load(SAVE_PATH)
	MatchManager.minigame_began.connect(_on_minigame_began)
	MatchManager.round_finished.connect(_on_round_finished)
	MatchManager.match_ended.connect(_on_match_ended)
	_sync_to_steam()


func is_unlocked(id: StringName) -> bool:
	return _save.get_value("unlocked", String(id), false)


## Le joueur local possède-t-il ce cosmétique (offert, ou succès obtenu) ?
func owns(kind: Cosmetics.Kind, index: int) -> bool:
	var achievement := Cosmetics.unlock_of(kind, index)
	return achievement == &"" or is_unlocked(achievement)


## Objet [param index] s'il est possédé, sinon 0 (rien / monture de base).
func owned_or_default(kind: Cosmetics.Kind, index: int) -> int:
	index = Cosmetics.clamp_index(kind, index)
	return index if owns(kind, index) else 0


## Débloque [param id] pour le joueur local (sans effet s'il l'est déjà).
func unlock(id: StringName) -> void:
	if is_unlocked(id):
		return
	_save.set_value("unlocked", String(id), true)
	_save.save(SAVE_PATH)
	if SteamService.is_available:
		Steam.setAchievement(String(id))
		Steam.storeStats()
	else:
		_queue_toast(id)
	unlocked.emit(id)


## Ajoute [param amount] au compteur permanent [param stat] ; débloque [param id] au seuil.
func add_progress(stat: String, amount: int, goal: int, id: StringName) -> void:
	var value: int = _save.get_value("stats", stat, 0) + amount
	_save.set_value("stats", stat, value)
	_save.save(SAVE_PATH)
	if value >= goal:
		unlock(id)
	elif SteamService.is_available and not is_unlocked(id) and value % maxi(goal / 5, 1) == 0:
		Steam.indicateAchievementProgress(String(id), value, goal)


## Ajoute 1 au compteur de la manche [param key] et renvoie la nouvelle valeur.
func bump_round(key: StringName) -> int:
	_round[key] = _round.get(key, 0) + 1
	return _round[key]


func round_count(key: StringName) -> int:
	return _round.get(key, 0)


# --- Événements « génériques » -----------------------------------------------------------

func _on_minigame_began() -> void:
	_round.clear()
	var definition: MinigameDefinition = MatchManager.current_definition
	_round_minigame = definition.id if definition else &""
	if _round_minigame == &"":
		return
	add_progress("rounds_played", 1, PARTY_ANIMAL_ROUNDS, PARTY_ANIMAL)
	_save.set_value("played", String(_round_minigame), true)
	_save.save(SAVE_PATH)
	var catalog: MinigameCatalog = MatchManager.catalog
	if catalog == null:
		return
	for each in catalog.minigames:
		if not _save.get_value("played", String(each.id), false):
			return
	unlock(TOURIST)


func _on_round_finished(winner_peer_id: int) -> void:
	if winner_peer_id != Network.local_peer_id():
		return
	unlock(FIRST_WIN)
	if _round_minigame == &"sumo_joust" and round_count(&"joust_hit") == 0:
		unlock(JOUST_UNTOUCHED)


func _on_match_ended(winner_peer_id: int) -> void:
	if winner_peer_id == Network.local_peer_id():
		unlock(CHAMPION)


# --- Steam -------------------------------------------------------------------------------

## Reporte sur Steam les succès gagnés pendant que Steam n'était pas disponible.
func _sync_to_steam() -> void:
	if not SteamService.is_available or not _save.has_section("unlocked"):
		return
	var changed := false
	for key in _save.get_section_keys("unlocked"):
		var state: Dictionary = Steam.getAchievement(key)
		if state.get("ret", false) and not state.get("achieved", false):
			Steam.setAchievement(key)
			changed = true
	if changed:
		Steam.storeStats()


# --- Notification en jeu (sans Steam : l'overlay Steam affiche la sienne) -----------------

func _queue_toast(id: StringName) -> void:
	_toast_queue.append(id)
	if not _toast_busy:
		_show_next_toast()


func _show_next_toast() -> void:
	if _toast_queue.is_empty():
		_toast_busy = false
		return
	_toast_busy = true
	var id: StringName = _toast_queue.pop_front()
	if _toast_layer == null:
		_toast_layer = CanvasLayer.new()
		_toast_layer.layer = 90
		add_child(_toast_layer)
	var panel := PanelContainer.new()
	panel.theme_type_variation = &"CardPanel"
	panel.custom_minimum_size = Vector2(440, 0)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 16)
	panel.add_child(row)
	var badge := Label.new()
	badge.text = "★"
	badge.add_theme_font_size_override(&"font_size", 46)
	badge.add_theme_color_override(&"font_color", Color(1.0, 0.82, 0.3))
	badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(badge)
	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(texts)
	var header := Label.new()
	header.text = "ACH_UNLOCKED"
	header.add_theme_font_size_override(&"font_size", 16)
	header.add_theme_color_override(&"font_color", Color(1.0, 0.82, 0.3))
	texts.add_child(header)
	var title := Label.new()
	title.text = String(id) + "_NAME"
	title.theme_type_variation = &"HeaderSmall"
	texts.add_child(title)
	var description := Label.new()
	description.text = String(id) + "_DESC"
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.custom_minimum_size = Vector2(340, 0)
	description.add_theme_font_size_override(&"font_size", 16)
	description.modulate = Color(1.0, 1.0, 1.0, 0.8)
	texts.add_child(description)
	var rewards := Cosmetics.rewards_of(id)
	if not rewards.is_empty():
		var names: PackedStringArray = []
		for reward in rewards:
			names.append(tr(Cosmetics.name_key(reward[0], reward[1])))
		var gift := Label.new()
		gift.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		gift.text = tr(&"ACH_REWARD") % ", ".join(names)
		gift.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		gift.custom_minimum_size = Vector2(340, 0)
		gift.add_theme_font_size_override(&"font_size", 16)
		gift.add_theme_color_override(&"font_color", Color("#7dff9a"))
		texts.add_child(gift)
	_toast_layer.add_child(panel)
	# En haut à droite, glisse depuis le bord.
	panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	panel.reset_size()
	var shown_x := -panel.size.x - 24.0
	panel.position = Vector2(get_viewport().get_visible_rect().size.x + 20.0, 96.0)
	var tween := panel.create_tween()
	tween.tween_property(panel, ^"position:x", get_viewport().get_visible_rect().size.x + shown_x, 0.35) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_interval(3.2)
	tween.tween_property(panel, ^"modulate:a", 0.0, 0.4)
	tween.tween_callback(panel.queue_free)
	tween.tween_callback(_show_next_toast)
