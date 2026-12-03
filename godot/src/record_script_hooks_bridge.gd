class_name ProvidenceRecordScriptHooksBridge
extends RefCounted
## Coordinates `script-hooks.get` / `script-hooks.set` / `scenario-action.open`
## previews and `AuthoringTarget` visibility across Spells, Items, and Monsters.

signal projection_applied(projection: Dictionary)
signal open_script_requested(action_id: String)
signal open_status_effect_requested(effect_id: String)
signal new_action_requested(required_context: String)
signal failed(message: String)

const HOOK_ROUTES := ["rules.spells", "economy.items", "combat.monsters"]

var _documents: RefCounted
var _operations: ProvidenceEditorOperation
var _read_context: Callable
var _read_bridge: Callable
var _accept_draft: Callable
var _bridge: RefCounted
var _authoring_target := "classic-compatible"
var _bound_views: Dictionary = {}


func initialize(
	documents: RefCounted,
	operations: ProvidenceEditorOperation,
	read_context: Callable,
	read_bridge: Callable,
	accept_draft: Callable,
) -> void:
	_documents = documents
	_operations = operations
	_read_context = read_context
	_read_bridge = read_bridge
	_accept_draft = accept_draft
	for route in HOOK_ROUTES:
		var existing: Control = documents.peek(route)
		if existing != null:
			_attach_view(existing, route)
		else:
			documents.on_realize(route, _attach_view.bind(route))


func attach_session(bridge: RefCounted) -> void:
	_bridge = bridge


func teardown() -> void:
	_bridge = null
	_authoring_target = "classic-compatible"
	for route in _bound_views:
		var view: Control = _bound_views[route]
		if is_instance_valid(view) and view.has_method("set_script_hooks_target"):
			view.set_script_hooks_target("classic-compatible")


func dispose() -> void:
	teardown()
	_bound_views.clear()
	_documents = null
	_operations = null
	_read_context = Callable()
	_read_bridge = Callable()
	_accept_draft = Callable()
	for sig in [projection_applied, open_script_requested, open_status_effect_requested, new_action_requested, failed]:
		for conn in sig.get_connections():
			sig.disconnect(conn.callable)


func update_target(target: String) -> void:
	_authoring_target = target
	for route in _bound_views:
		var view: Control = _bound_views[route]
		if is_instance_valid(view) and view.has_method("set_script_hooks_target"):
			view.set_script_hooks_target(target)


func _attach_view(view: Control, route: String) -> void:
	if _bound_views.has(route): return
	_bound_views[route] = view
	if view.has_method("set_script_hooks_target"):
		view.set_script_hooks_target(_authoring_target)
	if view.has_signal("script_hooks_refresh_requested"):
		view.script_hooks_refresh_requested.connect(_on_refresh_requested.bind(view))
	if view.has_signal("script_hooks_apply_requested"):
		view.script_hooks_apply_requested.connect(_on_apply_requested.bind(view))
	if view.has_signal("script_hook_preview_requested"):
		view.script_hook_preview_requested.connect(_on_preview_requested.bind(view))
	if view.has_signal("script_hook_open_action_requested"):
		view.script_hook_open_action_requested.connect(_emit_open_script)
	if view.has_signal("script_hook_open_effect_requested"):
		view.script_hook_open_effect_requested.connect(_emit_open_effect)
	if view.has_signal("script_hook_new_action_requested"):
		view.script_hook_new_action_requested.connect(_emit_new_action)


func _emit_open_script(aid: String) -> void:
	open_script_requested.emit(aid)


func _emit_open_effect(eid: String) -> void:
	open_status_effect_requested.emit(eid)


func _emit_new_action(ctx: String) -> void:
	new_action_requested.emit(ctx)


func _active_bridge() -> RefCounted:
	if _bridge != null: return _bridge
	if _read_bridge.is_valid():
		_bridge = _read_bridge.call()
	return _bridge


func _on_refresh_requested(owner_kind: String, owner_id: String, owner_label: String, view: Control) -> void:
	var bridge := _active_bridge()
	if bridge == null or owner_id.is_empty(): return
	while _operations.busy or bridge.operation_busy():
		if _operations.busy: await _operations.wait_until_idle()
		else: await _operations.get_tree().process_frame
	bridge = _active_bridge()
	if bridge == null or not is_instance_valid(view): return
	var resp: Dictionary = bridge.request("script-hooks.get", {"ownerKind": owner_kind, "ownerId": owner_id})
	if bool(resp.get("ok", false)):
		var res: Dictionary = resp.result
		var next_target := str(res.get("authoringTarget", _authoring_target))
		if next_target != _authoring_target:
			_authoring_target = next_target
			if view.has_method("set_script_hooks_target"):
				view.set_script_hooks_target(_authoring_target)
		if view.has_method("set_script_hooks_payload"):
			view.set_script_hooks_payload(res, owner_label)


func _on_apply_requested(owner_kind: String, owner_id: String, hooks: Dictionary, view: Control) -> void:
	var bridge := _active_bridge()
	if bridge == null or owner_id.is_empty(): return
	await _operations.run_workflow(bridge, "Apply Script Hooks", func(op: ProvidenceEditorOperation) -> Dictionary:
		var rev := int(_read_context.call().revision)
		var resp: Dictionary = await op.request("script-hooks.set", {
			"expectedRevision": rev,
			"ownerKind": owner_kind,
			"ownerId": owner_id,
			"hooks": hooks,
		})
		if not bool(resp.get("ok", false)):
			failed.emit(str(resp.get("error", "Could not update Script Hooks.")))
			return resp
		_accept_draft.call(resp)
		projection_applied.emit(resp.result)
		var refreshed: Dictionary = await op.request("script-hooks.get", {"ownerKind": owner_kind, "ownerId": owner_id})
		if bool(refreshed.get("ok", false)) and is_instance_valid(view) and view.has_method("set_script_hooks_payload"):
			view.set_script_hooks_payload(refreshed.result as Dictionary, "")
		return resp)


func _on_preview_requested(_hook_key: String, action_id: String, view: Control) -> void:
	var bridge := _active_bridge()
	if bridge == null or action_id.is_empty():
		if is_instance_valid(view) and view.has_method("set_script_hook_preview"):
			view.set_script_hook_preview({})
		return
	while _operations.busy or bridge.operation_busy():
		if _operations.busy: await _operations.wait_until_idle()
		else: await _operations.get_tree().process_frame
	bridge = _active_bridge()
	if bridge == null or not is_instance_valid(view): return
	var resp: Dictionary = bridge.request("scenario-action.open", {"id": action_id})
	if bool(resp.get("ok", false)) and view.has_method("set_script_hook_preview"):
		view.set_script_hook_preview(resp.result as Dictionary)
