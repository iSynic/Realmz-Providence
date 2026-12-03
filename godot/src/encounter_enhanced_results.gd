class_name ProvidenceEncounterEnhancedResults
extends VBoxContainer
## Hosts a segmented Result 1..4 selector paired with `EnhancedTimelinePanel`
## inside Simple and Complex Encounter editors when the project targets
## `rebuilt-enhanced`. Stays completely hidden in `classic-compatible` mode.
## The encounter footer owns Apply: the panel's Apply Steps stays hidden, its
## draft makes the encounter dirty, and Revert and Apply encounter cover it. The
## panel holds one result at a time, so other results stay locked while the
## selected one has unapplied steps. Copy From stages the source's result
## timelines; the record's apply-draft request stores the record, that copy and
## the open result's steps together.

signal result_selected(result_index: int, owner_id: String)
signal timeline_apply_requested(owner_id: String, timeline: Dictionary)
signal timeline_clear_requested(owner_id: String)
signal open_scenario_action_requested(action_id: String)
## The selected result's steps changed; the host refreshes its footer.
signal draft_changed

const EnhancedPanelScene = preload("res://src/enhanced_timeline_panel.tscn")
const EnhancedPanelScript = preload("res://src/enhanced_timeline_panel.gd")
const RESULT_COUNT := 4
## The timeline panel's "Step 3: Missing Extra Action Point 3: …" issues.
static var _missing_record := RegEx.create_from_string("^Step \\d+: Missing [A-Za-z ]+ \\d+:")

## Called after the record apply stored the selected result's steps, so Scenario
## Action caller counts are re-read; set by the host's bridge.
var timeline_applied_handler := Callable()
## True while Apply's request is in flight and the document is locked.
var applying := false
## (source, result) returns Copy From's preview; see `request_copy`.
var copy_reader := Callable()
## The {enhancedTimeline, baseTimeline} the last Apply sent; empty when it sent none.
var sent_timeline_params: Dictionary = {}
## The last Apply's failure, shown in the encounter footer until the next Apply.
var commit_problem := ""
## The last Apply was refused because the result's steps changed elsewhere;
## only `reopen` (a fresh read) clears it, and Apply stays off until then.
var stale := false
var _authoring_target := "classic-compatible"
var _encounter_identity := ""
var _selected_result := 0
var _classic_actions: Array = []
## -1: no timeline, so the result runs its Classic steps; -2: not read yet.
var _step_counts: Array = [-2, -2, -2, -2]
var _copy_source := ""
var _copy_label := ""
var _result_buttons: Array[Button] = []
var _lock_line: Label
var _panel: EnhancedPanelScript


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	add_child(bar)

	var heading := Label.new()
	heading.text = "RESULT PROGRAMS"
	heading.theme_type_variation = &"EncounterSection"
	bar.add_child(heading)

	for idx in RESULT_COUNT:
		var btn := Button.new()
		btn.toggle_mode = true
		btn.button_pressed = idx == 0
		btn.custom_minimum_size = Vector2(150, 32)
		btn.pressed.connect(func(): select_result(idx, true))
		bar.add_child(btn)
		_result_buttons.append(btn)

	var open_actions := Button.new()
	open_actions.text = "Open Scenario Actions"
	open_actions.tooltip_text = "Each result runs a timeline of steps; Scenario Actions are the reusable ones it can call."
	open_actions.pressed.connect(func(): open_scenario_action_requested.emit(""))
	bar.add_child(open_actions)

	_lock_line = Label.new()
	_lock_line.name = "ResultLockLine"
	_lock_line.theme_type_variation = &"EncounterHint"
	_lock_line.visible = false
	add_child(_lock_line)

	_panel = EnhancedPanelScene.instantiate() as EnhancedPanelScript
	_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_panel.set_allowed_context("encounter")
	_panel.timeline_apply_requested.connect(func(owner_id, timeline): timeline_apply_requested.emit(owner_id, timeline))
	_panel.timeline_clear_requested.connect(func(owner_id): timeline_clear_requested.emit(owner_id))
	_panel.open_scenario_action_requested.connect(func(action_id): open_scenario_action_requested.emit(action_id))
	_panel.draft_changed.connect(func(): _sync_result_buttons(); draft_changed.emit())
	add_child(_panel)
	_panel.set_hosted_apply(true)
	_sync_result_buttons()
	visible = false


func is_enhanced_active() -> bool:
	return _authoring_target == "rebuilt-enhanced" and not _encounter_identity.is_empty()


func current_owner_id() -> String:
	if _encounter_identity.is_empty():
		return ""
	return "%s:result:%d" % [_encounter_identity, _selected_result]


func encounter_identity() -> String:
	return _encounter_identity


func selected_result_index() -> int:
	return _selected_result


func timeline_panel() -> EnhancedPanelScript:
	return _panel


func dirty() -> bool:
	return is_enhanced_active() and (not _copy_source.is_empty() or (_panel != null and _panel.has_unapplied_changes()))


## Steps that cannot run, each {index, message}; empty outside Rebuilt Enhanced.
func issues() -> Array:
	return _panel.draft_issues() if is_enhanced_active() and _panel != null else []


func focus_first_issue() -> void:
	if _panel != null: _panel.select_first_issue()


func discard() -> void:
	if not stale: commit_problem = ""
	var staged := not _copy_source.is_empty()
	_copy_source = ""
	if _panel != null and _panel.has_unapplied_changes(): _panel.discard_changes()
	if staged: result_selected.emit(_selected_result, current_owner_id())
	_sync_result_buttons()
	draft_changed.emit()


## Reads Copy From's preview of `source`: {timeline, counts} for the selected
## result, empty when the source cannot be read.
func request_copy(source: String, label: String) -> void:
	if not is_enhanced_active() or not copy_reader.is_valid(): return
	var preview: Dictionary = await copy_reader.call(source, _selected_result)
	if preview.is_empty():
		commit_problem = "Result programs from %s could not be read, so Copy From left them unchanged." % label
		draft_changed.emit()
		return
	stage_copy(source, label, preview.get("timeline"), preview.get("counts", []))


## Stages Copy From: Apply replaces every result timeline with `source`'s.
## `timeline` and `counts` preview the source's selected result and tab counts.
func stage_copy(source: String, label: String, timeline: Variant, counts: Array) -> void:
	if not is_enhanced_active() or source == _encounter_identity: return
	_copy_source = source
	_copy_label = label
	if counts.size() == RESULT_COUNT: _step_counts = counts.duplicate()
	_panel.set_timeline(current_owner_id(), timeline, _fallback_actions_for(_selected_result))
	_sync_result_buttons()
	draft_changed.emit()


## Calls `apply_record(params)`, which stores the record, a staged copy of
## result programs (`copyResultsFrom`) and the selected result's steps in one
## revision, and returns its adapter response, or null when nothing changed. A
## refusal changes none of them and stays in `commit_problem`.
func apply_with(apply_record: Callable) -> void:
	if stale: return
	commit_problem = ""
	var params: Dictionary = _panel.apply_params() if is_enhanced_active() and _panel.has_unapplied_changes() else {}
	sent_timeline_params = params.duplicate()
	var copying := is_enhanced_active() and not _copy_source.is_empty()
	if copying: params["copyResultsFrom"] = _copy_source
	_set_applying(true)
	var response: Variant = await apply_record.call(params)
	var ok := response is Dictionary and bool(response.get("ok", false))
	if ok and not sent_timeline_params.is_empty(): _panel.accept_applied(sent_timeline_params.get("enhancedTimeline"))
	if ok and (copying or not sent_timeline_params.is_empty()) and timeline_applied_handler.is_valid(): timeline_applied_handler.call()
	stale = not ok and not stale_text(response, _encounter_identity).is_empty()
	if stale: commit_problem = stale_text(response, _encounter_identity)
	elif response is Dictionary and not ok:
		var parts := ["Encounter"]
		if copying: parts.append("result programs from %s" % _copy_label)
		if not sent_timeline_params.is_empty(): parts.append("Result %d steps" % (_selected_result + 1))
		commit_problem = "%s not applied: %s" % [" and ".join(parts) if parts.size() < 3 else "%s, %s and %s" % parts, error_text(response)]
	_set_applying(false)
	if ok and copying:
		_copy_source = ""
		result_selected.emit(_selected_result, current_owner_id())
	_sync_result_buttons()
	draft_changed.emit()


## The panel rebases on its current steps once they are stored, so neither they
## nor the record may change while the request is in flight.
func _set_applying(locked: bool) -> void:
	applying = locked
	var document: Control = owner.get_node_or_null("DocumentMargin/EncounterDocument") if owner != null else null
	if document == null: document = self
	if locked and document.get_viewport() != null: document.get_viewport().gui_release_focus()
	document.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED if locked else Control.MOUSE_BEHAVIOR_INHERITED
	document.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED if locked else Control.FOCUS_BEHAVIOR_INHERITED
	if locked: draft_changed.emit()


## The selected result's unrunnable steps as one footer line, "1 issue · Result 1
## · Step 2: …". `warnings` picks the steps that only name a missing record:
## like missing references elsewhere in an imported encounter, they warn but
## never block Apply.
func issue_text(warnings: bool) -> String:
	var picked := issues().filter(func(issue): return (_missing_record.search(str(issue.message)) != null) == warnings)
	if picked.is_empty(): return ""
	return ProvidenceEncounterChrome.issue_count_text(picked.size(), "Result %d · %s" % [_selected_result + 1, picked[0].message])


## Drops every unapplied step and staged copy after a stale refusal and
## re-reads the selected result's steps; the host re-reads the record.
func reopen() -> void:
	stale = false
	commit_problem = ""
	_copy_source = ""
	if _panel != null and _panel.has_unapplied_changes(): _panel.discard_changes()
	_sync_result_buttons()
	result_selected.emit(_selected_result, current_owner_id())
	draft_changed.emit()


## The footer and status text for a refusal whose `errorDetail` says steps
## changed since they were opened; empty for any other response. Steps owned by
## another record than `record_identity` were a staged Copy From's source.
static func stale_text(response: Variant, record_identity: String) -> String:
	var detail: Variant = (response as Dictionary).get("errorDetail") if response is Dictionary else null
	if not (detail is Dictionary and str(detail.get("code", "")) == "timeline-base-changed"): return ""
	var owner := str(detail.get("ownerId", ""))
	var record := owner.get_slice(":result:", 0)
	if record != record_identity:
		var label := "%s %s" % [record.get_slice(":", 0).replace("-", " ").capitalize(), record.get_slice(":", 1)]
		return "Result programs from %s changed elsewhere since Copy From read them. Reopen to start again; your unapplied edits here will be discarded." % label
	return "Result %d's steps changed elsewhere since you opened them. Reopen to load them; your unapplied edits here will be discarded." % (int(owner.get_slice(":result:", 1)) + 1)


static func error_text(response: Variant) -> String:
	var error: Variant = (response as Dictionary).get("error", "") if response is Dictionary else ""
	if error is Dictionary: error = (error as Dictionary).get("message", "")
	return str(error) if not str(error).is_empty() else "the project refused the change."


func set_context(target: String, actions: Array) -> void:
	_authoring_target = target
	if _panel != null:
		_panel.set_authoring_target(target)
		_panel.set_available_actions(actions)
	visible = is_enhanced_active()


func set_encounter(encounter_identity: String, selected_result: int, all_classic_actions: Array) -> void:
	var previous := current_owner_id()
	if encounter_identity != _encounter_identity:
		_step_counts = [-2, -2, -2, -2]
		_copy_source = ""
		commit_problem = ""
		stale = false
	_encounter_identity = encounter_identity
	_selected_result = clampi(selected_result, 0, RESULT_COUNT - 1)
	_classic_actions = all_classic_actions.duplicate(true)
	_sync_result_buttons()
	visible = is_enhanced_active()
	# Reloading the same encounter (as after Apply) keeps the shown steps and the
	# selected step; the timeline refresh brings any change.
	if _panel != null and _copy_source.is_empty() and current_owner_id() != previous:
		_panel.set_header_prefix("RESULT %d TIMELINE" % (_selected_result + 1))
		_panel.set_timeline(current_owner_id(), null, _fallback_actions_for(_selected_result))


## Step counts of each result's timeline; -1 means it has none and runs its
## Classic steps. A staged copy keeps showing the source's counts.
func set_step_counts(counts: Array) -> void:
	if _copy_source.is_empty() and counts.size() == RESULT_COUNT: _step_counts = counts.duplicate()
	_sync_result_buttons()


func select_result(index: int, emit_signal_flag: bool = true) -> void:
	if dirty() and index != _selected_result:
		_sync_result_buttons()
		return
	_selected_result = clampi(index, 0, RESULT_COUNT - 1)
	_sync_result_buttons()
	if _panel != null:
		_panel.set_header_prefix("RESULT %d TIMELINE" % (_selected_result + 1))
	if emit_signal_flag and not _encounter_identity.is_empty():
		result_selected.emit(_selected_result, current_owner_id())


func set_timeline(owner_id: String, timeline: Variant) -> void:
	if _panel == null or owner_id != current_owner_id() or not _copy_source.is_empty():
		return
	_panel.set_header_prefix("RESULT %d TIMELINE" % (_selected_result + 1))
	_panel.set_timeline(owner_id, timeline, _fallback_actions_for(_selected_result))
	_step_counts[_selected_result] = (timeline.get("steps", []) as Array).size() if timeline is Dictionary else -1
	_sync_result_buttons()
	visible = is_enhanced_active()


func _sync_result_buttons() -> void:
	var locked := dirty()
	for idx in _result_buttons.size():
		var button := _result_buttons[idx]
		button.text = "Result %d%s" % [idx + 1, _count_text(idx)]
		button.set_pressed_no_signal(idx == _selected_result)
		button.disabled = locked and idx != _selected_result
	if _lock_line == null: return
	_lock_line.visible = locked
	if not _copy_source.is_empty(): _lock_line.text = "Result programs copy from %s on Apply · Apply or Revert to switch" % _copy_label
	else: _lock_line.text = "Result %d has unapplied steps · Apply or Revert to switch" % (_selected_result + 1)


## A result whose count is unknown shows none rather than its Classic steps.
func _count_text(idx: int) -> String:
	var count := _panel.step_count() if idx == _selected_result and _panel != null and is_enhanced_active() else int(_step_counts[idx])
	if count == -1: count = _fallback_actions_for(idx).size()
	if count < 0: return ""
	return " · " + ("empty" if count == 0 else "%d step%s" % [count, "" if count == 1 else "s"])


func _fallback_actions_for(result_index: int) -> Array:
	var out: Array = []
	for raw in _classic_actions:
		var act: Dictionary = raw as Dictionary
		var slot := int(act.get("slot", 0))
		if slot / 8 == result_index:
			var copy := act.duplicate(true)
			copy["slot"] = slot % 8
			out.append(copy)
	return out
