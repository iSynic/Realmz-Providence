class_name ProvidenceScriptDraftFooter
extends RefCounted

# One footer Apply for a script record. The record draft and its Rebuilt
# Enhanced timeline are a single author edit: when the record changed, its
# apply-draft request carries the steps (`timeline_params`) so both land in one
# revision or neither does; steps alone go through `timeline_commit_handler`.
# Either way the opened steps are the base, so steps changed elsewhere are
# refused rather than overwritten. Revert returns both halves. The panel's own
# Apply Steps stays hidden while hosted. Issues from either half are counted
# here, and Go to first focuses the first.

## Callable(owner_id, timeline, base) -> response, for a steps-only Apply.
var timeline_commit_handler := Callable()
## Called after a record Apply that carried the steps succeeded.
var timeline_applied_handler := Callable()
var _footer: Control
var _state: Label
var _go: Button
var _apply: Button
var _revert: Button
var _timeline: ProvidenceEnhancedTimelinePanel
var _record_focus := Callable()
var _record_problem := ""


func bind(footer: Control, state: Label, go: Button, apply: Button, revert: Button, timeline: ProvidenceEnhancedTimelinePanel, record_focus: Callable) -> void:
	_footer = footer
	_state = state
	_go = go
	_apply = apply
	_revert = revert
	_timeline = timeline
	_record_focus = record_focus
	_go.pressed.connect(_go_to_first)
	if _timeline != null: _timeline.set_hosted_apply(true)


func timeline_dirty() -> bool:
	return _timeline != null and _timeline.visible and _timeline.has_unapplied_changes()


func timeline_issues() -> Array:
	return _timeline.draft_issues() if _timeline != null and _timeline.visible else []


# The first issue in the record or its timeline, as one line for the author.
func first_issue(record_problem: String) -> String:
	if not record_problem.is_empty(): return record_problem
	var issues := timeline_issues()
	return "" if issues.is_empty() else str(issues[0].message)


func discard_timeline() -> void:
	if _timeline != null: _timeline.discard_changes()


# A steps-only Apply. Returns false when the steps were refused.
func commit_timeline() -> bool:
	if not timeline_dirty() or not timeline_commit_handler.is_valid(): return true
	var response: Variant = await timeline_commit_handler.call(_timeline.owner_identity(), _timeline.current_timeline_payload(), _timeline.base_timeline())
	return response is Dictionary and bool((response as Dictionary).get("ok", false))


## The footer Apply: the steps alone, or the record carrying its steps.
## `commit` is Callable(draft, timeline_params) -> response; without one the
## steps apply first and `fallback` receives the draft. True when it went ahead.
func apply(record_dirty: bool, draft: Dictionary, commit: Callable, fallback: Callable) -> bool:
	if not record_dirty: return await commit_timeline()
	if not commit.is_valid():
		if not await commit_timeline(): return false
		fallback.call(draft)
		return true
	var params := timeline_params()
	record_applied(params, await commit.call(draft, params))
	return true


## Parameters for the record's apply-draft request, or {} when the steps are clean.
func timeline_params() -> Dictionary:
	return _timeline.apply_params() if timeline_dirty() else {}


## The record Apply's response: when it carried the steps and succeeded, they
## become the new base. A refusal keeps both drafts for the author to fix.
func record_applied(params: Dictionary, response: Variant) -> void:
	if params.is_empty() or not (response is Dictionary and bool((response as Dictionary).get("ok", false))): return
	_timeline.accept_applied(params.get("enhancedTimeline"))
	if timeline_applied_handler.is_valid(): timeline_applied_handler.call()


func render(has_document: bool, dirty: bool, record_problem: String, locked: bool) -> void:
	_record_problem = record_problem
	var count := timeline_issues().size() + (0 if record_problem.is_empty() else 1)
	_footer.visible = has_document
	_apply.disabled = locked or not has_document or not dirty or count > 0
	_revert.disabled = locked or not has_document or not dirty
	_go.visible = count > 0
	if count > 0:
		_state.text = "● %s%d issue%s · %s" % ["Unapplied changes · " if dirty else "", count, "" if count == 1 else "s", first_issue(record_problem)]
		_state.theme_type_variation = &"ScriptIssue"
	elif dirty:
		_state.text = "● Unapplied changes"
		_state.theme_type_variation = &"ScriptPending"
	else:
		_state.text = "No unapplied changes"
		_state.theme_type_variation = &"ScriptQuiet"


func _go_to_first() -> void:
	if _record_problem.is_empty() and not timeline_issues().is_empty(): _timeline.select_first_issue()
	elif _record_focus.is_valid(): _record_focus.call()
