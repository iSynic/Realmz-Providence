extends SceneTree
## End-to-end headless validation of Rebuilt Enhanced timelines mounted in
## Extra Action Points (`scripts.macros`), Simple Encounters (`encounters.simple`),
## Complex Encounters (`encounters.complex`), context filtering (`action` vs
## `encounter`), and Outline `+ Param` authoring against the real native adapter.

const XapScene = preload("res://src/extra_action_point_editor.tscn")
const SimpleScene = preload("res://src/simple_encounter_editor.tscn")
const ComplexScene = preload("res://src/complex_encounter_editor.tscn")
const ActionEditorScene = preload("res://src/scenario_action_editor.tscn")
const EnhancedPanelScript = preload("res://src/enhanced_timeline_panel.gd")
const EnhancedResultsScript = preload("res://src/encounter_enhanced_results.gd")

var _bridge := ProvidenceNativeBridge.new("user://validate-enhanced-xap-encounters-unused.cfg")
var _revision := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for key in ["providence/application_library_root", "providence/reference_catalog_root"]:
		var val := str(ProjectSettings.get_setting(key, ""))
		if not val.is_empty() and not DirAccess.dir_exists_absolute(val):
			ProjectSettings.set_setting(key, "")
	var started := _bridge.start_demo()
	assert(bool(started.get("ok", false)), "Adapter failed to start: " + str(started))
	_revision = int((started.get("result", {}) as Dictionary).get("revision", 0))

	# 1. Switch target to Rebuilt Enhanced and author action-only, encounter-only, both, and private actions
	var sw := _bridge.request("authoring-target.set", {"expectedRevision": _revision, "target": "rebuilt-enhanced"})
	assert(bool(sw.get("ok", false)), "authoring-target.set failed: " + str(sw))
	_revision = int((sw.result as Dictionary).revision)

	for spec in [
		{"id": "action_only_bell", "name": "Action Bell", "visibility": "public", "allowedContexts": ["action"]},
		{"id": "encounter_only_riddle", "name": "Encounter Riddle", "visibility": "public", "allowedContexts": ["encounter"]},
		{"id": "shrine_toll_gate", "name": "Shrine Toll Gate", "visibility": "public", "allowedContexts": ["action", "encounter"]},
		{"id": "_secret_helper", "name": "Secret Helper", "visibility": "private", "allowedContexts": ["action", "encounter"]},
	]:
		var up := _bridge.request("scenario-action.apply-outline", {
			"expectedRevision": _revision,
			"action": {
				"id": spec.id,
				"name": spec.name,
				"description": spec.name,
				"visibility": spec.visibility,
				"category": "story",
				"parameters": [],
				"returnType": "void",
				"allowedContexts": spec.allowedContexts,
				"body": [{"kind": "operation", "operation": "show_text",
					"arguments": {"text": {"kind": "literal", "value": {"kind": "string", "value": spec.name}}}}],
			},
		})
		assert(bool(up.get("ok", false)), "apply-outline failed for %s: %s" % [spec.id, str(up)])
		_revision = int((up.result as Dictionary).revision)

	var listed := _bridge.request("scenario-action.list", {"offset": 0, "limit": 32})
	assert(bool(listed.get("ok", false)))
	var summaries: Array = (listed.result as Dictionary).get("items", []) as Array
	assert(summaries.size() == 4, "Expected 4 actions, got: " + str(summaries.size()))

	# 2. Extra Action Point: surface swap + action-context filtering + >8 step round-trip
	var xap: ProvidenceExtraActionPointEditor = XapScene.instantiate()
	root.add_child(xap)
	await process_frame
	xap.set_document({"revision": _revision, "extraActionPoint": {"identity": "extra-action-point:1", "nativeId": 1, "actions": []}, "steps": [], "references": [], "usedBy": []})
	xap.set_enhanced_timeline_context("classic-compatible", summaries)
	assert(not xap.get_node("%EnhancedTimelinePanel").visible, "XAP EnhancedTimelinePanel must hide in Classic mode")
	assert(xap.get_node("%SemanticActionSteps").visible, "XAP Classic steps must show in Classic mode")

	xap.set_enhanced_timeline_context("rebuilt-enhanced", summaries)
	xap.set_enhanced_timeline("extra-action-point:1", null)
	var xap_panel: EnhancedPanelScript = xap.get_node("%EnhancedTimelinePanel")
	assert(xap_panel.visible, "XAP EnhancedTimelinePanel must show in Rebuilt Enhanced mode")
	assert(not xap.get_node("%SemanticActionSteps").visible, "XAP Classic steps must hide in Rebuilt Enhanced mode")
	var xap_option: OptionButton = xap_panel.get_node("%ActionOption")
	var xap_ids := _option_metadata_list(xap_option)
	assert(xap_ids.has("action_only_bell") and xap_ids.has("shrine_toll_gate"), "XAP must include action-allowed public actions: " + str(xap_ids))
	assert(not xap_ids.has("encounter_only_riddle") and not xap_ids.has("_secret_helper"), "XAP must exclude encounter-only & private actions: " + str(xap_ids))

	for _i in 8:
		xap_panel.get_node("%AddClassicStepButton").pressed.emit()
	xap_panel.get_node("%AddCallStepButton").pressed.emit()
	assert(xap_panel.step_count() == 9, "Expected 9 steps on XAP")
	_roundtrip_timeline("extra-action-point:1", xap_panel.current_timeline_payload(), 9)

	# 3. Simple Encounter: surface swap + encounter-context filtering + Result 2 (result:1) round-trip
	var simple: ProvidenceSimpleEncounterEditor = SimpleScene.instantiate()
	root.add_child(simple)
	await process_frame
	simple.set_document({"revision": _revision, "encounter": {"identity": "simple-encounter:1", "nativeId": 1, "promptMessageNativeId": 1, "canBackOut": true, "maxTimes": 1, "casteSuccess": 0, "texts": ["Go", "", "", ""], "choiceResults": [1, 0, 0, 0], "actions": []}, "steps": [], "references": []})
	simple.set_enhanced_timeline_context("classic-compatible", summaries)
	assert(simple.get_node("%ResultColumns").visible, "Simple Classic ResultColumns must show in Classic mode")
	assert(not simple.get_node("%EnhancedResultSection").visible, "Simple EnhancedResultSection must hide in Classic mode")

	simple.set_enhanced_timeline_context("rebuilt-enhanced", summaries)
	assert(not simple.get_node("%ResultColumns").visible, "Simple Classic ResultColumns must hide in Rebuilt Enhanced mode")
	var simple_enh: EnhancedResultsScript = simple.get_node("%EnhancedResultSection")
	assert(simple_enh.visible, "Simple EnhancedResultSection must show in Rebuilt Enhanced mode")
	simple.select_result(1)
	assert(simple.current_enhanced_owner_id() == "simple-encounter:1:result:1", "Expected simple-encounter:1:result:1, got: " + simple.current_enhanced_owner_id())
	var simple_panel: EnhancedPanelScript = simple_enh.timeline_panel()
	simple.set_enhanced_timeline("simple-encounter:1:result:1", null)
	var simple_ids := _option_metadata_list(simple_panel.get_node("%ActionOption"))
	assert(simple_ids.has("encounter_only_riddle") and simple_ids.has("shrine_toll_gate"), "Simple Encounter must include encounter-allowed public actions: " + str(simple_ids))
	assert(not simple_ids.has("action_only_bell") and not simple_ids.has("_secret_helper"), "Simple Encounter must exclude action-only & private actions: " + str(simple_ids))
	simple_panel.get_node("%AddCallStepButton").pressed.emit()
	_roundtrip_timeline("simple-encounter:1:result:1", simple_panel.current_timeline_payload(), 1)

	# 4. Complex Encounter: surface swap + Result 3 (result:2) round-trip
	var complex_ed: ProvidenceComplexEncounterEditor = ComplexScene.instantiate()
	root.add_child(complex_ed)
	await process_frame
	complex_ed.set_document({"revision": _revision, "encounter": {"identity": "complex-encounter:1", "nativeId": 1, "promptMessageNativeId": 1, "canBackOut": true, "maxTimes": 1, "actionResult": 3, "wordResult": 0, "groups": [0, 0, 0, 0, 0, 0, 0, 0], "spellIds": [0, 0, 0, 0, 0, 0, 0, 0, 0, 0], "spellResults": [0, 0, 0, 0, 0, 0, 0, 0, 0, 0], "itemIds": [0, 0, 0, 0, 0], "itemResults": [0, 0, 0, 0, 0], "thief": false, "casteSuccess": 0, "thiefSuccess": 0, "thiefFail": 0, "texts": ["Knock", "", "", "", "", "", "", "", ""], "actions": []}, "steps": [], "references": []})
	complex_ed.set_enhanced_timeline_context("rebuilt-enhanced", summaries)
	assert(not complex_ed.get_node("%ResultColumns").visible, "Complex Classic ResultColumns must hide in Rebuilt Enhanced mode")
	var complex_enh: EnhancedResultsScript = complex_ed.get_node("%EnhancedResultSection")
	assert(complex_enh.visible, "Complex EnhancedResultSection must show in Rebuilt Enhanced mode")
	complex_ed.select_result(2)
	assert(complex_ed.current_enhanced_owner_id() == "complex-encounter:1:result:2", "Expected complex-encounter:1:result:2")
	var complex_panel: EnhancedPanelScript = complex_enh.timeline_panel()
	complex_ed.set_enhanced_timeline("complex-encounter:1:result:2", null)
	complex_panel.get_node("%AddCallStepButton").pressed.emit()
	_roundtrip_timeline("complex-encounter:1:result:2", complex_panel.current_timeline_payload(), 1)

	# 5. Layperson + Param affordance in ScenarioActionEditor
	var editor: Control = ActionEditorScene.instantiate()
	root.add_child(editor)
	await process_frame
	editor.set_authoring_target("rebuilt-enhanced")
	var opened_doc := _bridge.request("scenario-action.open", {"id": "shrine_toll_gate"})
	assert(bool(opened_doc.get("ok", false)))
	editor.set_document(opened_doc.result as Dictionary)
	editor.get_node("%AddParamButton").pressed.emit()
	assert(editor.get_node("%ParamEditorRow").visible, "+ Param row must open")
	(editor.get_node("%ParamNameInput") as LineEdit).text = "bonus_gold"
	editor.get_node("%SaveParamButton").pressed.emit()
	assert(not editor.get_node("%ParamEditorRow").visible, "+ Param row must close after save")
	assert((editor.get_node("%ParamsLabel") as Label).text.contains("bonus_gold (int)"), "The parameters line must show the added parameter")
	assert(editor.has_unapplied_changes(), "Adding a parameter must mark outline dirty")

	xap.queue_free()
	simple.queue_free()
	complex_ed.queue_free()
	editor.queue_free()
	await process_frame
	_bridge.stop()
	print("PROVIDENCE_ENHANCED_XAP_ENCOUNTERS_OK xap simple=result:1 complex=result:2 context-filter param-ui")
	quit(0)


func _roundtrip_timeline(owner_id: String, payload: Dictionary, expected_steps: int) -> void:
	var up := _bridge.request("enhanced-timeline.upsert", {"expectedRevision": _revision, "timeline": payload})
	assert(bool(up.get("ok", false)), "enhanced-timeline.upsert failed for %s: %s" % [owner_id, str(up)])
	_revision = int((up.result as Dictionary).revision)
	var opened := _bridge.request("enhanced-timeline.open", {"ownerId": owner_id})
	assert(bool(opened.get("ok", false)), "enhanced-timeline.open failed for %s" % owner_id)
	var restored: Dictionary = (opened.result as Dictionary).get("timeline", {}) as Dictionary
	assert((restored.get("steps", []) as Array).size() == expected_steps, "Expected %d steps for %s" % [expected_steps, owner_id])
	var clr := _bridge.request("enhanced-timeline.clear", {"expectedRevision": _revision, "ownerId": owner_id})
	assert(bool(clr.get("ok", false)), "enhanced-timeline.clear failed for %s" % owner_id)
	_revision = int((clr.result as Dictionary).revision)


static func _option_metadata_list(opt: OptionButton) -> Array[String]:
	var out: Array[String] = []
	for idx in opt.item_count:
		out.append(str(opt.get_item_metadata(idx)))
	return out
