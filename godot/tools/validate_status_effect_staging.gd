extends SceneTree
## Owns the staged status-effect lifecycle against the real adapter, from a
## scenario with no effects: + New binds an existing Scenario Action offered by
## the list catalog; staged hook actions follow the effect's ID and name; Revert,
## opening another record and Cancel leave nothing behind; Apply and the shell
## guard's Apply-and-continue create the effect and its hook actions together.

const EditorScene = preload("res://src/status_effect_editor.tscn")
const StatusEffectView = preload("res://src/status_effect_editor.gd")
const Controller = preload("res://src/status_effect_controller.gd")
const DraftNavigation = preload("res://src/draft_navigation.gd")
const DraftApply = preload("res://src/editor_draft_apply.gd")

var _bridge := ProvidenceNativeBridge.new("user://validate-status-effect-staging-unused.cfg")
var _operations := ProvidenceEditorOperation.new()
var _view: StatusEffectView
var _controller := Controller.new()
var _drafts := DraftApply.new()
var _guard := DraftNavigation.new()
var _dialog := ConfirmationDialog.new()
var _revision := 0
var _errors: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for key in ["providence/application_library_root", "providence/reference_catalog_root"]:
		var val := str(ProjectSettings.get_setting(key, ""))
		if not val.is_empty() and not DirAccess.dir_exists_absolute(val): ProjectSettings.set_setting(key, "")
	await _start()
	await _first_effect_binds_existing_action()
	await _staged_actions_follow_the_effect_and_revert_cleanly()
	await _guard_cancel_and_apply_and_continue()
	assert(_errors.is_empty(), "Unexpected errors: " + str(_errors))
	_controller.dispose()
	_bridge.stop()
	root.remove_child(_dialog)
	_dialog.free()
	_operations.free()
	print("PROVIDENCE_STATUS_EFFECT_STAGING_OK empty-scenario-bind follow-effect revert switch cancel guard-apply")
	quit(0)


func _start() -> void:
	root.add_child(_operations)
	var tabs := TabContainer.new()
	root.add_child(tabs)
	_view = EditorScene.instantiate()
	tabs.add_child(_view)
	root.add_child(_dialog)
	await process_frame
	var started := _bridge.start_demo()
	assert(bool(started.get("ok", false)), "Adapter failed to start: " + str(started))
	_revision = int((started.get("result", {}) as Dictionary).get("revision", 0))
	_drafts.initialize(tabs, func(_resp): return true, func(): return null)
	_guard.initialize(_dialog, _drafts, _operations, func(): return null, func(): pass, func(): return _view)
	_guard.failed.connect(func(msg): _errors.append(msg))
	_view.navigation_requested.connect(func(action: Callable, destination: String): await _guard.request(action, destination))
	_controller.initialize(_view, _operations, func(): return {"revision": _revision}, func(): return _bridge,
		func(_resp): return true,
		func(resp):
			if bool(resp.get("ok", false)): _revision = int((resp.get("result", {}) as Dictionary).get("revision", _revision))
			return _drafts.accept(resp))
	_controller.failed.connect(func(msg): _errors.append(msg))
	_controller.attach_session(_bridge)
	await _controller.reload()
	assert(bool((await _controller.switch_authoring_target("rebuilt-enhanced")).get("ok", false)))
	# An Instant rule-modifier action: the kind a status-effect hook may bind.
	var seeded: Dictionary = _bridge.request("scenario-action.apply-outline", {"expectedRevision": _revision, "create": true,
		"action": {"id": "bear_roar_applied", "name": "Bear roar", "description": "", "visibility": "public",
			"category": "story", "parameters": [], "returnType": "void", "allowedContexts": ["rule-modifier"], "body": []}})
	assert(bool(seeded.get("ok", false)), "Seed action failed: " + str(seeded))
	_revision = int(seeded.result.revision)
	await _controller.reload()


# The scenario has no effects, so nothing is open: the picker's choices and the
# taken IDs come from the list catalog.
func _first_effect_binds_existing_action() -> void:
	assert(_view._list.summaries.is_empty() and _view.current_effect_id().is_empty())
	assert(_view._catalog_action_names.size() == 1, "the list catalog names the seeded action")
	_view.create_new_effect()
	await _wait_idle()
	assert(_view.is_copy_pending() and "bear_roar_applied" in _view._drawer.action_ids(), str(_view._drawer.action_ids()))
	_view._drawer._pending.append("onApply")
	_view._drawer._render_hooks()
	_choose(_view._drawer.hook_picker("onApply"), "bear_roar_applied")
	await _wait_idle()
	assert(_view.can_apply_draft(), "an existing action satisfies the hook check")
	await _view.commit_selected()
	await _wait_idle()
	assert(_view._list.summaries.size() == 1 and not _view.has_unapplied_changes())
	assert(_view._drawer._hooks.get("onApply", "") == "bear_roar_applied")
	assert(_action_count() == 1, "binding an existing action creates none")


func _staged_actions_follow_the_effect_and_revert_cleanly() -> void:
	var first_id := _view.current_effect_id()
	_view.create_new_effect()
	await _wait_idle()
	_view.stage_hook_action("onExpire")
	_type("%NameInput", "Frost Ward")
	_type("%IdInput", "frost_ward")
	await _wait_idle()
	assert(_view._draft_effect.hooks.get("onExpire", "") == "frost_ward_on_expire", str(_view._draft_effect.hooks))
	assert(_view._drawer._names.get("frost_ward_on_expire", "") == "Frost Ward · On expire")
	assert(_view._new_actions().size() == 1 and _view._new_actions()[0].id == "frost_ward_on_expire")

	_view.discard_draft()
	await _wait_idle()
	assert(_view.current_effect_id() == first_id and not _view.has_unapplied_changes())
	assert(_action_count() == 1, "Revert creates no action")
	assert(not "frost_ward_on_expire" in _view._drawer.action_ids())

	# Opening another record through the guard and discarding drops the staged action too.
	_view.create_new_effect()
	await _wait_idle()
	_view.stage_hook_action("onExpire")
	_view._list.effect_selected.emit(first_id)
	await process_frame
	assert(_dialog.visible, "an unapplied new effect asks before switching")
	_dialog.custom_action.emit(&"discard")
	await _wait_idle()
	assert(_view.current_effect_id() == first_id and not _view.is_copy_pending())
	assert(_action_count() == 1 and _view._list.summaries.size() == 1)


func _guard_cancel_and_apply_and_continue() -> void:
	var first_id := _view.current_effect_id()
	_view.create_new_effect()
	await _wait_idle()
	_type("%NameInput", "Ember Veil")
	_type("%IdInput", "ember_veil")
	_view.stage_hook_action("onTurnStart")
	await _wait_idle()

	# Cancel keeps the draft and exactly one highlighted row: the pending one.
	_row_for(first_id).pressed.emit()
	await process_frame
	assert(_dialog.visible)
	_dialog.canceled.emit()
	_dialog.hide()
	await process_frame
	var pressed := _view.get_node("%EffectsList").get_children().filter(func(row): return row is Button and row.button_pressed)
	assert(pressed.size() == 1 and _is_pending_row(pressed[0]) and _view.is_copy_pending(), "one highlighted row after Cancel")

	# Apply-and-continue creates the effect and its hook action, then opens the destination.
	_row_for(first_id).pressed.emit()
	await process_frame
	await _guard.apply_and_continue()
	await _wait_idle()
	assert(_view.current_effect_id() == first_id and not _view.has_unapplied_changes(), "continued to the destination")
	assert(_view._list.summaries.size() == 2 and _view._list.ids().has("ember_veil"))
	assert(_view._catalog_action_names.get("ember_veil_on_turn_start", "") == "Ember Veil · On turn start")
	assert(_action_count() == 2, "Apply created exactly the one staged action")


# The applied row of `effect_id`; the pending row is told apart by its tooltip.
func _row_for(effect_id: String) -> Button:
	var name := ""
	for summary in _view._list.summaries:
		if str(summary.id) == effect_id: name = str(summary.name)
	for row in _view.get_node("%EffectsList").get_children():
		if row is Button and not _is_pending_row(row) and row.get_child(0).get_child(0).text == name: return row
	return null


static func _is_pending_row(row: Button) -> bool:
	return row.tooltip_text.begins_with("New, unapplied")


func _type(node: String, text: String) -> void:
	var input: LineEdit = _view._identity.get_node(node)
	input.text = text
	input.text_changed.emit(text)


func _choose(picker: OptionButton, action_id: String) -> void:
	for index in picker.item_count:
		if str(picker.get_item_metadata(index)) == action_id:
			picker.select(index)
			picker.item_selected.emit(index)
			return
	assert(false, "%s is not offered" % action_id)


# Asks the adapter, not the view's last catalog, how many Scenario Actions exist.
func _action_count() -> int:
	var listed: Dictionary = _bridge.request("status-effect.list", {"offset": 0, "limit": 1})
	assert(bool(listed.get("ok", false)), str(listed))
	return (listed.result.catalog.actionNames as Dictionary).size()


func _wait_idle() -> void:
	for _i in 12:
		await process_frame
		await _operations.wait_until_idle()
