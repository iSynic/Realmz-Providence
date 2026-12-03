class_name ProvidenceStatusEffectController
extends RefCounted
## Bounded expected-revision controller for the Status Effects & Forms workbench.
## Routes `status-effect.*` and `authoring-target.*` requests through `providence-native-adapter`.

signal projection_applied(projection: Dictionary)
signal authoring_target_changed(target: String)
signal failed(message: String)
## Entering the route clears the previous route's status message.
signal status_changed(message: String)

const ViewScript = preload("res://src/status_effect_editor.gd")

var _view: ViewScript
var _bridge: RefCounted
var _operations: ProvidenceEditorOperation
var _read_context: Callable
var _read_bridge: Callable
var _accept_response: Callable
var _accept_draft_response: Callable
var _session_generation := 0
var _selected_id := ""
var _authoring_target := "classic-compatible"
var _references := preload("res://src/status_effect_reference_controller.gd").new()


func initialize(
	view: ViewScript,
	operations: ProvidenceEditorOperation,
	read_context: Callable,
	read_bridge: Callable,
	accept_response: Callable,
	accept_draft_response: Callable,
) -> void:
	_view = view
	_operations = operations
	_read_context = read_context
	_read_bridge = read_bridge
	_accept_response = accept_response
	_accept_draft_response = accept_draft_response
	_view.target_switch_requested.connect(_on_target_switch)
	_view.effect_open_requested.connect(_on_open_effect)
	_view.effect_upsert_requested.connect(_on_upsert_effect)
	_view.effect_delete_requested.connect(_on_delete_effect)
	_view.draft_check_requested.connect(_on_check_draft)
	_references.initialize(view, operations, read_context, read_bridge)


func configure_navigation(open_target: Callable) -> void:
	_references.configure_navigation(open_target)


func attach_session(bridge: RefCounted) -> void:
	_session_generation += 1
	_bridge = bridge
	_selected_id = ""


func teardown() -> void:
	_session_generation += 1
	_selected_id = ""
	_references.reset()
	if _view != null:
		_view.clear_document()
		_view.set_summaries([])


func dispose() -> void:
	teardown()
	_references.dispose()
	if _view != null:
		for pair in [
			[_view.target_switch_requested, _on_target_switch],
			[_view.effect_open_requested, _on_open_effect],
			[_view.effect_upsert_requested, _on_upsert_effect],
			[_view.effect_delete_requested, _on_delete_effect],
			[_view.draft_check_requested, _on_check_draft],
		]:
			var sig: Signal = pair[0]
			var cb: Callable = pair[1]
			if sig.is_connected(cb): sig.disconnect(cb)
	for sig in [projection_applied, authoring_target_changed, failed]:
		for conn in sig.get_connections():
			sig.disconnect(conn.callable)
	_view = null
	_bridge = null
	_operations = null
	_read_context = Callable()
	_read_bridge = Callable()
	_accept_response = Callable()
	_accept_draft_response = Callable()


func set_authoring_target(target: String) -> void:
	_authoring_target = target
	if _view != null:
		_view.set_authoring_target(target)


func reload(operation: ProvidenceEditorOperation = null, preferred_id: String = "") -> Dictionary:
	if _bridge == null and _read_bridge.is_valid():
		_bridge = _read_bridge.call()
	if _bridge == null:
		return {"ok": false, "error": "No active project session."}
	if operation == null:
		var response: Dictionary = await _operations.run_workflow(_bridge, "Load Status Effects", func(op: ProvidenceEditorOperation) -> Dictionary:
			return await reload(op, preferred_id))
		if response.get("ok", false): status_changed.emit("")
		return response
	var generation := _session_generation
	var list_resp := await operation.request("status-effect.list", {"offset": 0, "limit": 128})
	if generation != _session_generation:
		return {"ok": false, "stale": true}
	if not bool(list_resp.get("ok", false)):
		return _fail(list_resp)
	var result: Dictionary = list_resp.result
	_authoring_target = str(result.get("authoringTarget", "classic-compatible"))
	_view.set_authoring_target(_authoring_target)
	authoring_target_changed.emit(_authoring_target)
	_view.set_catalog(result.get("catalog", {}) as Dictionary)
	var items: Array = result.get("items", []) as Array
	_view.set_summaries(items)

	if _authoring_target != "rebuilt-enhanced":
		_view.clear_document()
		return list_resp
	await _references.load_spells(operation)
	if generation != _session_generation:
		return {"ok": false, "stale": true}

	var target_id := preferred_id if not preferred_id.is_empty() else _selected_id
	if target_id.is_empty() and not items.is_empty():
		target_id = str(items[0].get("id", ""))
	if target_id.is_empty():
		_selected_id = ""
		_view.clear_document()
		return list_resp
	return await _open_effect_in_op(operation, target_id, generation)


func open_effect(effect_id: String) -> Dictionary:
	if _bridge == null and _read_bridge.is_valid():
		_bridge = _read_bridge.call()
	if _bridge == null or effect_id.is_empty():
		return {"ok": false, "error": "Status Effect unavailable."}
	return await _operations.run_workflow(_bridge, "Open Status Effect", func(op: ProvidenceEditorOperation) -> Dictionary:
		return await _open_effect_in_op(op, effect_id, _session_generation))


func _open_effect_in_op(operation: ProvidenceEditorOperation, effect_id: String, generation: int) -> Dictionary:
	var resp := await operation.request("status-effect.open", {"id": effect_id})
	if generation != _session_generation:
		return {"ok": false, "stale": true}
	if not bool(resp.get("ok", false)):
		return _fail(resp)
	_selected_id = effect_id
	_view.set_document(resp.result as Dictionary)
	return resp


func switch_authoring_target(target: String) -> Dictionary:
	if _bridge == null and _read_bridge.is_valid():
		_bridge = _read_bridge.call()
	if _bridge == null:
		return {"ok": false, "error": "No active project session."}
	return await _operations.run_workflow(_bridge, "Switch Authoring Target", func(op: ProvidenceEditorOperation) -> Dictionary:
		var rev := int(_read_context.call().revision)
		var resp := await op.request("authoring-target.set", {"expectedRevision": rev, "target": target})
		if not bool(resp.get("ok", false)):
			return _fail(resp)
		_accept_draft_response.call(resp)
		projection_applied.emit(resp.result)
		_authoring_target = target
		_view.set_authoring_target(target)
		authoring_target_changed.emit(target)
		return await reload(op))


func _on_target_switch(target: String) -> void:
	await switch_authoring_target(target)


func _on_open_effect(effect_id: String) -> void:
	await open_effect(effect_id)


# One core step stores the effect and creates the hook actions it staged, so
# one Undo removes both. `create` rejects an ID that is already taken.
func _on_upsert_effect(effect: Dictionary, options: Dictionary) -> void:
	if _bridge == null and _read_bridge.is_valid():
		_bridge = _read_bridge.call()
	if _bridge != null:
		var eid := str(effect.get("id", ""))
		# A passive draft check may hold the operation; Apply waits rather than being dropped.
		while _operations.busy: await Engine.get_main_loop().process_frame
		await _operations.run_workflow(_bridge, "Apply Status Effect", func(op: ProvidenceEditorOperation) -> Dictionary:
			var params := {"expectedRevision": int(_read_context.call().revision), "effect": effect,
				"create": bool(options.get("create", false)), "newActions": options.get("newActions", [])}
			var resp := await op.request("status-effect.upsert", params)
			if not bool(resp.get("ok", false)):
				return _fail(resp)
			_accept_draft_response.call(resp)
			projection_applied.emit(resp.result)
			return await reload(op, eid))
	if _view != null: _view.finish_apply()


# A passive read: it posts no status line, and its result reaches the view only
# if no newer check or record replaced the draft meanwhile (the view compares
# `sequence`). Every request answers, so the view never waits on a lost check.
func _on_check_draft(saved_id: String, effect: Dictionary, new_action_ids: Array, sequence: int) -> void:
	var generation := _session_generation
	while _operations != null and _operations.busy: await Engine.get_main_loop().process_frame
	if _view == null or generation != _session_generation: return
	var result := {}
	if _bridge != null and _operations != null:
		var params := {"draft": effect, "newActionIds": new_action_ids}
		if not saved_id.is_empty(): params.savedId = saved_id
		var response: Dictionary = await _operations.run_workflow(_bridge, "", func(op: ProvidenceEditorOperation) -> Dictionary:
			return await op.request("status-effect.check-draft", params))
		if response.get("ok", false): result = response.result
	if _view != null and generation == _session_generation: _view.show_field_issues(result, sequence)


func _on_delete_effect(effect_id: String) -> void:
	if _bridge == null and _read_bridge.is_valid():
		_bridge = _read_bridge.call()
	if _bridge == null or effect_id.is_empty(): return
	await _operations.run_workflow(_bridge, "Delete Status Effect", func(op: ProvidenceEditorOperation) -> Dictionary:
		var rev := int(_read_context.call().revision)
		var resp := await op.request("status-effect.delete", {"expectedRevision": rev, "id": effect_id})
		if not bool(resp.get("ok", false)):
			return _fail(resp)
		_accept_draft_response.call(resp)
		projection_applied.emit(resp.result)
		if _selected_id == effect_id: _selected_id = ""
		return await reload(op))


func _fail(resp: Dictionary) -> Dictionary:
	failed.emit(str(resp.get("error", "Status Effect request failed.")))
	return resp
