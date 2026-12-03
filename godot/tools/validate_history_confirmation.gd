extends SceneTree
## Undo and Redo name their step, and ask before reverting a step another
## client or an earlier session made; Cancel is the default and sends nothing.

const Operation = preload("res://src/editor_operation.gd")
const History = preload("res://src/history_controller.gd")
const Workspace = preload("res://src/history_workspace.gd")
const StepText = preload("res://src/history_step_text.gd")
const SessionView = preload("res://src/session_projection.gd")

const FOREIGN := {"direction": "undo", "label": "MCP: build Wyrm Barrow scripts (12 changes)", "clientKind": "mcp", "origin": "other-client", "own": false}
const OWN := {"direction": "undo", "label": "Apply Action Point 2", "clientKind": "native", "origin": "this-client", "own": true}

class ScriptedBridge extends "res://src/native_bridge.gd":
	var responses: Array = []
	var calls: Array = []
	func _request(method: String, params: Dictionary) -> Dictionary:
		calls.append({"method": method, "params": params})
		return responses.pop_front() if not responses.is_empty() else {"ok": false, "error": "unexpected request"}

class FakeSession extends RefCounted:
	var revision := 7
	var applied: Array = []
	func apply(projection: Dictionary, _refresh := true) -> void:
		applied.append(projection)
		revision = int(projection.get("revision", revision))

class FakeDocuments extends RefCounted:
	func identity_for_tab(_tab: int) -> String: return "maps.land"
	func controller(_route: String): return null

class FakePresentation extends RefCounted:
	func refresh_current() -> void: pass

var _failed := false
var _operation: Operation
var _bridge := ScriptedBridge.new()
var _session := FakeSession.new()
var _workspace := Workspace.new()
var _status := ""


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_operation = Operation.new()
	root.add_child(_operation)
	var tabs := TabContainer.new()
	tabs.add_child(Control.new())
	root.add_child(tabs)
	var history = History.new()
	history.operations = _operation
	_workspace.initialize(history, _session, _operation, tabs, FakeDocuments.new(), null, FakePresentation.new(), func(): return _bridge)
	history.refresh_visible = func(_projection): return {"ok": true}
	_workspace.status_changed.connect(func(message: String): _status = message)
	await process_frame
	_check(_workspace.confirmation.get_parent() == tabs and not _workspace.confirmation.visible, "The confirmation dialog was not owned or started visible")
	await _cancelled_foreign_undo()
	await _confirmed_foreign_undo()
	await _own_undo_without_asking()
	_hints()
	_bridge.stop()
	_workspace.dispose()
	_operation.free()
	await process_frame
	if not _failed: print("PROVIDENCE_HISTORY_CONFIRMATION_OK cancel=default confirm=explicit own=silent hints=named")
	quit(1 if _failed else 0)


func _refusal(step: Dictionary) -> Dictionary:
	return {"ok": false, "error": "history-confirmation-required: " + StepText.question("undo", step),
		"errorDetail": {"code": "history-confirmation-required", "step": step}}


func _answer(confirm: bool) -> void:
	var dialog: ConfirmationDialog = _workspace.confirmation
	while not dialog.visible: await process_frame
	_check(dialog.dialog_text.begins_with("Undo 'MCP: build Wyrm Barrow scripts (12 changes)' made by another client?"), "The dialog did not name the step and its origin: " + dialog.dialog_text)
	_check(dialog.get_cancel_button().has_focus(), "Cancel was not the default button")
	_check(not _operation.busy, "The editor stayed busy while asking")
	(dialog.get_ok_button() if confirm else dialog.get_cancel_button()).pressed.emit()


func _cancelled_foreign_undo() -> void:
	_bridge.responses = [_refusal(FOREIGN)]
	_answer.call_deferred(false)
	var response: Dictionary = await _workspace.execute("undo")
	_check(response.get("cancelled", false), "Cancel applied or failed the step")
	_check(_bridge.calls.size() == 1 and not _bridge.calls[0].params.has("confirmOtherClient"), "An unconfirmed request carried the confirmation")
	_check(_session.applied.is_empty() and _session.revision == 7, "A cancelled Undo changed the view")
	_check(_status == "Undo canceled · 'MCP: build Wyrm Barrow scripts (12 changes)' was kept", "Cancel status was " + _status)


func _confirmed_foreign_undo() -> void:
	_bridge.calls.clear()
	_bridge.responses = [_refusal(FOREIGN), {"ok": true, "result": {"revision": 8, "canUndo": true, "canRedo": true, "historyStep": FOREIGN}}]
	_answer.call_deferred(true)
	var response: Dictionary = await _workspace.execute("undo")
	_check(response.get("ok", false), "A confirmed Undo failed")
	_check(_bridge.calls.size() == 2, "Confirmation did not send exactly one retry")
	var retry: Dictionary = _bridge.calls[1].params
	_check(retry.get("confirmOtherClient", false) and int(retry.expectedRevision) == 7, "The retry was unconfirmed or rebased: %s" % retry)
	_check(_status == "Undid: MCP: build Wyrm Barrow scripts (12 changes)", "Confirmed status was " + _status)


func _own_undo_without_asking() -> void:
	_bridge.calls.clear()
	_bridge.responses = [{"ok": true, "result": {"revision": 9, "canUndo": true, "canRedo": true, "historyStep": OWN}}]
	await _workspace.execute("undo")
	_check(_bridge.calls.size() == 1 and not _workspace.confirmation.visible, "An own step asked for confirmation")
	_check(_status == "Undid: Apply Action Point 2", "Own status was " + _status)


func _hints() -> void:
	_check(StepText.hint("undo", OWN, "Undo document change") == "Undo Apply Action Point 2", "Own hint")
	_check(StepText.hint("redo", {"label": "Apply Map 1", "origin": "earlier-session", "own": false}, "") == "Redo Apply Map 1 (made in an earlier session)", "Earlier-session hint")
	_check(StepText.hint("undo", {}, "Undo document change") == "Undo document change", "Unknown steps keep the generic hint")
	var view := SessionView.new()
	view._take_steps({"undoStep": FOREIGN, "redoStep": null})
	_check(view.undo_step.label == FOREIGN.label and view.redo_step.is_empty(), "The session view lost the next steps")
	view._take_steps({"canUndo": true})
	_check(view.undo_step.is_empty(), "A projection without steps kept a stale step")
	view.free()


func _check(condition: bool, message: String) -> void:
	if condition: return
	_failed = true
	push_error("PROVIDENCE_HISTORY_CONFIRMATION_FAILED " + message)
