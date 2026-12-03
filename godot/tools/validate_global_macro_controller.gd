extends SceneTree

const Owner = preload("res://src/global_macro_controller.gd")
const Drafts = preload("res://src/editor_draft_apply.gd")

class Bridge extends "res://src/native_bridge.gd":
	var revision := 0
	var targets := {"start": null, "death": null, "quit": null, "shop": null, "temple": null}
	var fail_method := ""
	var unknown := false
	var calls: Array = []
	var named := ""
	var residue := false
	var deleted: Array = []
	func _request(method: String, params: Dictionary) -> Dictionary:
		OS.delay_msec(25)
		calls.append(method)
		if method == fail_method: return {"ok": false, "outcomeUnknown": unknown, "error": "Controlled rejection"}
		if method == "global-macro.open":
			var hooks: Array = []
			for hook in targets: hooks.append({"hook": hook, "targetNativeId": targets[hook]})
			var scripts: Array = []
			for id in range(1, 10): scripts.append({"nativeId":id, "identity":"extra-action-point:%d" % id, "descriptor":"Test XAP", "steps":[]})
			return {"ok": true, "result": {"hooks": hooks, "revision": revision, "assignedScripts":scripts}}
		if method == "global-macro.update-all":
			assert(params.expectedRevision == revision)
			for hook in params.hooks: targets[hook] = null if params.hooks[hook] == null else str(params.hooks[hook]).get_slice(":", 1).to_int()
			revision += 1
			return {"ok": true, "result": {"revision": revision, "changedEntities": ["project"]}}
		if method == "extra-action-point.list":
			var rows: Array = []
			for id in [12, 13]: rows.append({"nativeId": id, "usedBy": 0, "populatedActions": 0, "enhancedSteps": 0, "descriptor": named if id == 13 else ""})
			return {"ok": true, "result": {"items": rows, "total": rows.size(), "offset": 0, "revision": revision}}
		if method == "extra-action-point.open":
			return {"ok": true, "result": {"extraActionPoint": {"identity": params.identity, "classicDoorId": 0, "postActionLevel": 0,
				"postActionX": 0, "postActionY": 0, "chancePercent": 40.0 if residue else 100.0}}}
		if method == "extra-action-point.delete":
			assert(params.confirmed == true)
			deleted.append(params.source)
			return {"ok": true, "result": {"revision": revision, "changedEntities": [params.source]}}
		return {"ok": false, "error": "Unexpected request"}

var _bridge := Bridge.new()
var _view: Control
var _controller := Owner.new()
var _operations := ProvidenceEditorOperation.new()
var _drafts := Drafts.new()
var _pending: Dictionary = {}
var _frames := 0
var _projections := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	root.add_child(_operations)
	var tabs := TabContainer.new()
	_view = load("res://src/global_macro_editor.tscn").instantiate()
	tabs.add_child(_view)
	root.add_child(tabs)
	_drafts.initialize(tabs, _accept, func(): return null)
	_controller.initialize(_view, _operations, func(): return {"revision": _bridge.revision}, _drafts.accept)
	_controller.projection_applied.connect(func(_result): _projections += 1)
	_controller.attach_session(_bridge)
	process_frame.connect(func(): _frames += 1)
	assert((await _controller.reload()).ok and _frames > 2)
	assert(_operations.begin(_bridge, "Undo"))
	var refreshed: Dictionary = await _controller.reload(_operations)
	assert(refreshed.ok and _operations.busy)
	_operations.finish(refreshed)
	await _check_atomic_hooks()
	await _check_late_typing()
	await _check_failures()
	await _check_lifetimes()
	await _check_delete_offer()
	_controller.dispose()
	_bridge.stop()
	tabs.free()
	_operations.free()
	print("PROVIDENCE_GLOBAL_MACRO_CONTROLLER_OK five-hooks atomic-apply late-typing acknowledged-baseline read-failure borrowed-history unknown teardown")
	quit()


func _set_target(hook: String, target: int) -> void:
	_view.set_draft_target(hook, target)


func _check_atomic_hooks() -> void:
	_set_target("start", 2)
	_set_target("death", 3)
	assert((await _controller.reload()).get("draftKept", false))
	assert((await _drafts.commit()).ok)
	assert(_bridge.revision == 1 and _bridge.targets.start == 2 and _bridge.targets.death == 3)
	assert(not _view.has_unapplied_changes())


func _check_late_typing() -> void:
	_set_target("start", 4)
	call("_start_apply")
	assert(_operations.busy)
	_set_target("start", 5)
	_set_target("shop", 6)
	await _operations.completed
	await process_frame
	assert(_pending.get("partlyApplied", false) and _bridge.targets.start == 4)
	assert(_view.read_state().start == 5 and _view.read_state().shop == 6)
	_view.discard_draft()
	assert(_view.read_state().start == 4 and _view.read_state().shop == null)


func _check_failures() -> void:
	_set_target("quit", 7)
	_bridge.fail_method = "global-macro.update-all"
	var revision := _bridge.revision
	assert(not (await _drafts.commit()).ok and _bridge.revision == revision)
	assert(_view.read_state().quit == 7 and _view.has_unapplied_changes())
	_bridge.fail_method = "global-macro.open"
	assert((await _drafts.commit()).ok and not _view.has_unapplied_changes())
	assert(_bridge.targets.quit == 7 and _bridge.revision == revision + 1)
	_bridge.fail_method = "global-macro.update-all"
	_bridge.unknown = true
	_set_target("temple", 8)
	assert(not (await _drafts.commit()).ok and _operations.requires_reopen)
	var count := _bridge.calls.size()
	assert(not (await _drafts.commit()).ok and _bridge.calls.size() == count)
	_bridge.stop()
	_operations.reset_session()
	_bridge.fail_method = ""
	_bridge.unknown = false
	_controller.attach_session(_bridge)
	assert((await _controller.reload()).ok)


func _check_lifetimes() -> void:
	call("_start_reload")
	assert(_operations.busy)
	assert((await _controller.reload()).get("busy", false))
	_set_target("temple", 9)
	await _operations.completed
	await process_frame
	assert(_pending.get("draftKept", false) and _view.read_state().temple == 9)
	_view.discard_draft()
	call("_start_reload")
	_controller.teardown()
	await _operations.completed
	await process_frame
	assert(_pending.get("connectionChanged", false) and _view.read_state().start == null)
	assert(_projections == 3)


# A record + New made is offered for deletion after Revert only while no hook
# names it, and only the confirmation dialog deletes it, after a fresh read.
func _check_delete_offer() -> void:
	_controller.attach_session(_bridge)
	assert((await _controller.reload()).ok)
	var offers: HBoxContainer = _view.get_node("%DeleteOffers")
	var dialog: ConfirmationDialog = _view.get_node("%DeleteConfirm")
	_view.accept_created("quit", 12, "")
	_view.accept_created("shop", 13, "")
	_view.discard_draft()
	await process_frame
	var labels := offers.get_children().filter(func(child): return not child.is_queued_for_deletion()).map(func(button): return button.text)
	assert(offers.visible and labels == ["Delete Extra Action Point 012…", "Delete Extra Action Point 013…"], str(labels))
	var kept: Button = offers.get_child(0)
	_view._render()
	assert(offers.get_child(0) == kept and is_instance_valid(kept), "A render keeps the offer buttons, and their focus")
	_set_target("quit", 12)
	assert((await _drafts.commit()).ok)
	assert(not offers.visible, "Assigning and applying the record withdraws its offer")
	_view.discard_draft()
	_view.accept_created("shop", 13, "")
	_view.discard_draft()
	_bridge.named = "Crown safe return"
	_view.delete_created_requested.emit(13)
	await _operations.completed
	await process_frame
	assert(not dialog.visible and _bridge.deleted.is_empty(), "A record that gained a name is kept")
	_bridge.named = ""
	# The project, not just this draft, may name it; the adapter sends its number as a float.
	_bridge.targets.temple = 13.0
	assert(not await _offer_kept(13), "A record an applied hook names is kept")
	_bridge.targets.temple = null
	_bridge.residue = true
	assert(not await _offer_kept(13), "A record with settings is kept")
	_bridge.residue = false
	_view.accept_created("shop", 13, "")
	_view.discard_draft()
	_view.delete_created_requested.emit(13)
	await _operations.completed
	await process_frame
	assert(dialog.visible and dialog.dialog_text.contains("Extra Action Point 013") and _bridge.deleted.is_empty(), "Delete waits for the dialog")
	dialog.confirmed.emit()
	dialog.hide()
	await _operations.completed
	await process_frame
	assert(_bridge.deleted == ["extra-action-point:13"] and not offers.visible)


# Offers `id` again and asks to delete it; true when the dialog opened.
func _offer_kept(id: int) -> bool:
	_view.accept_created("shop", id, "")
	_view.discard_draft()
	_view.delete_created_requested.emit(id)
	await _operations.completed
	await process_frame
	var dialog: ConfirmationDialog = _view.get_node("%DeleteConfirm")
	return dialog.visible or not _bridge.deleted.is_empty()


func _accept(response: Dictionary) -> bool:
	return response.get("ok", false)


func _start_reload() -> void:
	_pending = await _controller.reload()


func _start_apply() -> void:
	_pending = await _drafts.commit()
