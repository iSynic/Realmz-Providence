extends SceneTree
## Simple and Complex Encounter draft behavior that needs no adapter: one-step
## Duplicate by identity, padded imported text, step target names, test labels,
## and the Enhanced result timeline hosted by the encounter footer.

var _duplicated: Array[String] = []
var _target_requests: Array = []
var _test_requests: Array = []


func _initialize() -> void: call_deferred("_run")


func _run() -> void:
	_check_padding()
	await _check_simple()
	await _check_complex()
	await _check_enhanced_host()
	print("PROVIDENCE_ENCOUNTER_DRAFTS_OK duplicate=identity padding=stored step-target=named tests=named-missing-warned enhanced=footer-owned atomic-apply stale-reopen copy-from")
	quit(0)


func _check_padding() -> void:
	var padded := "Lift latch     "
	assert(ProvidenceEncounterChrome.visible_text(padded) == "Lift latch")
	assert(ProvidenceEncounterChrome.stored_text(padded, "Lift latch") == padded)
	assert(ProvidenceEncounterChrome.stored_text(padded, "Lift the latch") == "Lift the latch")
	assert(ProvidenceEncounterChrome.visible_text("  lead kept") == "  lead kept")


func _check_simple() -> void:
	var editor = load("res://src/simple_encounter_editor.tscn").instantiate()
	root.add_child(editor)
	await process_frame
	editor.duplicate_requested.connect(func(source): _duplicated.append(source))
	editor.target_label_requested.connect(func(kind, id): _target_requests.append([kind, id]))
	editor.set_action_catalog(_catalog())
	editor.set_summaries({"items": [{"identity": "simple-encounter:1", "nativeId": 1, "label": "Gate"}]}, 7, "simple-encounter:1")
	editor.set_document(_simple_document())
	assert(not editor.has_method("accept_duplicate_source"))
	(editor.get_node("%DuplicateEncounter") as Button).pressed.emit()
	assert(_duplicated == ["simple-encounter:1"] and not editor.has_unapplied_changes())
	assert(_target_requests.has(["message", 42]))
	assert(_step_text(editor).contains("Message 42"))
	editor.set_target_label("message", 42, "Maeth nods\nand waits")
	assert(_step_text(editor).contains("Message 42 · Maeth nods and waits"))
	editor.queue_free()


func _check_complex() -> void:
	var editor = load("res://src/complex_encounter_editor.tscn").instantiate()
	root.add_child(editor)
	await process_frame
	editor.test_label_requested.connect(func(kind, id): _test_requests.append([kind, id]))
	editor.set_action_catalog(_catalog())
	editor.set_document(_complex_document())
	assert(_test_requests.has(["magic", 9]) and _test_requests.has(["item", 999]))
	var footer := editor.get_node("%EncounterDraftValidation") as Label
	editor.set_test_label("item", 999, "Unnamed item")
	var item_choice := editor._item_tests.rows[0].choose as Button
	assert(item_choice.text.begins_with("999 · Unnamed item") and footer.text.is_empty())
	editor.set_test_label("magic", 9, "")
	var spell_choice := editor._spell_tests.rows[0].choose as Button
	assert(spell_choice.text == "Missing spell (9)", spell_choice.text)
	assert(footer.text.begins_with("1 issue · a test names") and (editor.get_node("%GoToIssue") as Button).visible)
	editor.set_test_label("magic", 12, "Superseded answer")
	assert(spell_choice.text == "Missing spell (9)", spell_choice.text)
	var typed := editor.get_node("%TypedReply") as LineEdit
	assert(typed.text == "friend")
	typed.text_changed.emit(typed.text)
	assert(not editor.has_unapplied_changes())
	assert((editor.read_state().draft.texts as Array)[8] == "friend  ")
	assert((editor.get_node("%TypedCount") as Label).text == "6/39")
	editor.queue_free()


func _step_text(editor: Node) -> String:
	for button in editor.get_node("%ResultColumns").find_children("*", "Button", true, false):
		if (button as Button).text.begins_with("Slot 1"): return (button as Button).text
	return ""


func _catalog() -> Dictionary:
	return {"items": [{"identity": "realmz.action.1", "label": "Show Message", "opcode": 1,
		"category": "Text", "targetKind": "message", "formId": null}],
		"forms": [{"identity": "unused", "fields": []}]}


func _step() -> Dictionary:
	return {"slot": 0, "rawOpcode": 1, "opcode": 1, "targetNativeId": 42,
		"definition": {"identity": "realmz.action.1", "label": "Show Message", "opcode": 1,
			"category": "Text", "targetKind": "message", "formId": null}}


func _simple_document() -> Dictionary:
	return {"revision": 7, "encounter": {"identity": "simple-encounter:1", "nativeId": 1,
		"promptMessageNativeId": 20, "canBackOut": true, "maxTimes": 0, "casteSuccess": 0,
		"texts": ["Open the gate", "", "", ""], "choiceResults": [1, 0, 0, 0]},
		"promptPreview": "The gate is shut", "references": [], "steps": [_step()]}


func _complex_document() -> Dictionary:
	return {"revision": 12, "encounter": {"identity": "complex-encounter:3", "nativeId": 3,
		"promptMessageNativeId": 24, "canBackOut": true, "maxTimes": 3,
		"actionResult": 1, "wordResult": 2, "groups": [1, 0, 0, 0, 0, 0, 0, 0],
		"spellIds": [9, 0, 0, 0, 0, 0, 0, 0, 0, 0], "spellResults": [3, 0, 0, 0, 0, 0, 0, 0, 0, 0],
		"itemIds": [999, 0, 0, 0, 0], "itemResults": [2, 0, 0, 0, 0],
		"thief": false, "casteSuccess": 0, "thiefSuccess": -1, "thiefFail": 0,
		"texts": ["Lift latch", "", "", "", "", "", "", "", "friend  "]},
		"promptPreview": "Prompt 24", "references": [], "steps": [_step()],
		"responseControls": {"physical": {"exactRequiredSet": true}}}


func _check_enhanced_host() -> void:
	var editor = load("res://src/simple_encounter_editor.tscn").instantiate()
	root.add_child(editor)
	await process_frame
	var steps_only: Array = []
	var applied: Array = []
	editor.set_timeline_commit_handler(func(owner_id, _timeline, _base): steps_only.append(owner_id); return {"ok": true}, func(): applied.append(true))
	var refusal := {"error": "", "detail": null}
	var records: Array = []
	editor.commit_handler = func(draft, timeline):
		var document := editor.get_node("DocumentMargin/EncounterDocument") as Control
		assert(document.focus_behavior_recursive == Control.FOCUS_BEHAVIOR_DISABLED, "the draft is locked while Apply is in flight")
		assert((editor.get_node("%DraftState") as Label).text == "Applying…")
		assert((editor.get_node("%CompileEncounterSlice") as Button).disabled, "Validate + Compile waits for Apply")
		records.append([draft, timeline])
		return {"ok": false, "error": refusal.error, "errorDetail": refusal.detail} if not str(refusal.error).is_empty() else {"ok": true}
	editor.set_action_catalog(_catalog())
	editor.set_summaries({"items": [{"identity": "simple-encounter:1", "nativeId": 1, "label": "Gate"}]}, 7, "simple-encounter:1")
	editor.set_document(_simple_document())
	editor.set_enhanced_timeline_context("rebuilt-enhanced", [_toll_action()])
	var section = editor.get_node("%EnhancedResultSection")
	var panel = section.timeline_panel()
	var footer := editor.get_node("%EncounterDraftValidation") as Label
	var tabs: Array = section.get_child(0).get_children().filter(func(node): return node is Button and node.text.begins_with("Result"))
	var lock_line := section.get_node("ResultLockLine") as Label
	# A result whose timeline count is unknown shows no count rather than its Classic steps.
	assert(tabs[1].text == "Result 2", tabs[1].text)
	section.set_step_counts([1, -1, 0, 4])
	assert(tabs[1].text == "Result 2 · empty" and tabs[3].text == "Result 4 · 4 steps")
	editor.set_enhanced_timeline("simple-encounter:1:result:0", _toll_timeline({}))
	assert(footer.text == "1 issue · Result 1 · Step 1: Amount needs a value", footer.text)
	# A step naming a missing record warns like any missing reference; an unset one blocks.
	assert(section.issue_text(true).is_empty())
	assert(section._missing_record.search("Step 3: Missing Extra Action Point 3: choose an Extra Action Point") != null)
	assert(section._missing_record.search("Step 2: Message needs a value") == null)
	editor.set_enhanced_timeline("simple-encounter:1:result:0", _toll_timeline({"amount": {"kind": "literal", "value": {"kind": "int", "value": 5}}}))
	assert(section.visible and not panel.get_node("%ApplyTimelineButton").visible)
	assert(not editor.has_unapplied_changes() and footer.text.is_empty())
	panel.get_node("%AddClassicStepButton").pressed.emit()
	assert(editor.has_unapplied_changes() and editor.timeline_dirty())
	assert(footer.text.begins_with("1 issue · Result 1 · Step 2: Message needs a value"), footer.text)
	assert((editor.get_node("%ApplyEncounter") as Button).disabled and (editor.get_node("%GoToIssue") as Button).visible)
	assert(not (editor.get_node("%RevertEncounter") as Button).disabled)
	assert(tabs[0].text == "Result 1 · 2 steps" and tabs[1].disabled)
	assert(lock_line.visible and lock_line.text == "Result 1 has unapplied steps · Apply or Revert to switch")
	editor.discard_draft()
	assert(not editor.has_unapplied_changes() and footer.text.is_empty() and not tabs[1].disabled and not lock_line.visible)
	await _check_atomic_apply(editor, panel, refusal, records, applied, footer)
	await _check_copy_from(editor, section, tabs, lock_line, refusal, records, footer)
	assert(steps_only.is_empty(), "the footer never applies steps on their own")
	editor.queue_free()


## One Apply sends the record and the open result's steps together; a refusal
## keeps both drafts and says neither was applied. Steps changed elsewhere can
## only be reloaded: Reopen replaces Go to first and Apply stays off until then.
func _check_atomic_apply(editor, panel, refusal: Dictionary, records: Array, applied: Array, footer: Label) -> void:
	panel.get_node("%AddCallStepButton").pressed.emit()
	assert(footer.text == "1 issue · Result 1 · Step 2: Amount needs a value", "a new call step seeds no arguments")
	panel._set_arg_literal("amount", "int", 2)
	assert(editor.has_unapplied_changes() and footer.text.is_empty())
	refusal.error = "These steps changed elsewhere since they were opened. Reopen to load them, then apply again."
	refusal.detail = {"code": "timeline-base-changed", "ownerId": "simple-encounter:1:result:0"}
	await editor.commit_selected()
	var sent: Dictionary = records[0][1]
	assert(sent.enhancedTimeline.ownerId == "simple-encounter:1:result:0" and (sent.enhancedTimeline.steps as Array).size() == 2)
	assert((sent.baseTimeline.steps as Array).size() == 1 and editor.timeline_dirty() and applied.is_empty())
	assert(footer.text == "Result 1's steps changed elsewhere since you opened them. Reopen to load them; your unapplied edits here will be discarded.", footer.text)
	assert(footer.text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING and footer.autowrap_mode != TextServer.AUTOWRAP_OFF)
	var reopen := editor.get_node("%ReopenEncounter") as Button
	assert(reopen.visible and not (editor.get_node("%GoToIssue") as Button).visible)
	assert((editor.get_node("%ApplyEncounter") as Button).disabled)
	await editor.commit_selected()
	assert(records.size() == 1, "Apply stays off until Reopen")
	var reopened: Array = []
	editor.encounter_open_requested.connect(func(identity): reopened.append(identity), CONNECT_ONE_SHOT)
	reopen.pressed.emit()
	assert(reopened == ["simple-encounter:1"] and not editor.has_unapplied_changes(), str(reopened))
	assert(footer.text.is_empty() and not reopen.visible and footer.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS)
	refusal.error = ""
	refusal.detail = null
	panel.get_node("%AddCallStepButton").pressed.emit()
	panel._set_arg_literal("amount", "int", 2)
	await editor.commit_selected()
	assert(records.size() == 2 and not editor.timeline_dirty() and applied.size() == 1 and footer.text.is_empty(), footer.text)
	assert(not (editor.get_node("%CompileEncounterSlice") as Button).disabled, "Validate + Compile returns after Apply")
	refusal.error = "Prompt 20 was removed"
	(editor.get_node("%CanBackOut") as CheckBox).button_pressed = false
	await editor.commit_selected()
	assert(records.size() == 3 and (records[2][1] as Dictionary).is_empty())
	assert(footer.text == "Encounter not applied: Prompt 20 was removed" and editor.has_unapplied_changes(), footer.text)
	editor.discard_draft()
	assert(footer.text.is_empty() and not editor.has_unapplied_changes())
	var document := editor.get_node("DocumentMargin/EncounterDocument") as Control
	assert(document.focus_behavior_recursive == Control.FOCUS_BEHAVIOR_INHERITED)


## Copy From stages the source's result timelines: the tabs show its counts and
## lock, and the record's Apply carries the copy, so a refusal copies nothing.
func _check_copy_from(editor, section, tabs: Array, lock_line: Label, refusal: Dictionary, records: Array, footer: Label) -> void:
	section.copy_reader = func(source, result):
		return {"counts": [3, -1, 0, 1], "timeline": _toll_timeline({"amount": {"kind": "literal", "value": {"kind": "int", "value": 1}}})} if source == "simple-encounter:2" and result == 0 else {}
	await section.request_copy("simple-encounter:2", "Simple 2")
	assert(tabs[0].text == "Result 1 · 1 step" and tabs[1].text == "Result 2 · empty" and tabs[3].text == "Result 4 · 1 step", tabs[0].text)
	assert(tabs[1].disabled and lock_line.text == "Result programs copy from Simple 2 on Apply · Apply or Revert to switch")
	assert(editor.has_unapplied_changes())
	(editor.get_node("%CanBackOut") as CheckBox).button_pressed = false
	await editor.commit_selected()
	assert(records.size() == 4 and (records[3][1] as Dictionary) == {"copyResultsFrom": "simple-encounter:2"}, str(records[3][1]))
	assert(footer.text == "Encounter and result programs from Simple 2 not applied: Prompt 20 was removed", footer.text)
	assert(section.dirty() and lock_line.visible, "a refused copy stays staged")
	refusal.error = ""
	await editor.commit_selected()
	assert(records.size() == 5 and not section.dirty() and not lock_line.visible and footer.text.is_empty(), footer.text)
	editor.discard_draft()
	refusal.error = ""
	await section.request_copy("simple-encounter:9", "Simple 9")
	assert(not editor.has_unapplied_changes() and footer.text.contains("could not be read"), footer.text)


func _toll_action() -> Dictionary:
	return {"id": "pay_toll", "name": "Pay the toll", "visibility": "public", "allowedContexts": ["encounter"],
		"parameters": [{"name": "amount", "valueType": "int"}]}


func _toll_timeline(arguments: Dictionary) -> Dictionary:
	return {"ownerId": "simple-encounter:1:result:0", "steps": [
		{"kind": "call-scenario-action", "action_id": "pay_toll", "arguments": arguments}]}
