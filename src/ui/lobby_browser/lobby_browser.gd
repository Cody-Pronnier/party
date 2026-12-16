class_name LobbyBrowser
extends MenuPanel
## Recherche de lobbies Steam publics, avec filtre par nom.

signal join_requested(lobby_id: int)

var _listings: Array[LobbyListing] = []

@onready var _search_edit: LineEdit = %SearchEdit
@onready var _refresh_button: Button = %RefreshButton
@onready var _hide_full: CheckButton = %HideFullCheck
@onready var _list: VBoxContainer = %LobbyList
@onready var _status: Label = %StatusLabel
@onready var _back_button: Button = %BackButton


func _ready() -> void:
	LobbyService.lobby_list_received.connect(_on_lobby_list_received)
	_refresh_button.pressed.connect(refresh)
	_back_button.pressed.connect(close)
	_search_edit.text_changed.connect(func(_t: String) -> void: _rebuild())
	_hide_full.toggled.connect(func(_on: bool) -> void: _rebuild())


func _on_open() -> void:
	refresh()


func refresh() -> void:
	_listings.clear()
	_rebuild()
	_status.text = "BROWSER_SEARCHING"
	_status.show()
	_refresh_button.disabled = true
	LobbyService.request_lobby_list()


func _on_lobby_list_received(lobbies: Array[LobbyListing]) -> void:
	_refresh_button.disabled = false
	_listings = lobbies
	_rebuild()


func _rebuild() -> void:
	for child in _list.get_children():
		child.queue_free()
	var filter := _search_edit.text.strip_edges().to_lower()
	var shown := 0
	for listing in _listings:
		if not filter.is_empty() and not listing.lobby_name.to_lower().contains(filter) \
				and not listing.host_name.to_lower().contains(filter):
			continue
		if _hide_full.button_pressed and not listing.is_joinable:
			continue
		var row := LobbyRow.new(listing)
		row.join_pressed.connect(_on_join_pressed)
		_list.add_child(row)
		shown += 1
	_status.visible = shown == 0
	if shown == 0 and not _refresh_button.disabled:
		_status.text = "BROWSER_EMPTY"


func _on_join_pressed(lobby_id: int) -> void:
	close()
	join_requested.emit(lobby_id)
