## The first thing an author sees with no project open: four ways to begin.
## This view only asks; the project entry controller owns what each choice does.
extends PanelContainer

signal view_scenario_requested
signal new_project_requested
signal open_project_requested
signal recent_project_requested(project_path: String)
signal recent_projects_clear_requested

const CLEAR_ID := 1000

@onready var _recent_button: Button = %OpenRecent
@onready var _recent_menu: PopupMenu = %RecentMenu
var _recent: Array[Dictionary] = []


func _ready() -> void:
	%ViewScenario.pressed.connect(view_scenario_requested.emit)
	%NewProject.pressed.connect(new_project_requested.emit)
	%OpenProject.pressed.connect(open_project_requested.emit)
	_recent_button.pressed.connect(_show_recent)
	_recent_menu.id_pressed.connect(_recent_chosen)
	set_recent_projects([])


## Entries are {path, name, available}, newest first.
func set_recent_projects(entries: Array[Dictionary]) -> void:
	_recent = entries
	_recent_menu.clear()
	for index in entries.size():
		var entry := entries[index]
		var available: bool = entry.available
		_recent_menu.add_item("%s   %s" % [entry.name, entry.path] if available else "%s   %s (not found)" % [entry.name, entry.path], index)
		_recent_menu.set_item_disabled(index, not available)
	if not entries.is_empty():
		_recent_menu.add_separator()
		_recent_menu.add_item("Clear Recent Projects", CLEAR_ID)
	_recent_button.disabled = entries.is_empty()
	_recent_button.tooltip_text = "Projects you open or create are listed here." if entries.is_empty() else ""


func recent_projects() -> Array[Dictionary]:
	return _recent


func _show_recent() -> void:
	var origin := _recent_button.get_screen_position() + Vector2(0, _recent_button.size.y)
	_recent_menu.popup(Rect2i(Vector2i(origin), Vector2i(int(_recent_button.size.x), 0)))


func _recent_chosen(id: int) -> void:
	if id == CLEAR_ID: recent_projects_clear_requested.emit()
	elif id >= 0 and id < _recent.size(): recent_project_requested.emit(str(_recent[id].path))
