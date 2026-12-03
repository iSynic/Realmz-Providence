class_name ProvidenceEnhancedTimelineBridge
extends RefCounted
## Coordinates `enhanced-timeline.*` requests and `AuthoringTarget` / Scenario
## Action catalog fan-out across Action Points, Extra Action Points, Simple
## Encounters, and Complex Encounters without bloating script_workspace_controller.
##
## A record host whose footer owns Apply stores its steps with the record:
## merge `timeline_params(panel)` into the record's apply-draft request (one
## revision; a refusal changes neither), then pass the response to
## `timeline_applied(panel, response)`; the steps that request sent become the
## panel's base, and edits made while it ran stay unapplied. Steps-only
## applies use `apply_timeline`, which names the opened steps as its base so
## concurrent edits are refused, and re-reads the host's list rows (step
## counts) inside the same workflow.

signal projection_applied(projection: Dictionary)
signal failed(message: String)

const ENHANCED_ROUTES := [
	"scripts.action-points",
	"scripts.macros",
	"encounters.simple",
	"encounters.complex",
	"scripts.global-macros",
]
const NO_BASE := {"__none": true}

var _documents: RefCounted
var _operations: ProvidenceEditorOperation
var _read_context: Callable
var _accept_draft_response: Callable
var _bridge: RefCounted
var _authoring_target := "classic-compatible"
var _action_summaries: Array = []
# The Scenario Actions workbench publishes summaries only once it is realized; an
# Enhanced timeline opened first reads them itself so call steps have targets.
var _summaries_known := false
# View instance id -> Callable(operation) -> response that re-reads its list rows.
var _catalog_refreshers := {}
# Classic code names and target kinds; read once with the first target read,
# they do not change with the project. Bound panels receive them when they arrive.
var _definitions: Array = []
var _panels: Array = []


func initialize(documents: RefCounted, operations: ProvidenceEditorOperation, read_context: Callable, accept_draft_response: Callable) -> void:
	_documents = documents
	_operations = operations
	_read_context = read_context
	_accept_draft_response = accept_draft_response


func attach_session(bridge: RefCounted) -> void:
	_bridge = bridge


func teardown() -> void:
	_bridge = null
	_authoring_target = "classic-compatible"
	_action_summaries.clear()
	_summaries_known = false
	sync_all_views()


func dispose() -> void:
	for route in ENHANCED_ROUTES:
		var view: Control = _documents.peek(route) if _documents != null else null
		if view != null and view.has_method("set_timeline_commit_handler"): view.set_timeline_commit_handler(Callable())
	_bridge = null
	_documents = null
	_operations = null
	_read_context = Callable()
	_accept_draft_response = Callable()
	_action_summaries.clear()
	_catalog_refreshers.clear()
	_panels.clear()
	for sig in [projection_applied, failed]:
		for conn in sig.get_connections():
			sig.disconnect(conn.callable)


# An empty list from an unrealized Scenario Actions workbench means "not loaded";
# only a freshly listed catalog is authoritative when empty.
func update_context(target: String, summaries: Array, authoritative := false) -> void:
	_authoring_target = target
	if authoritative or not summaries.is_empty():
		_action_summaries = summaries.duplicate(true)
		_summaries_known = true
	sync_all_views()


# A view whose footer owns Apply commits its timeline through the handler; the
# signals serve hosts that keep the panel's own Apply Steps. `catalog_refresh`
# (Callable(operation) -> response) re-reads the view's list rows after a
# steps-only write, so row step counts match the open record.
func bind_view(view: Control, catalog_refresh := Callable()) -> void:
	if catalog_refresh.is_valid(): _catalog_refreshers[view.get_instance_id()] = catalog_refresh
	view.enhanced_timeline_apply_requested.connect(func(owner_id, timeline): apply_timeline(view, owner_id, timeline, _panel_base(view, owner_id)))
	view.enhanced_timeline_clear_requested.connect(func(owner_id): clear_timeline(view, owner_id))
	if view.has_method("set_timeline_commit_handler"):
		view.set_timeline_commit_handler(func(owner_id, timeline, base): return await apply_timeline(view, owner_id, timeline, base), refresh_summaries)
	for node in view.find_children("*", "PanelContainer", true, false):
		if node is ProvidenceEnhancedTimelinePanel:
			bind_target_source(node)
			if view.has_signal("route_requested"): node.route_requested.connect(func(route): view.route_requested.emit(route))


## Lets the panel name Classic codes and their targets ("Message 3 · The gate opens").
func bind_target_source(panel: ProvidenceEnhancedTimelinePanel) -> void:
	panel.set_target_source(read_targets, func(): return int(_read_context.call().revision) if _read_context.is_valid() else -1)
	if not _panels.has(panel): _panels.append(panel)
	if not _definitions.is_empty(): panel.set_classic_definitions(_definitions)


## The panel's unapplied steps as apply-draft parameters, or {} when clean.
func timeline_params(panel: ProvidenceEnhancedTimelinePanel) -> Dictionary:
	if panel == null or not panel.visible or not panel.has_unapplied_changes(): return {}
	return panel.apply_params()


## After a record apply that carried `timeline_params`: on success the steps
## it sent (`sent`, by default those the panel last handed out) become the
## panel's new base, and caller counts are re-read.
func timeline_applied(panel: ProvidenceEnhancedTimelinePanel, response: Variant, sent: Variant = null) -> void:
	if not (response is Dictionary and bool((response as Dictionary).get("ok", false))): return
	if panel != null and is_instance_valid(panel): panel.accept_applied(sent)
	await refresh_summaries()


# A view that previews steps without a panel (Global Macros) reads targets too.
func sync_view(view: Control) -> void:
	if view != null and view.has_method("set_step_targets") and not _panels.has(view):
		view.set_step_targets(read_targets, func(): return int(_read_context.call().revision) if _read_context.is_valid() else -1)
		_panels.append(view)
		if not _definitions.is_empty(): view.set_classic_definitions(_definitions)
	if view != null and view.has_method("set_enhanced_timeline_context"):
		view.set_enhanced_timeline_context(_authoring_target, _action_summaries)


func sync_all_views() -> void:
	if _documents == null: return
	for route in ENHANCED_ROUTES:
		var view: Control = _documents.peek(route)
		if view != null:
			sync_view(view)


func refresh_timeline(view: Control, owner_id: String) -> void:
	if _bridge == null or view == null or owner_id.is_empty() or _authoring_target != "rebuilt-enhanced":
		return
	if not await _wait_idle() or not is_instance_valid(view) or _authoring_target != "rebuilt-enhanced":
		return
	if not _summaries_known:
		var listed: Dictionary = _bridge.request("scenario-action.list", {"offset": 0, "limit": 128})
		if bool(listed.get("ok", false)):
			_summaries_known = true
			_action_summaries = ((listed.result as Dictionary).get("items", []) as Array).duplicate(true)
	var resp: Dictionary = _bridge.request("enhanced-timeline.open", {"ownerId": owner_id})
	if bool(resp.get("ok", false)):
		sync_view(view)
		if view.has_method("set_enhanced_timeline"):
			view.set_enhanced_timeline(owner_id, (resp.result as Dictionary).get("timeline", null))


# Returns the upsert response so a host footer can report it. `base` is the
# steps the author opened (null: none); NO_BASE skips the check.
func apply_timeline(view: Control, owner_id: String, timeline: Dictionary, base: Variant = NO_BASE) -> Dictionary:
	if _bridge == null or view == null or owner_id.is_empty(): return {"ok": false, "error": "Open a project first."}
	return await _operations.run_workflow(_bridge, "Apply Enhanced Timeline", func(op: ProvidenceEditorOperation) -> Dictionary:
		var params := {"expectedRevision": int(_read_context.call().revision), "timeline": timeline}
		if not (base is Dictionary and (base as Dictionary).has("__none")): params["baseTimeline"] = base
		var resp: Dictionary = await op.request("enhanced-timeline.upsert", params)
		if not bool(resp.get("ok", false)):
			failed.emit(str(resp.get("error", "Enhanced timeline update failed.")))
			return resp
		_accept_draft_response.call(resp)
		projection_applied.emit(resp.result)
		_accept_timeline(view, owner_id, timeline)
		await _refresh_summaries(op)
		await _refresh_catalog(view, op, resp)
		return resp)


func clear_timeline(view: Control, owner_id: String) -> void:
	if _bridge == null or view == null or owner_id.is_empty(): return
	await _operations.run_workflow(_bridge, "Revert Enhanced Timeline", func(op: ProvidenceEditorOperation) -> Dictionary:
		var rev := int(_read_context.call().revision)
		var resp: Dictionary = await op.request("enhanced-timeline.clear", {"expectedRevision": rev, "ownerId": owner_id})
		if not bool(resp.get("ok", false)):
			failed.emit(str(resp.get("error", "Enhanced timeline clear failed.")))
			return resp
		_accept_draft_response.call(resp)
		projection_applied.emit(resp.result)
		await _refresh_summaries(op)
		if is_instance_valid(view) and view.has_method("set_enhanced_timeline"):
			view.set_enhanced_timeline(owner_id, null)
		await _refresh_catalog(view, op, resp)
		return resp)


# The stored steps become the panel's base; edits made while the request ran stay a draft.
func _accept_timeline(view: Control, owner_id: String, timeline: Dictionary) -> void:
	if not is_instance_valid(view): return
	var panel := _panel_for(view, owner_id)
	if panel != null: panel.accept_applied(timeline)
	elif view.has_method("set_enhanced_timeline"): view.set_enhanced_timeline(owner_id, timeline)


# A refused re-read leaves stale rows, so it is reported rather than dropped.
func _refresh_catalog(view: Control, op: ProvidenceEditorOperation, resp: Dictionary) -> void:
	var refresh: Callable = _catalog_refreshers.get(view.get_instance_id(), Callable()) if is_instance_valid(view) else Callable()
	if not refresh.is_valid(): return
	var refreshed: Dictionary = await refresh.call(op)
	if bool(refreshed.get("ok", false)): return
	resp["viewRefreshError"] = str(refreshed.get("error", "Reload the list."))
	failed.emit("The steps were stored, but the list did not refresh: %s" % resp.viewRefreshError)


func _panel_for(view: Control, owner_id: String) -> ProvidenceEnhancedTimelinePanel:
	for node in view.find_children("*", "PanelContainer", true, false):
		if node is ProvidenceEnhancedTimelinePanel and node.owner_identity() == owner_id: return node
	return null


func _panel_base(view: Control, owner_id: String) -> Variant:
	var panel := _panel_for(view, owner_id)
	return panel.base_timeline() if panel != null else NO_BASE


## Re-reads Scenario Action summaries (caller counts) once the session is idle.
func refresh_summaries() -> void:
	if not await _wait_idle(): return
	var listed: Dictionary = _bridge.request("scenario-action.list", {"offset": 0, "limit": 128})
	if bool(listed.get("ok", false)):
		_action_summaries = ((listed.result as Dictionary).get("items", []) as Array).duplicate(true)
		sync_all_views()


# Caller counts in the step preview come from references across every
# timeline, encounter results included, so they are re-read after each write.
func _refresh_summaries(op: ProvidenceEditorOperation) -> void:
	var listed: Dictionary = await op.request("scenario-action.list", {"offset": 0, "limit": 128})
	if bool(listed.get("ok", false)):
		_action_summaries = ((listed.result as Dictionary).get("items", []) as Array).duplicate(true)
		sync_all_views()


## One page of targets of a kind ({items, nextCursor}); null tells the reader
## the names are unknown, never that no records exist.
func read_targets(kind: String, search: String, cursor: String = "") -> Variant:
	if not await _wait_idle(): return null
	if _definitions.is_empty(): _load_definitions()
	var query := {"kind": kind, "search": search, "limit": 128}
	if not cursor.is_empty(): query["cursor"] = cursor
	var resp: Dictionary = _bridge.request("action-target.list", {"query": query})
	return resp.result if bool(resp.get("ok", false)) and resp.result is Dictionary else null


# Called while the session is idle; the catalog is static, so it is read without a workflow.
func _load_definitions() -> void:
	var cursor := "0"
	var items := []
	while not cursor.is_empty():
		var resp: Dictionary = _bridge.request("action-definition.list", {"cursor": cursor, "limit": 128})
		if not bool(resp.get("ok", false)): return
		items.append_array((resp.result as Dictionary).get("items", []) as Array)
		var next: Variant = (resp.result as Dictionary).get("nextCursor")
		cursor = str(next) if next != null else ""
	_definitions = items
	_panels = _panels.filter(func(panel): return is_instance_valid(panel))
	for panel in _panels: panel.set_classic_definitions(_definitions)


func _wait_idle() -> bool:
	while _bridge != null and _operations != null and (_operations.busy or _bridge.operation_busy()):
		if _operations.busy: await _operations.wait_until_idle()
		else: await _operations.get_tree().process_frame
	return _bridge != null
