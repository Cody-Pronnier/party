class_name ScoreboardEntry
extends PanelContainer
## Entrée du tableau des scores : avatar, pseudo et une pastille par victoire à obtenir.

const PIP_SIZE := Vector2(18, 18)

var _avatar: PlayerAvatar
var _name_label: Label
var _pips: HBoxContainer


func _init() -> void:
	theme_type_variation = &"CardPanel"
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 12)
	add_child(row)
	_avatar = PlayerAvatar.new(44.0)
	row.add_child(_avatar)
	var texts := VBoxContainer.new()
	texts.add_theme_constant_override(&"separation", 4)
	row.add_child(texts)
	_name_label = Label.new()
	_name_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_name_label.add_theme_font_size_override(&"font_size", 22)
	texts.add_child(_name_label)
	_pips = HBoxContainer.new()
	_pips.add_theme_constant_override(&"separation", 6)
	texts.add_child(_pips)


func set_score(info: PlayerInfo, wins: int, wins_to_win: int) -> void:
	_avatar.set_player(info)
	_name_label.text = info.display_name
	for child in _pips.get_children():
		child.queue_free()
	for i in wins_to_win:
		var pip := ColorRect.new()
		pip.custom_minimum_size = PIP_SIZE
		pip.color = info.color if i < wins else Color(1, 1, 1, 0.15)
		_pips.add_child(pip)
