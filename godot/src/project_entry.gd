## Owns how an author gets into a project: the welcome screen shown while nothing
## is open, the folder pickers, and the recent-project list. The session
## controller still owns opening; this only gathers the author's choice.
extends RefCounted

var _welcome: Control
var _area: Control
var _session: RefCounted
var _context: Callable
var _open_dialog: FileDialog
var _save_as_dialog: FileDialog
var _view_dialog: FileDialog
var _recent: RefCounted


func initialize(shell: Control, area: Control, session: RefCounted, read_context: Callable, new_project: Callable, recent: RefCounted = null) -> void:
	_area = area
	_session = session
	_context = read_context
	_recent = recent if recent != null else preload("res://src/recent_projects.gd").new()
	_welcome = shell.get_node("%WelcomeScreen")
	_open_dialog = shell.get_node("OpenProjectDialog")
	_save_as_dialog = shell.get_node("SaveAsProjectDialog")
	_view_dialog = shell.get_node("ViewScenarioDialog")
	_open_dialog.dir_selected.connect(session.open_project)
	_save_as_dialog.file_selected.connect(session.save_as)
	_view_dialog.dir_selected.connect(session.view_scenario)
	session.project_opened.connect(_remember)
	_welcome.new_project_requested.connect(new_project)
	_welcome.open_project_requested.connect(show_open_project)
	_welcome.view_scenario_requested.connect(show_view_scenario)
	_welcome.recent_project_requested.connect(session.open_project)
	_welcome.recent_projects_clear_requested.connect(func():
		_recent.clear()
		_welcome.set_recent_projects(_recent.entries()))
	area.resized.connect(_fit)
	area.item_rect_changed.connect(_fit)


## The welcome screen covers the workspace exactly while no session is open.
func present(session_open: bool) -> void:
	_welcome.visible = not session_open
	if session_open: return
	_welcome.set_recent_projects(_recent.entries())
	_fit()


func show_open_project() -> void:
	_start_in_documents(_open_dialog)
	_open_dialog.popup_centered_ratio(0.72)


func show_view_scenario() -> void:
	if _view_dialog.current_dir.is_empty(): _start_in_documents(_view_dialog)
	_view_dialog.popup_centered_ratio(0.72)


func show_save_as() -> void:
	var current_path: String = _session.bridge.current_project_path()
	if not current_path.is_empty():
		_save_as_dialog.current_dir = current_path.get_base_dir()
		_save_as_dialog.current_file = "%s-copy" % str(_context.call().get("projectId", ""))
	_save_as_dialog.popup_centered_ratio(0.72)


func _remember(project_path: String) -> void:
	_recent.record(project_path)


func _fit() -> void:
	if not _welcome.visible: return
	var parent := _welcome.get_parent() as Control
	_welcome.position = _area.global_position - parent.global_position
	_welcome.size = _area.size


static func _start_in_documents(dialog: FileDialog) -> void:
	var documents := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	if not documents.is_empty(): dialog.current_dir = documents
