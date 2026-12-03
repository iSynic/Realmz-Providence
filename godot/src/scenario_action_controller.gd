class_name ProvidenceScenarioActionController
extends RefCounted
## Bounded expected-revision controller for the Scenario Actions workbench.
## Routes every read and mutation through `providence-native-adapter`.

signal projection_applied(projection: Dictionary)
signal authoring_target_changed(target: String)
signal failed(message: String)
signal summaries_changed(summaries: Array)

const ScenarioActionView = preload("res://src/scenario_action_editor.gd")

var _view: ScenarioActionView
var _bridge: RefCounted
var _operations: ProvidenceEditorOperation
var _read_context: Callable
var _accept_response: Callable
var _accept_draft_response: Callable
var _session_generation := 0
var _catalog_loaded := false
var _selected_id := ""
var _authoring_target := "classic-compatible"
var _summaries: Array = []


func initialize(
	view: ScenarioActionView,
	operations: ProvidenceEditorOperation,
	read_context: Callable,
	accept_response: Callable,
	accept_draft_response: Callable,
) -> void:
	_view = view
	_operations = operations
	_read_context = read_context
	_accept_response = accept_response
	_accept_draft_response = accept_draft_response
	_view.target_switch_requested.connect(_on_target_switch)
	_view.action_open_requested.connect(_on_open_action)
	_view.action_create_requested.connect(_on_apply_outline)
	_view.action_apply_outline_requested.connect(_on_apply_outline)
	_view.action_apply_code_requested.connect(_on_apply_code)
	_view.action_delete_requested.connect(_on_delete_action)
	_view.state_variable_upsert_requested.connect(_on_upsert_variable)
	_view.state_variable_delete_requested.connect(_on_delete_variable)


func attach_session(bridge: RefCounted) -> void:
	_session_generation += 1
	_bridge = bridge
	_catalog_loaded = false
	_selected_id = ""


func teardown() -> void:
	_session_generation += 1
	_catalog_loaded = false
	_selected_id = ""
	_summaries.clear()
	if _view != null:
		_view.clear_document()
		_view.set_summaries([])
		_view.set_state_variables([])


func dispose() -> void:
	teardown()
	if _view != null:
		for pair in [
			[_view.target_switch_requested, _on_target_switch],
			[_view.action_open_requested, _on_open_action],
			[_view.action_create_requested, _on_apply_outline],
			[_view.action_apply_outline_requested, _on_apply_outline],
			[_view.action_apply_code_requested, _on_apply_code],
			[_view.action_delete_requested, _on_delete_action],
			[_view.state_variable_upsert_requested, _on_upsert_variable],
			[_view.state_variable_delete_requested, _on_delete_variable],
		]:
			var sig: Signal = pair[0]
			var cb: Callable = pair[1]
			if sig.is_connected(cb): sig.disconnect(cb)
	for sig in [projection_applied, authoring_target_changed, failed, summaries_changed]:
		for conn in sig.get_connections():
			sig.disconnect(conn.callable)
	_view = null
	_bridge = null
	_operations = null
	_read_context = Callable()
	_accept_response = Callable()
	_accept_draft_response = Callable()


func authoring_target() -> String:
	return _authoring_target


func summaries() -> Array:
	return _summaries.duplicate(true)


func reload(operation: ProvidenceEditorOperation = null, preferred_id: String = "", force: bool = false) -> Dictionary:
	if _bridge == null: return {"ok": false, "error": "No active project session."}
	if operation == null:
		return await _operations.run_workflow(_bridge, "Load Scenario Actions", reload.bind(preferred_id, force))
	var generation := _session_generation
	if not _catalog_loaded:
		var cat := await operation.request("scenario-action.host-catalog", {})
		if generation != _session_generation: return {"ok": false, "stale": true}
		if bool(cat.get("ok", false)):
			_catalog_loaded = true
			_view.set_host_catalog((cat.result as Dictionary).get("operations", []) as Array)
	var target_resp := await operation.request("authoring-target.get", {})
	if generation != _session_generation: return {"ok": false, "stale": true}
	if not bool(target_resp.get("ok", false)): return _fail(target_resp)
	_authoring_target = str((target_resp.result as Dictionary).get("authoringTarget", "classic-compatible"))
	_view.set_authoring_target(_authoring_target)
	authoring_target_changed.emit(_authoring_target)

	var vars_resp := await operation.request("state-variable.list", {})
	if generation != _session_generation: return {"ok": false, "stale": true}
	if bool(vars_resp.get("ok", false)):
		_view.set_state_variables((vars_resp.result as Dictionary).get("items", []) as Array)

	var list_resp := await operation.request("scenario-action.list", {"offset": 0, "limit": 128})
	if generation != _session_generation: return {"ok": false, "stale": true}
	if not bool(list_resp.get("ok", false)): return _fail(list_resp)
	_summaries = ((list_resp.result as Dictionary).get("items", []) as Array).duplicate(true)
	_view.set_summaries(_summaries)
	summaries_changed.emit(_summaries.duplicate(true))

	if not force and _view != null and _view.has_unapplied_changes():
		return {"ok": true, "draftKept": true}
	var wanted := preferred_id if not preferred_id.is_empty() else _selected_id
	if wanted.is_empty() and not _summaries.is_empty():
		wanted = str((_summaries[0] as Dictionary).get("id", ""))
	if wanted.is_empty():
		_selected_id = ""
		_view.clear_document()
		return {"ok": true}
	return await _open_in_operation(operation, generation, wanted)


func open_action(action_id: String) -> Dictionary:
	if _bridge == null: return {"ok": false, "error": "No active project session."}
	var generation := _session_generation
	return await _operations.run_workflow(_bridge, "Open Scenario Action", func(op: ProvidenceEditorOperation) -> Dictionary:
		return await _open_in_operation(op, generation, action_id))


func set_authoring_target(target: String) -> Dictionary:
	if _bridge == null: return {"ok": false, "error": "No active project session."}
	var generation := _session_generation
	return await _operations.run_workflow(_bridge, "Switch Authoring Target", func(op: ProvidenceEditorOperation) -> Dictionary:
		var rev := int(_read_context.call().revision)
		var resp := await op.request("authoring-target.set", {"expectedRevision": rev, "target": target})
		if generation != _session_generation: return {"ok": false, "stale": true}
		if not bool(resp.get("ok", false)): return _fail(resp)
		_accept_draft_response.call(resp)
		projection_applied.emit(resp.result)
		return await reload(op, _selected_id))


func _open_in_operation(operation: ProvidenceEditorOperation, generation: int, action_id: String) -> Dictionary:
	var resp := await operation.request("scenario-action.open", {"id": action_id})
	if generation != _session_generation: return {"ok": false, "stale": true}
	if not bool(resp.get("ok", false)): return _fail(resp)
	_selected_id = action_id
	_view.set_document(resp.result as Dictionary)
	return {"ok": true}


func _on_target_switch(target: String) -> void:
	await set_authoring_target(target)


func _on_open_action(action_id: String) -> void:
	await open_action(action_id)


func _on_apply_outline(action: Dictionary) -> void:
	await _submit_mutation("Apply Scenario Action", "scenario-action.apply-outline",
		{"action": action}, str(action.get("id", _selected_id)), true)


func _on_apply_code(code: String) -> void:
	if _bridge == null: return
	var generation := _session_generation
	await _operations.run_workflow(_bridge, "Apply Scenario Action Code", func(op: ProvidenceEditorOperation) -> Dictionary:
		var rev := int(_read_context.call().revision)
		var resp := await op.request("scenario-action.apply-code", {"expectedRevision": rev, "code": code})
		if generation != _session_generation: return {"ok": false, "stale": true}
		if not bool(resp.get("ok", false)): return _fail(resp)
		var result: Dictionary = resp.result as Dictionary
		if not bool(result.get("applied", false)):
			_view.set_diagnostics(result.get("diagnostics", []) as Array)
			return {"ok": true, "diagnostics": result.get("diagnostics", [])}
		_accept_draft_response.call(resp)
		projection_applied.emit(result)
		var updated: Array = result.get("updatedActions", []) as Array
		var next_id := str(updated[0]) if not updated.is_empty() else _selected_id
		return await reload(op, next_id, true))


func _on_delete_action(action_id: String) -> void:
	await _submit_mutation("Delete Scenario Action", "scenario-action.delete", {"id": action_id}, "", true)


func _on_upsert_variable(variable: Dictionary) -> void:
	await _submit_mutation("Save Persistent Variable", "state-variable.upsert", {"variable": variable}, _selected_id, false)


func _on_delete_variable(scope: String, var_name: String) -> void:
	await _submit_mutation("Delete Persistent Variable", "state-variable.delete", {"scope": scope, "name": var_name}, _selected_id, false)


func _submit_mutation(label: String, method: String, params: Dictionary, next_id: String, force_reload: bool = false) -> Dictionary:
	if _bridge == null: return {"ok": false, "error": "No active project session."}
	var generation := _session_generation
	return await _operations.run_workflow(_bridge, label, func(op: ProvidenceEditorOperation) -> Dictionary:
		var payload := params.duplicate(true)
		payload["expectedRevision"] = int(_read_context.call().revision)
		var resp := await op.request(method, payload)
		if generation != _session_generation: return {"ok": false, "stale": true}
		if not bool(resp.get("ok", false)): return _fail(resp)
		_accept_draft_response.call(resp)
		projection_applied.emit(resp.result)
		return await reload(op, next_id, force_reload))


func _fail(response: Dictionary) -> Dictionary:
	var msg := str(response.get("error", "Scenario Action command failed."))
	failed.emit(msg)
	_accept_response.call(response)
	return response
