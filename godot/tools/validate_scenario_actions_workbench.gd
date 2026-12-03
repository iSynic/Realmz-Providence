extends SceneTree
## End-to-end headless validation of `scenario_action_editor.tscn` +
## `scenario_action_controller.gd` + `scenario_action_outline_tree.gd` +
## `scenario_action_drawer.gd` against the real `providence-native-adapter`.

const EditorScene = preload("res://src/scenario_action_editor.tscn")
const ScenarioActionView = preload("res://src/scenario_action_editor.gd")
const Controller = preload("res://src/scenario_action_controller.gd")

var _bridge := ProvidenceNativeBridge.new("user://validate-scenario-actions-unused.cfg")
var _operations := ProvidenceEditorOperation.new()
var _view: ScenarioActionView
var _controller := Controller.new()
var _revision := 0
var _errors: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for key in ["providence/application_library_root", "providence/reference_catalog_root"]:
		var val := str(ProjectSettings.get_setting(key, ""))
		if not val.is_empty() and not DirAccess.dir_exists_absolute(val):
			ProjectSettings.set_setting(key, "")
	root.add_child(_operations)
	_view = EditorScene.instantiate()
	root.add_child(_view)
	await process_frame

	var started := _bridge.start_demo()
	assert(bool(started.get("ok", false)), "Adapter failed to start: " + str(started))
	_revision = int((started.get("result", {}) as Dictionary).get("revision", 0))

	_controller.initialize(
		_view,
		_operations,
		func(): return {"revision": _revision},
		func(_resp): return true,
		func(resp):
			if bool(resp.get("ok", false)):
				_revision = int((resp.get("result", {}) as Dictionary).get("revision", _revision))
			return true
	)
	_controller.failed.connect(func(msg): _errors.append(msg))
	_controller.attach_session(_bridge)

	# 1. Initial load: Classic Compatible target guard visible, workspace hidden
	var loaded := await _controller.reload()
	assert(bool(loaded.get("ok", false)), "Initial reload failed: " + str(loaded))
	assert(_controller.authoring_target() == "classic-compatible")
	assert(_view.get_node("%TargetGuardPanel").visible)
	assert(not _view.get_node("%AuthoringWorkspace").visible)

	# 2. Switch to Rebuilt Enhanced via real adapter command
	var switched := await _controller.set_authoring_target("rebuilt-enhanced")
	assert(bool(switched.get("ok", false)), "Target switch failed: " + str(switched))
	assert(_controller.authoring_target() == "rebuilt-enhanced")
	assert(not _view.get_node("%TargetGuardPanel").visible)
	assert(_view.get_node("%AuthoringWorkspace").visible)
	assert(_view.get_node("%RightDrawer")._operations.size() == 57, "Expected 57 shipped Phase 2+3 Rebuilt host operations, got " + str(_view.get_node("%RightDrawer")._operations.size()))

	# 3. Create Persistent Variable via real adapter
	_view.get_node("%VarNameInput").text = "shrine_paid"
	_view.get_node("%VarDefaultInput").text = "false"
	_view.get_node("%SaveVarButton").pressed.emit()
	await _wait_idle()
	assert(_view.get_node("%VariablesTitle").text == "PERSISTENT VARIABLES · 1")

	# 4. Create Scenario Action via + New -> Outline & Code populated
	_view.get_node("%NewActionButton").pressed.emit()
	await _wait_idle()
	assert(_view.selected_identity() == "scenario_action_1", "Got id: " + _view.selected_identity())
	assert(_view.get_node("%CodeEditor").text.contains("func scenario_action_1"), "Got code: " + _view.get_node("%CodeEditor").text)

	# 5. Submit invalid GDScript code -> compile error surfaced, snapshot unchanged
	var rev_before_err := _revision
	_view.get_node("%CodeEditor").text = "func shrine_toll_gate() -> void:\n    grant_item(\"lead\", Item.nonexistent_xyz, true)\n"
	_view._on_code_changed()
	_view.commit_selected()
	await _wait_idle()
	assert(_revision == rev_before_err, "Compile error must not advance revision")
	assert(_view.get_node("%ProblemsLabel").text.contains("issue"))
	# The footer is the one status line; checked issues hold Apply until the author edits.
	assert(_view.get_node("%DraftState").text.begins_with("● ") and _view.get_node("%DraftState").text.contains(" issue"), _view.get_node("%DraftState").text)
	assert(_view.get_node("%ApplyButton").disabled and _view.get_node("%GoToIssue").visible)
	assert(not _view.get_node("%StatusBadgeLabel").visible)

	# 6. Submit valid branching GDScript -> Outline syncs 1:1 with parsed AST
	var valid_code := "@persistent var shrine_paid: bool = false\n\nfunc shrine_toll_gate(toll: int) -> void:\n    if not shrine_paid:\n        show_text(\"The brass shrine gate is sealed.\")\n        match choose(\"What do you do?\", [\"Pay toll\", \"Leave\"]):\n            \"Pay toll\":\n                var paid: bool = take_gold(toll)\n                if paid:\n                    shrine_paid = true\n            \"Leave\":\n                return\n"
	_view.get_node("%CodeEditor").text = valid_code
	_view._on_code_changed()
	_view.commit_selected()
	await _wait_idle()
	assert(_revision > rev_before_err, "Expected valid code apply, got: " + _view.get_node("%ProblemsLabel").text)
	assert(_view.selected_identity() == "shrine_toll_gate", "Got id: " + _view.selected_identity())
	assert(_view.get_node("%OutlineTree").current_body().size() == 1)
	assert(str((_view.get_node("%OutlineTree").current_body()[0] as Dictionary).get("kind", "")) == "if")
	assert(_view.get_node("%ProblemsLabel").text.contains("0 issues"))

	# 7. Mutate via Outline (+ Add Step) and apply -> Code View round-trips!
	_view.get_node("%OutlineTree").append_template_step("return")
	assert(_view.has_unapplied_changes())
	_view.commit_selected()
	await _wait_idle()
	assert(not _view.has_unapplied_changes(), "Still dirty! Errors: " + str(_errors))
	assert(_view.get_node("%OutlineTree").current_body().size() == 2)
	assert(_view.get_node("%CodeEditor").text.contains("return"))

	# 8. Drawer collapse & Uses/Step tabs
	_view.get_node("%ToggleDrawerButton").button_pressed = false
	assert(not _view.get_node("%RightDrawer").visible)
	_view.get_node("%ToggleDrawerButton").button_pressed = true
	assert(_view.get_node("%RightDrawer").visible)
	_view.get_node("%RightDrawer").show_tab("uses")
	_view.get_node("%RightDrawer").show_tab("step")
	_view.get_node("%RightDrawer").show_tab("commands")

	# 9. Clean teardown
	assert(_errors.is_empty(), "Unexpected errors: " + str(_errors))
	_controller.dispose()
	_bridge.stop()
	_view.free()
	_operations.free()
	print("PROVIDENCE_SCENARIO_ACTIONS_WORKBENCH_OK target-guard host-catalog=57 state-vars code-diagnostics outline-roundtrip drawer")
	quit()


func _wait_idle() -> void:
	for _i in 6:
		await process_frame
		await _operations.wait_until_idle()
