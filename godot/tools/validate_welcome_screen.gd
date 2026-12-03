extends SceneTree

const Recent = preload("res://src/recent_projects.gd")
const Scratch = preload("res://src/scenario_view_scratch.gd")

# Stands in for a decoded scenario so the shell's view presentation is checked
# without a Classic folder: the example session, announced as a view.
class ViewBridge extends ProvidenceNativeBridge:
	func begin_scenario_view(directory: String) -> Dictionary:
		var prepared := _prepare_auxiliary_start("serve-demo")
		prepared["view"] = {"directory": directory, "scratch": ""}
		return _begin_connection(prepared, _connect_prepared.bind(_adapter_path(), prepared.arguments))

var _failed := false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	OS.set_environment("PROVIDENCE_PROJECT_PATH", "")
	var base := OS.get_user_data_dir().path_join("welcome-check-%d" % Time.get_ticks_usec())
	DirAccess.make_dir_recursive_absolute(base.path_join("empty"))
	_check_recent_list(base)
	_check_scratch_confinement(base)
	root.size = Vector2i(1600, 900)
	var shell: Control = load("res://src/editor_shell.tscn").instantiate()
	root.add_child(shell)
	if not shell.startup_presentable: await shell.startup_completed
	await process_frame
	var welcome: Control = shell.get_node("%WelcomeScreen")
	_check_first_launch(shell, welcome)
	await _check_projects(shell, welcome, base)
	await _check_view_refusals(shell, welcome, base)
	await _check_view_presentation(shell, welcome, base)
	var scenario := OS.get_environment("PROVIDENCE_VIEW_SCENARIO").strip_edges()
	if not scenario.is_empty(): await _check_real_scenario(shell, welcome, scenario)
	shell.queue_free()
	await process_frame
	if not _failed: print("PROVIDENCE_WELCOME_SCREEN_OK four-choices recent-projects view-read-only%s" % (" real-scenario" if not scenario.is_empty() else ""))
	quit(1 if _failed else 0)


func _check_recent_list(base: String) -> void:
	var recent := Recent.new(base.path_join("recent.cfg"))
	_check(recent.entries().is_empty(), "A new settings file must list no recent projects")
	for index in Recent.LIMIT + 3: recent.record(base.path_join("project-%d" % index))
	var entries := recent.entries()
	_check(entries.size() == Recent.LIMIT, "The recent list must stay bounded")
	_check(entries[0].name == "project-%d" % (Recent.LIMIT + 2), "The newest project must be listed first")
	_check(not entries[0].available, "A folder without a project file must be marked unavailable")
	recent.record(base.path_join("project-5") + "/")
	entries = recent.entries()
	_check(entries[0].name == "project-5" and entries.size() == Recent.LIMIT, "Reopening must move a project to the top without duplicating it")
	recent.forget(base.path_join("project-5"))
	_check(recent.entries().all(func(entry): return entry.name != "project-5"), "Forget must remove the project")
	var settings := ConfigFile.new()
	settings.load(base.path_join("recent.cfg"))
	settings.set_value("reference_libraries", "kept", "yes")
	settings.save(base.path_join("recent.cfg"))
	recent.clear()
	settings = ConfigFile.new()
	settings.load(base.path_join("recent.cfg"))
	_check(recent.entries().is_empty() and settings.get_value("reference_libraries", "kept", "") == "yes", "Clearing recents must keep other preferences")


func _check_scratch_confinement(base: String) -> void:
	var outside := base.path_join("0123456789abcdef0123456789abcdef")
	DirAccess.make_dir_recursive_absolute(outside)
	Scratch.release({"scratch": outside})
	Scratch.release({"scratch": base})
	_check(DirAccess.dir_exists_absolute(outside), "Scratch cleanup must never delete outside its own root")
	var refused: Dictionary = Scratch.prepare(base.path_join("missing"), {"arguments": PackedStringArray(["serve-scenario-view"])}, "")
	_check(not refused.get("ok", false), "A missing folder must not start a view")


func _check_first_launch(shell: Control, welcome: Control) -> void:
	_check(welcome.visible and not shell._session_view.connected, "The welcome screen must show while no project is open")
	_check(welcome.get_global_rect().is_equal_approx(shell._primary_workspace.get_global_rect()), "The welcome screen must cover the workspace: %s versus %s" % [welcome.get_global_rect(), shell._primary_workspace.get_global_rect()])
	var titles := ["ViewScenario", "NewProject", "OpenProject", "OpenRecent"].map(func(button: String): return (welcome.get_node("%" + button) as Button).text)
	_check(titles == ["View Scenario", "New Project", "Open Project", "Open Recent"], "The four choices changed: %s" % [titles])
	_check(welcome.get_node("%OpenRecent").disabled, "Open Recent must be unavailable before any project was opened")
	welcome.get_node("%NewProject").pressed.emit()
	_check(shell._new_project_dialog.visible, "New Project must open the new project dialog")
	shell._new_project_dialog.hide()


func _check_projects(shell: Control, welcome: Control, base: String) -> void:
	var project := base.path_join("one")
	await shell._project_session.create_project("welcome-one", project)
	await _idle(shell)
	if not _check(shell._session_view.connected and shell._bridge.is_project_backed(), "The new project did not open: " + shell._status.text): return
	_check(not welcome.visible, "The welcome screen must leave once a project is open")
	shell._close_project()
	await process_frame
	var recent: Array[Dictionary] = welcome.recent_projects()
	_check(welcome.visible and recent.size() == 1 and recent[0].name == "one" and recent[0].available, "A created project must be listed as recent: %s" % [recent])
	_check(not welcome.get_node("%OpenRecent").disabled, "Open Recent must be available once a project is listed")
	welcome.get_node("%RecentMenu").id_pressed.emit(0)
	await _idle(shell)
	_check(shell._session_view.connected and shell._session_view.project_id == "welcome-one" and not welcome.visible, "Open Recent must reopen the project: " + shell._status.text)
	_check(shell._bridge.viewed_scenario().is_empty() and not shell._command_bar.get_node("Save").disabled, "A project must stay editable")
	shell._close_project()
	await process_frame


func _check_view_refusals(shell: Control, welcome: Control, base: String) -> void:
	await shell._project_session.view_scenario(base.path_join("one"))
	await _idle(shell)
	_check(welcome.visible and "Use Open Project" in shell._status.text, "A project folder must be refused for viewing: " + shell._status.text)
	await shell._project_session.view_scenario(base.path_join("empty"))
	await _idle(shell)
	_check(welcome.visible and not shell._session_view.connected, "A folder that is not a scenario must not open: " + shell._status.text)
	_check(DirAccess.get_files_at(base.path_join("empty")).is_empty() and DirAccess.get_directories_at(base.path_join("empty")).is_empty(), "Viewing must write nothing into the chosen folder")
	_check(_scratch_stores().is_empty(), "A refused view must leave no scratch store: %s" % [_scratch_stores()])


func _check_view_presentation(shell: Control, welcome: Control, base: String) -> void:
	shell._bridge.stop()
	shell._bridge = ViewBridge.new()
	await shell._project_session.view_scenario(base.path_join("empty"))
	await _idle(shell)
	if not _check(shell._session_view.connected and not welcome.visible, "The view did not open: " + shell._status.text): return
	var bar: Control = shell._command_bar
	_check((bar.get_node("ProvidenceBrand/ProjectName") as Label).text == "Viewing — empty · read-only", "The command bar must name the viewed scenario")
	_check(bar.get_node("Save").disabled and bar.get_node("Compile").disabled and bar.commit_button.disabled, "Save, Publish and Apply must be unavailable while viewing")
	for command in [&"file.save", &"file.save-as", &"file.import-scenario", &"file.compile-targets"]:
		_check(not shell._application_menu.is_command_enabled(command), "%s must be unavailable while viewing" % command)
	_check(shell._application_menu.is_command_enabled(&"file.close-project"), "A view must be closable")
	_check(welcome.recent_projects().size() == 1, "A viewed scenario is not a recent project")
	shell._close_project()
	await process_frame
	_check(welcome.visible and welcome.recent_projects().size() == 1, "Closing a view must return to the welcome screen")
	shell._bridge = ProvidenceNativeBridge.new()


func _check_real_scenario(shell: Control, welcome: Control, scenario: String) -> void:
	var before := _listing(scenario)
	await shell._project_session.view_scenario(scenario)
	await _idle(shell)
	if not _check(shell._session_view.connected and not welcome.visible, "The scenario did not open for viewing: " + shell._status.text): return
	_check(_scratch_stores().size() == 1, "An open view owns exactly one scratch store")
	var described: Dictionary = await shell._operations.run_workflow(shell._bridge, "Describe", func(operation): return await operation.request("session.describe"))
	_check(described.get("ok", false) and described.result.get("readOnly", false) and int(described.result.counts.maps) > 0, "The view must be a read-only session with maps: %s" % [described])
	var edit: Dictionary = await shell._operations.run_workflow(shell._bridge, "Edit", func(operation):
		return await operation.request("message.create", {"expectedRevision": shell._session_view.revision, "text": "Not allowed"}))
	_check(not edit.get("ok", false) and str(edit.get("error", "")).begins_with("read-only:"), "An edit must be refused: %s" % [edit])
	var save: Dictionary = await shell._operations.run_workflow(shell._bridge, "Save", func(operation): return await operation.request("project.save"))
	_check(not save.get("ok", false) and str(save.get("error", "")).begins_with("read-only:"), "Save must be refused: %s" % [save])
	await shell._navigation.select_route("maps.land")
	await _idle(shell)
	_check(not shell._maps.document.maps.is_empty(), "The viewed scenario's maps must be browsable")
	shell._close_project()
	await process_frame
	_check(welcome.visible and _scratch_stores().is_empty(), "Closing the view must remove its scratch store: %s" % [_scratch_stores()])
	_check(_listing(scenario) == before, "Viewing must leave the scenario folder untouched")


func _listing(directory: String) -> Dictionary:
	var listing := {}
	for file in DirAccess.get_files_at(directory):
		listing[file] = [FileAccess.get_modified_time(directory.path_join(file)), FileAccess.get_size(directory.path_join(file))]
	for folder in DirAccess.get_directories_at(directory): listing[folder + "/"] = true
	return listing


func _scratch_stores() -> PackedStringArray:
	return DirAccess.get_directories_at(ProjectSettings.globalize_path(Scratch.ROOT))


func _idle(shell: Control) -> void:
	await process_frame
	while shell._operations.busy: await process_frame
	await process_frame


func _check(condition: bool, message: String) -> bool:
	if not condition:
		_failed = true
		push_error(message)
	return condition
