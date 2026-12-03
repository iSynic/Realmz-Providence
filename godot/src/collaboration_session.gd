extends Node

signal state_changed(state: Dictionary)
signal external_change(summary: Dictionary)
signal failed(message: String)

var _read_bridge: Callable
var _operations: ProvidenceEditorOperation
var _drafts
var _prepare_input: Callable
var _refresh_external: Callable
var _refresh_local_resources: Callable
var _resource_cursor := -1
var _read_context: Callable
var _guard := preload("res://src/collaboration_input_guard.gd").new()
var _observer := preload("res://src/collaboration_observer.gd").new()
var _command_generation := 0
var _checking := false
var _elapsed := 0.0
var _epoch := -1
var _reported_draft: Variant = null
var _checked_revision := -1
var _reload_pending := false
## The revision moved while drafts kept the views; they refresh once drafts are gone.
var _views_behind := false
var _advance_view: Callable
var _notice: ProvidenceRecordSyncNotice
var state: Dictionary = {}
## Each draft's base and another client's changes to the records shown.
var record_sync := ProvidenceRecordSync.new()


func reset_session() -> void:
	_command_generation += 1
	_observer.close()
	_epoch = -1
	_reported_draft = null
	_resource_cursor = -1
	_checked_revision = -1
	_views_behind = false
	record_sync.reset(-1)
	_present({})


## `advance_view(projection, refresh_workbenches)` moves the editor's revision
## without replacing drafts.
func initialize(read_bridge: Callable, operations: ProvidenceEditorOperation, drafts, prepare_input: Callable, read_context: Callable, refresh_external: Callable, refresh_local_resources := Callable(), notice: ProvidenceRecordSyncNotice = null, advance_view := Callable()) -> void:
	_advance_view = advance_view
	record_sync.configure(drafts)
	operations.record_sync = record_sync
	if notice != null:
		_notice = notice
		notice.bind(record_sync)
		notice.reopen_requested.connect(reopen_current)
	record_sync.stale_discarded.connect(func(): _reload_pending = true)
	_read_bridge = read_bridge
	_operations = operations
	_drafts = drafts
	_prepare_input = prepare_input
	_read_context = read_context
	_refresh_external = refresh_external
	_refresh_local_resources = refresh_local_resources


func _process(delta: float) -> void:
	if not _live():
		_observer.close()
		return
	_elapsed += delta
	if _checking or _elapsed < 0.2 or not _read_bridge.is_valid(): return
	_elapsed = 0.0
	var bridge = _read_bridge.call()
	record_sync.set_enabled(bridge.is_project_backed() and bridge.shared_session_enabled())
	record_sync.acknowledge(int(_read_context.call().revision))
	if _reload_pending and not _operations.busy:
		_reload_pending = false
		_reload_current()
		return
	if not bridge.is_project_backed() or not bridge.shared_session_enabled() or _operations.requires_reopen:
		_observer.close()
		return
	_checking = true
	await _synchronize(bridge)
	_checking = false


func _synchronize(bridge) -> void:
	if _epoch != bridge.connection_epoch():
		_epoch = bridge.connection_epoch()
		_reported_draft = null
		_resource_cursor = -1
	var epoch := _epoch
	var command_generation := _command_generation
	var response: Dictionary = await _observer.read_status(bridge, get_tree())
	if not _live() or epoch != bridge.connection_epoch() or command_generation != _command_generation or response.get("cancelled", false): return
	if not response.get("ok", false):
		_observer.close()
		_elapsed = -1.8
		failed.emit(str(response.get("error", "Connected session status is unavailable.")))
		return
	_present(response.result)
	if _operations.busy: return
	_prepare_input.call()
	var intent: Variant = response.result.get("writeIntent")
	if _resource_cursor < 0: _resource_cursor = int(response.result.get("localResourceCursor", 0))
	var changed: bool = int(response.result.revision) != int(_read_context.call().revision) or int(response.result.get("localResourceCursor", 0)) != _resource_cursor or record_sync.has_missed() or _views_behind and not _drafts.has_any_draft()
	response = await _report_draft()
	if not _live() or epoch != bridge.connection_epoch() or command_generation != _command_generation: return
	if not response.get("ok", false): failed.emit(str(response.get("error", "Native draft registration is unavailable."))); return
	if not intent is Dictionary and not changed or _operations.busy: return
	# Draft reports use the bound control connection. Only a write permit or
	# applied-state refresh leases the editing stream and exposes busy state.
	var label := "Apply connected client change" if intent is Dictionary else "Update connected editing state"
	if not _operations.begin(bridge, label): return
	if intent is Dictionary: response = await _permit_write(intent)
	if response.get("ok", false) and (changed or intent is Dictionary): response = await _refresh_if_changed()
	_guard.release(get_tree())
	if not _live(): return
	_checking = false
	_operations.finish(response)
	if not response.get("ok", false): failed.emit(str(response.get("error", "Connected session could not refresh.")))


func _report_draft() -> Dictionary:
	var report := _draft_report()
	if _reported_draft == report: return {"ok": true}
	var response: Dictionary = await _observer.report_draft(_read_bridge.call(), report, get_tree())
	if response.get("ok", false): _reported_draft = report
	return response


func _draft_report() -> Dictionary:
	var locations: Array = _drafts.draft_locations() if _drafts.has_method("draft_locations") else []
	return {"active": _drafts.has_any_draft(), "locations": locations}


func _permit_write(intent: Dictionary) -> Dictionary:
	# Freeze all native windows before flushing deferred controls and checking
	# drafts. Retain the lease until that exact write settles or its permit expires.
	_guard.freeze(get_tree())
	await get_tree().process_frame
	if not _live(): return {"ok": false, "cancelled": true}
	_prepare_input.call()
	var response: Dictionary = await _report_draft()
	if not response.get("ok", false) or _drafts.has_any_draft(): return response
	response = await _operations.request("session.write-permit", {"token": intent.token, "revision": int(intent.revision), "inputFrozen": true})
	var deadline := Time.get_ticks_msec() + 17000
	while response.get("ok", false) and Time.get_ticks_msec() < deadline:
		response = await _operations.request("session.collaboration")
		if not response.get("ok", false): break
		_present(response.result)
		# A refused write settles without a revision; the next request's intent
		# is a new question for the next synchronization, not this lease.
		var pending: Variant = response.result.get("writeIntent")
		if not pending is Dictionary or pending.get("token") != intent.get("token"): break
		await get_tree().create_timer(0.05).timeout
	return response


func _refresh_if_changed() -> Dictionary:
	var response: Dictionary = await _operations.request("session.describe")
	if not response.get("ok", false) or not _live(): return response
	var summary: Dictionary = response.result
	var behind := int(summary.revision) != int(_read_context.call().revision) or record_sync.has_missed()
	var project_changed := behind or _views_behind
	var resources_changed := int(summary.get("localResourceCursor", 0)) != _resource_cursor
	if not project_changed and not resources_changed: return response
	# If a client changed while a dirty document was disconnected, leave its
	# draft and invalidation intact. Never replace it with an incoming projection;
	# a draft whose record changed is stale until Reopen or Revert.
	if _drafts.has_any_draft():
		if behind and (int(summary.revision) != _checked_revision or record_sync.has_missed()):
			_checked_revision = int(summary.revision)
			await _catch_up_with_drafts(summary)
			external_change.emit(summary)
		return {"ok": true, "draftKept": true}
	if project_changed: response = await _refresh_named(summary)
	if response.get("ok", false) and resources_changed and _refresh_local_resources.is_valid():
		response = await _refresh_local_resources.call(_operations)
	if response.get("ok", false) and not response.get("draftKept", false): _resource_cursor = int(summary.get("localResourceCursor", 0))
	return response


## Refreshes the views for another client's change and names the open record it
## touched, if any, in the shared footer.
func _refresh_named(summary: Dictionary) -> Dictionary:
	var changes := await _changes_since()
	var touched := record_sync.observe_external(changes, true) if not changes.is_empty() else []
	var response: Dictionary = await _refresh_external.call(summary, _operations)
	if response.get("ok", false): _views_behind = false
	if response.get("ok", false) and not touched.is_empty() and _notice != null:
		_notice.note("Another client changed %s · refreshed to revision %d." % [", ".join(touched), int(summary.revision)])
	return response


## Drafts stay while another client's change arrives, but the editor moves to
## the session's revision so later requests are current. Drafts whose record
## changed turn stale; the views refresh once the drafts are gone.
func _catch_up_with_drafts(summary: Dictionary) -> void:
	var changes := await _changes_since()
	if changes.is_empty(): return
	record_sync.observe_external(changes, false)
	if not _advance_view.is_valid(): return
	_views_behind = true
	var partial: bool = changes.get("truncated", false) or not changes.get("complete", false)
	_advance_view.call({"revision": int(changes.revision), "changedEntities": changes.get("changedEntities", []), "truncated": partial,
		"canUndo": summary.get("canUndo", false), "canRedo": summary.get("canRedo", false)}, false)


## Changes since the editor's revision, or since a local result skipped some.
func _changes_since() -> Dictionary:
	var missed := record_sync.take_missed()
	var since := int(missed.get("since", _read_context.call().revision))
	var response: Dictionary = await _operations.request("record.changes-since", {"sinceRevision": since})
	if not response.get("ok", false) or not _live(): return {}
	var changes: Dictionary = response.result
	changes.own = missed.get("own", [])
	return changes


## Discards the current draft and loads its record as it is now. Revert in a
## workbench footer discards a stale draft too, and its record reloads the same way.
func reopen_current() -> void:
	_reload_pending = false
	_drafts.discard()
	await _reload_current()


func _reload_current() -> void:
	if not _operations.begin(_read_bridge.call(), "Reopen record"): return
	var response: Dictionary = await _operations.request("session.describe")
	if response.get("ok", false): response = await _refresh_named(response.result)
	if _live(): _operations.finish(response)
	if _notice != null: _notice.present()
	if not response.get("ok", false): failed.emit(str(response.get("error", "The record could not be reopened.")))


func command(method: String, params: Dictionary = {}) -> Dictionary:
	if _operations.busy: return {"ok": false, "busy": true, "error": "Wait for the current operation to finish."}
	var bridge = _read_bridge.call()
	if not bridge.is_project_backed() or not bridge.shared_session_enabled(): return {"ok": false, "error": "Open a project with shared sessions enabled."}
	if not _operations.begin(bridge, "Update connected clients"): return {"ok": false, "busy": true}
	_command_generation += 1
	var response: Dictionary = await _operations.request(method, params)
	_operations.finish(response)
	if response.get("ok", false): _present(response.result)
	return response


func _present(projection: Dictionary) -> void:
	if not _live(): return
	state = projection
	state_changed.emit(state)


func _live() -> bool:
	if not is_inside_tree(): return false
	var node: Node = self
	while node != null:
		if node.is_queued_for_deletion(): return false
		node = node.get_parent()
	return true


func _exit_tree() -> void:
	_observer.close()
	_guard.release(get_tree())
