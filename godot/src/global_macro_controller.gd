extends RefCounted

signal projection_applied(projection: Dictionary)

var _view: Control
var _operations: ProvidenceEditorOperation
var _read_context: Callable
var _accept_draft: Callable
var _bridge: RefCounted
var _generation := 0


func initialize(view: Control, operations: ProvidenceEditorOperation, read_context: Callable, accept_draft: Callable) -> void:
	_view = view
	_operations = operations
	_read_context = read_context
	_accept_draft = accept_draft
	_view.commit_handler = update_hooks
	_view.reference_requested.connect(_open_picker)
	_view.preview_requested.connect(_preview_assigned)
	_view.create_for_hook_requested.connect(_create_for_hook)
	_view.delete_created_requested.connect(_check_delete)
	_view.delete_confirmed.connect(_delete_created)
	_view.picker.search_requested.connect(_search)
	_view.picker.preview_requested.connect(_preview_choice)
	_view.picker.accepted.connect(_view.accept_choice)
	_operations.busy_changed.connect(_busy_changed)


func attach_session(bridge: RefCounted) -> void:
	_generation += 1
	_bridge = bridge
	_view.set_document({})
	_view.set_operation_state(false, _operations.requires_reopen)


func teardown() -> void:
	attach_session(null)


func dispose() -> void:
	_generation += 1
	_view.commit_handler = Callable()
	_operations.busy_changed.disconnect(_busy_changed)
	_view.reference_requested.disconnect(_open_picker)
	_view.preview_requested.disconnect(_preview_assigned)
	_view.create_for_hook_requested.disconnect(_create_for_hook)
	_view.delete_created_requested.disconnect(_check_delete)
	_view.delete_confirmed.disconnect(_delete_created)
	_view.picker.search_requested.disconnect(_search)
	_view.picker.preview_requested.disconnect(_preview_choice)
	_view.picker.accepted.disconnect(_view.accept_choice)
	for connection in projection_applied.get_connections(): projection_applied.disconnect(connection.callable)


func reload(operation: ProvidenceEditorOperation = null) -> Dictionary:
	if _bridge == null: return {"ok": false, "error": "Open a project before loading Global Macros."}
	if _view.has_unapplied_changes(): return {"ok": false, "draftKept": true, "error": "Apply or discard the hook drafts before refreshing."}
	return await _operations.run_workflow(_bridge, "Load Global Macros", _reload.bind(_guard(), false), operation)


func update_hooks(hooks: Dictionary) -> Dictionary:
	var response := {"ok": false, "error": "Open a project before editing Global Macros."}
	if _bridge != null:
		var params := {"expectedRevision": int(_read_context.call().revision), "hooks": hooks}
		response = await _operations.run_workflow(_bridge, "Apply Global Macro hooks", _update.bind(params, _guard()))
	if not response.get("ok", false): _view.show_failure(response)
	_accept_draft.call(response)
	return response


func _update(operation: ProvidenceEditorOperation, params: Dictionary, guard: Dictionary) -> Dictionary:
	var response := await operation.request("global-macro.update-all", params)
	if not response.get("ok", false): return response
	if guard.generation != _generation:
		response["viewRefreshError"] = "The Global Macro session changed."
		return response
	_view.accept_saved_hooks(params.hooks)
	projection_applied.emit(response.result)
	var refreshed := await _reload(operation, guard, true)
	if not refreshed.get("ok", false):
		response["viewRefreshError"] = str(refreshed.get("error", "Reload Global Macros."))
		if refreshed.get("outcomeUnknown", false): response["outcomeUnknown"] = true
	return response


func _reload(operation: ProvidenceEditorOperation, guard: Dictionary, preserve_drafts: bool) -> Dictionary:
	var response := await operation.request("global-macro.open")
	if not response.get("ok", false): return response
	if guard.generation != _generation:
		return {"ok": false, "connectionChanged": true, "error": "The Global Macro session changed before loading finished."}
	if guard.state != _view.read_state():
		return {"ok": false, "draftKept": true, "error": "The hook drafts changed while loading. Your changes are kept."}
	_view.set_document(response.result, preserve_drafts)
	return response


func _guard() -> Dictionary:
	return {"generation": _generation, "state": _view.read_state()}


func _open_picker(_hook: String, destination: Dictionary) -> void:
	if _bridge != null: _view.picker.begin(destination, _view.get_viewport().gui_get_focus_owner())


func _search(query: Dictionary, generation: int) -> void:
	var destination: Dictionary = _view.picker.context.duplicate(true)
	var response := await _read("global-macro.catalog", query, destination)
	if _view.context_matches(destination): _view.picker.receive_page(response, generation)
	else: _view.picker.cancel(false)


func _preview_choice(choice: Dictionary, generation: int) -> void:
	if not choice.get("available", false): return
	var destination: Dictionary = _view.picker.context.duplicate(true)
	var response := await _read("extra-action-point.open", {"identity":choice.identity}, destination)
	if _view.context_matches(destination): _view.picker.receive_script(response, generation, str(choice.identity))


func _preview_assigned(identity: String, generation: int) -> void:
	var session_generation := _generation
	while _operations.busy:
		await _view.get_tree().process_frame
		if session_generation != _generation or identity != _view.current_selection(): return
	if _bridge == null or session_generation != _generation: return
	var response: Dictionary = await _operations.run_workflow(_bridge, "Preview assigned Extra Action Point", _open_with_timeline.bind(identity))
	if session_generation == _generation: _view.receive_preview(response, identity, generation)


# The preview shows an Enhanced timeline when the script has one.
func _open_with_timeline(operation: ProvidenceEditorOperation, identity: String) -> Dictionary:
	var response := await operation.request("extra-action-point.open", {"identity": identity})
	if not response.get("ok", false): return response
	var timeline := await operation.request("enhanced-timeline.open", {"ownerId": identity})
	if timeline.get("ok", false): response.result["timeline"] = (timeline.result as Dictionary).get("timeline")
	return response


# Rebuilt Enhanced only: a new Extra Action Point with an empty Enhanced timeline
# (so its editor opens on Enhanced steps) is assigned to the hook as a draft.
# The record exists from this moment; the view says so, and after Revert offers
# to delete it.
func _create_for_hook(hook: String) -> void:
	if _bridge == null: return
	var response: Dictionary = await _operations.run_workflow(_bridge, "Create Extra Action Point for hook", _create.bind())
	_accept_draft.call(response)
	if str(response.get("created", "")).is_empty(): _view.show_failure(response); return
	_view.accept_created(hook, int(str(response.created).get_slice(":", 1)), "" if response.get("ok", false) else str(response.get("error", "")))


func _create(operation: ProvidenceEditorOperation) -> Dictionary:
	var response := await operation.request("extra-action-point.create", {"expectedRevision": int(_read_context.call().revision), "forHook": true})
	if not response.get("ok", false): return response
	var change: Dictionary = (response.result as Dictionary).get("change", response.result)
	var created := ""
	for identity in change.get("changedEntities", []): if str(identity).begins_with("extra-action-point:"): created = str(identity)
	if created.is_empty(): return {"ok": false, "error": "The new Extra Action Point could not be found."}
	var timeline := await operation.request("enhanced-timeline.upsert", {"expectedRevision": int(response.result.revision), "timeline": {"ownerId": created, "steps": []}})
	timeline["created"] = created
	if not timeline.get("ok", false):
		projection_applied.emit(response.result)
		return timeline
	projection_applied.emit(timeline.result)
	return timeline


# The offer may be stale, so the record is read again: only one no hook names,
# with no steps, no name and no uses, is offered for deletion, and only the
# confirmation dialog sends the confirmed delete (which checks again).
func _check_delete(native_id: int) -> void:
	if _bridge == null or native_id < 0: return
	var response: Dictionary = await _operations.run_workflow(_bridge, "Check Extra Action Point", _eligibility.bind(native_id))
	if response.get("ok", false): _view.confirm_delete(native_id, "No hook, step or record uses it, and it has no steps, name or changed settings.")
	else: _view.accept_deleted(native_id, str(response.get("error", "")))


func _delete_created(native_id: int) -> void:
	if _bridge == null or native_id < 0: return
	var response: Dictionary = await _operations.run_workflow(_bridge, "Delete Extra Action Point", _delete.bind(native_id))
	_accept_draft.call(response)
	if response.get("ok", false): projection_applied.emit(response.result)
	_view.accept_deleted(native_id, "" if response.get("ok", false) else str(response.get("error", "The Extra Action Point could not be deleted.")))


func _delete(operation: ProvidenceEditorOperation, native_id: int) -> Dictionary:
	var checked := await _eligibility(operation, native_id)
	if not checked.get("ok", false): return checked
	var params := {"expectedRevision": int(_read_context.call().revision), "source": "extra-action-point:%d" % native_id, "confirmed": true}
	return await operation.request("extra-action-point.delete", params)


func _eligibility(operation: ProvidenceEditorOperation, native_id: int) -> Dictionary:
	var keep := "Extra Action Point %03d is kept: %s" % [native_id, "%s"]
	var hooks := await operation.request("global-macro.open")
	if not hooks.get("ok", false): return hooks
	# The adapter's numbers arrive as floats; compare them as record numbers.
	var named: Array = (hooks.result.get("hooks", []) as Array).map(func(row): return _number(row.get("targetNativeId")))
	named.append_array(_view.read_state().values().map(_number))
	if named.has(native_id): return {"ok": false, "error": keep % "a hook names it."}
	var listed: Dictionary = await preload("res://src/record_catalog_reader.gd").load_all(operation.request, "extra-action-point.list", func(): return true, {})
	if not listed.get("ok", false): return listed
	var rows: Array = (listed.result.get("items", []) as Array).filter(func(row): return int(row.get("nativeId", -1)) == native_id)
	if rows.is_empty(): return {"ok": false, "error": "Extra Action Point %03d no longer exists." % native_id}
	var row: Dictionary = rows[0]
	if int(row.get("usedBy", 0)) > 0: return {"ok": false, "error": keep % ("%d use%s name it." % [int(row.usedBy), "" if int(row.usedBy) == 1 else "s"])}
	if int(row.get("populatedActions", 0)) > 0 or int(row.get("enhancedSteps", 0) if row.get("enhancedSteps") != null else 0) > 0: return {"ok": false, "error": keep % "it has steps."}
	if not str(row.get("descriptor", "")).strip_edges().is_empty(): return {"ok": false, "error": keep % "it has a name."}
	var opened := await operation.request("extra-action-point.open", {"identity": "extra-action-point:%d" % native_id})
	if not opened.get("ok", false): return opened
	if _has_settings((opened.result as Dictionary).get("extraActionPoint", {})): return {"ok": false, "error": keep % "it has settings (chance, door or destination)."}
	return {"ok": true}


# A record made for a hook starts with door 0, no destination and chance 100
# (or 0 in an older slot); anything else was set by the author.
static func _has_settings(record: Dictionary) -> bool:
	for field in ["classicDoorId", "postActionLevel", "postActionX", "postActionY"]:
		if int(record.get(field, 0)) != 0: return true
	return int(record.get("chancePercent", 100)) not in [0, 100]


func _number(value: Variant) -> int:
	return int(value) if value is int or value is float else -1


func _read(method: String, params: Dictionary, destination: Dictionary) -> Dictionary:
	while _view.context_matches(destination) and _view.picker.visible:
		if _bridge == null: break
		var response: Dictionary = await _operations.run_workflow(_bridge, "Browse Extra Action Points for Global Macros", _request.bind(method, params))
		if not response.get("busy", false): return response
		await _view.get_tree().process_frame
	return {"ok":false, "stale":true}


func _request(operation: ProvidenceEditorOperation, method: String, params: Dictionary) -> Dictionary:
	return await operation.request(method, params)


func _busy_changed(busy: bool, _label: String) -> void:
	_view.set_operation_state(busy, _operations.requires_reopen)
