extends RefCounted

signal status_changed(message: String)

const StepText = preload("res://src/history_step_text.gd")

var _history
var _session
var _operations: ProvidenceEditorOperation
var _tabs: TabContainer
var _documents
var _changes
var _presentation
var _read_bridge: Callable
var confirmation: ConfirmationDialog


func dispose() -> void:
	if is_instance_valid(confirmation): confirmation.queue_free()
	if _history != null: _history.refresh_visible = Callable()
	_read_bridge = Callable()
	_history = null


func initialize(history, session, operations: ProvidenceEditorOperation, tabs: TabContainer, documents, changes, presentation, read_bridge: Callable) -> void:
	_history = history
	_session = session
	_operations = operations
	_tabs = tabs
	_documents = documents
	_changes = changes
	_presentation = presentation
	_read_bridge = read_bridge
	history.operations = operations
	history.refresh_visible = refresh_visible
	history.projection_applied.connect(func(projection: Dictionary): session.apply(projection, false))
	confirmation = preload("res://src/history_confirmation_dialog.gd").new()
	tabs.add_child.call_deferred(confirmation, false, Node.INTERNAL_MODE_BACK)


func execute(direction: String) -> Dictionary:
	var revision: int = _session.revision
	var response: Dictionary = await _history.execute(_read_bridge.call(), revision, direction)
	var step := StepText.confirmation_step(response)
	if not step.is_empty():
		if not await confirmation.ask(direction, step):
			status_changed.emit("%s canceled · '%s' was kept" % [direction.capitalize(), str(step.get("label", ""))])
			return {"ok": false, "cancelled": true}
		# The original revision makes a step that changed while asking a conflict.
		response = await _history.execute(_read_bridge.call(), revision, direction, true)
	if response.get("busy", false): return response
	if _history.requires_reopen: _session.connected = false
	if not response.get("ok", false):
		status_changed.emit(str(response.get("error", "History could not be applied.")))
	elif response.has("viewRefreshError"):
		status_changed.emit("%s applied, but the view could not refresh. %s" % [direction.capitalize(), response.viewRefreshError])
	else:
		var document := _tabs.get_current_tab_control()
		var asset_catalog: bool = document.get_meta("owns_asset_workspace", false) and document.uses_async_catalog()
		if not asset_catalog and _documents.controller(_documents.identity_for_tab(_tabs.current_tab)) == null:
			await _presentation.refresh_current()
			if document.get_meta("owns_asset_workspace", false): document.refresh_after_history(_read_bridge.call())
		status_changed.emit(StepText.applied(direction, response.get("result", {}).get("historyStep"), _session.revision))
	return response


func refresh_visible(projection: Dictionary) -> Dictionary:
	var document := _tabs.get_current_tab_control()
	if document.get_meta("owns_asset_workspace", false) and document.uses_async_catalog():
		return await document.refresh_after_history(_read_bridge.call(), _operations)
	var route: String = _documents.identity_for_tab(_tabs.current_tab)
	var controller = _documents.controller(route)
	if controller != null: return await controller.activate(_changes, _operations, projection)
	return {"ok": true}


func refresh_external(summary: Dictionary, operation: ProvidenceEditorOperation) -> Dictionary:
	assert(operation == _operations)
	var projection := {"revision": summary.revision, "changedEntities": [summary.projectId], "truncated": true,
		"canUndo": summary.get("canUndo", false), "canRedo": summary.get("canRedo", false),
		"undoStep": summary.get("undoStep"), "redoStep": summary.get("redoStep")}
	_session.apply(projection, false)
	var response := await refresh_visible(projection)
	if response.get("ok", false): status_changed.emit("Connected client changed this project · revision %d" % summary.revision)
	return response
