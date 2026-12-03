extends SceneTree
## The script draft footer: one Apply for a record and its Enhanced steps.
## A record change carries the steps in its own request with the opened base;
## steps alone go through the timeline handler with that base; a refusal keeps
## both drafts, and the footer counts and reports issues from either half.

const PanelScene = preload("res://src/enhanced_timeline_panel.tscn")
const Footer = preload("res://src/script_draft_footer.gd")

var _record_calls: Array = []
var _timeline_calls: Array = []
var _applied_calls := 0
var _record_ok := true
# A panel edited while the record request runs, as an author typing during Apply.
var _edit_during_commit: ProvidenceEnhancedTimelinePanel = null


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var host := VBoxContainer.new()
	root.add_child(host)
	var panel: ProvidenceEnhancedTimelinePanel = PanelScene.instantiate()
	host.add_child(panel)
	var bar := HBoxContainer.new()
	host.add_child(bar)
	var state := Label.new()
	var go := Button.new()
	var apply := Button.new()
	var revert := Button.new()
	for node in [state, go, apply, revert]: bar.add_child(node)
	await process_frame
	var focused := [false]
	var footer := Footer.new()
	footer.bind(bar, state, go, apply, revert, panel, func(): focused[0] = true)
	footer.timeline_commit_handler = func(owner_id, timeline, base): return _commit_steps(owner_id, timeline, base)
	footer.timeline_applied_handler = func(): _applied_calls += 1
	var owner_id := "action-point:land:0:5"
	var opened := {"ownerId": owner_id, "steps": [{"kind": "classic", "action": {"slot": 0, "rawOpcode": 3, "targetNativeId": 1}}]}
	panel.set_authoring_target("rebuilt-enhanced")
	panel.set_timeline(owner_id, opened, [])
	assert(not panel.get_node("%ApplyTimelineButton").visible, "The footer owns Apply")

	footer.render(true, false, "", false)
	assert(state.text == "No unapplied changes" and apply.disabled and not go.visible)

	# Steps alone: the timeline handler receives the opened steps as its base.
	panel.get_node("%AddClassicStepButton").pressed.emit()
	panel._set_classic_field("rawOpcode", 3)
	footer.render(true, footer.timeline_dirty(), "", false)
	assert(state.text == "● Unapplied changes" and not apply.disabled, state.text)
	assert(await footer.apply(false, {}, Callable(), Callable()))
	assert(_timeline_calls.size() == 1 and (_timeline_calls[0].base.steps as Array).size() == 1, str(_timeline_calls))
	assert((_timeline_calls[0].timeline.steps as Array).size() == 2)
	panel.accept_applied(_timeline_calls[0].timeline)

	# Record and steps together: one request carries both and the new base.
	panel.get_node("%AddClassicStepButton").pressed.emit()
	footer.render(true, true, "", false)
	assert(state.text.begins_with("● Unapplied changes · 1 issue · Step 3: Message needs a value"), state.text)
	assert(go.visible and apply.disabled, "Issues hold Apply and offer Go to first")
	go.pressed.emit()
	assert(panel._selected_index == 2 and not focused[0], "Go to first selects the step with the issue")
	panel._set_classic_field("targetNativeId", 4)
	footer.render(true, true, "", false)
	assert(state.text == "● Unapplied changes" and not apply.disabled, state.text)
	_record_ok = false
	assert(await footer.apply(true, {"identity": owner_id}, _commit_record, Callable()))
	var sent: Dictionary = _record_calls[0].params
	assert((sent.enhancedTimeline.steps as Array).size() == 3 and (sent.baseTimeline.steps as Array).size() == 2, str(sent))
	assert(panel.has_unapplied_changes() and _applied_calls == 0, "A refused record keeps the unapplied steps")
	_record_ok = true
	assert(await footer.apply(true, {"identity": owner_id}, _commit_record, Callable()))
	assert(not panel.has_unapplied_changes() and _applied_calls == 1, "An applied record makes its steps the new base")
	assert((panel.base_timeline().steps as Array).size() == 3)
	assert(_timeline_calls.size() == 1, "A record apply never sends the steps separately")

	# An edit made while the request ran stays unapplied on top of the stored steps.
	panel._set_classic_field("targetNativeId", 5)
	_edit_during_commit = panel
	assert(await footer.apply(true, {"identity": owner_id}, _commit_record, Callable()))
	assert(panel.has_unapplied_changes() and panel.step_count() == 4, "Edits made during Apply stay a draft")
	assert((panel.base_timeline().steps as Array).size() == 3, "The sent steps become the base")
	panel.discard_changes()

	# A record problem comes first and Go to first focuses the record.
	footer.render(true, true, "Choose a destination map", false)
	assert(state.text == "● Unapplied changes · 1 issue · Choose a destination map", state.text)
	go.pressed.emit()
	assert(focused[0])
	host.free()
	print("PROVIDENCE_SCRIPT_DRAFT_FOOTER_OK atomic-record-steps base issues")
	quit()


func _commit_steps(owner_id: String, timeline: Dictionary, base: Variant) -> Dictionary:
	_timeline_calls.append({"owner": owner_id, "timeline": timeline, "base": base})
	return {"ok": true}


func _commit_record(draft: Dictionary, params: Dictionary) -> Dictionary:
	_record_calls.append({"draft": draft, "params": params})
	if _edit_during_commit != null:
		_edit_during_commit.get_node("%AddClassicStepButton").pressed.emit()
		_edit_during_commit = null
	return {"ok": true} if _record_ok else {"ok": false, "error": "Refused"}
