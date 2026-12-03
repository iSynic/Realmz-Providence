class_name ProvidenceEnhancedTimelinePanel
extends PanelContainer
## Cohesive Rebuilt Enhanced timeline composer mounted in script editors.
## Renders Providence-styled colored step cards (>8 steps, up to 4,096) and
## interleaved `Call Scenario Action` steps with typed parameter controls.

signal timeline_apply_requested(owner_id: String, timeline: Dictionary)
signal timeline_clear_requested(owner_id: String)
signal open_scenario_action_requested(action_id: String)
## Another workbench, such as Strings when a step needs a message that does not exist yet.
signal route_requested(route: String)
## Any step edit, or newly known target names; a host whose footer owns Apply
## refreshes its draft state and issue count.
signal draft_changed

const Steps = preload("res://src/enhanced_timeline_steps.gd")
const Inspector = preload("res://src/enhanced_timeline_inspector.gd")
const Targets = preload("res://src/enhanced_timeline_targets.gd")
const Equality = preload("res://src/document_value_equality.gd")

var _owner_id := ""
var _authoring_target := "classic-compatible"
var _allowed_context := "action"
var _header_prefix := ""
var _all_summaries: Array = []
var _public_actions: Array = []
var _steps: Array = []
var _selected_index := -1
var _selected_card: Control = null
var _dirty := false
var _updating := false
# Counts set_timeline calls so a caller can wait for the timeline an open request loads.
var presented_serial := 0
var _hosted := false
var _refresh_queued := false
# The steps as last opened or applied: Revert returns to them and an apply
# names them as its base, so a timeline changed elsewhere is not overwritten.
var _applied_timeline: Variant = null
var _classic_fallback: Array = []
# The payload the last apply_params() handed out: once stored it becomes the base.
var _sent := {}
var _targets: RefCounted = Targets.new()

@onready var _title: Label = %Title
@onready var _add_call_btn: Button = %AddCallStepButton
@onready var _add_classic_btn: Button = %AddClassicStepButton
@onready var _apply_btn: Button = %ApplyTimelineButton
@onready var _menu: MenuButton = %TimelineMenu
@onready var _convert_confirmation: ConfirmationDialog = %ConvertConfirmation
@onready var _steps_scroll: ScrollContainer = %StepsScroll
@onready var _inspector_scroll: ScrollContainer = %InspectorScroll
@onready var _steps_cards: VBoxContainer = %StepsCards
@onready var _move_up_btn: Button = %MoveStepUp
@onready var _move_down_btn: Button = %MoveStepDown
@onready var _remove_btn: Button = %RemoveStep
@onready var _step_kind_label: Label = %StepKindLabel
@onready var _step_kind_badge: Label = %StepKindBadge
@onready var _open_script_btn: Button = %OpenScriptButton
@onready var _action_picker_row: HBoxContainer = %ActionPickerRow
@onready var _action_option: OptionButton = %ActionOption
@onready var _args_box: VBoxContainer = %ArgumentsBox
@onready var _classic_box: VBoxContainer = %ClassicStepBox
@onready var _preview_card: PanelContainer = %PreviewCard
@onready var _preview_heading: Label = %PreviewHeading
@onready var _preview_label: Label = %ActionPreviewLabel
@onready var _status_card: PanelContainer = %StatusCard
@onready var _status_label: Label = %StatusLabel
@onready var _steps_split: HSplitContainer = %StepsSplit


func _ready() -> void:
	_add_call_btn.pressed.connect(_add_call_step)
	_add_classic_btn.pressed.connect(_add_classic_step)
	_apply_btn.pressed.connect(_emit_apply)
	_menu.get_popup().id_pressed.connect(func(_id): _convert_confirmation.popup_centered())
	_convert_confirmation.confirmed.connect(func(): if not _owner_id.is_empty(): timeline_clear_requested.emit(_owner_id))
	_move_up_btn.pressed.connect(func(): _move_selected(-1))
	_move_down_btn.pressed.connect(func(): _move_selected(1))
	_remove_btn.pressed.connect(_remove_selected)
	_action_option.item_selected.connect(_on_action_chosen)
	_open_script_btn.pressed.connect(_on_open_script)
	_targets.changed.connect(_queue_target_refresh)
	Inspector.cap_width(_action_picker_row, _action_option)
	visible = false


func set_authoring_target(target: String) -> void:
	_authoring_target = target
	visible = target == "rebuilt-enhanced" and not _owner_id.is_empty()


func set_allowed_context(context_name: String) -> void:
	_allowed_context = context_name
	_filter_available_actions()


func set_header_prefix(prefix: String) -> void:
	_header_prefix = prefix
	if _title != null: _title.text = _title_text()


## Binds the reader of Classic step targets (see enhanced_timeline_targets.gd):
## an awaitable Callable(kind, search, cursor) -> page, and the project revision.
func set_target_source(source: Callable, revision := Callable()) -> void:
	_targets.clear()
	_targets.source = source
	_targets.stamp = revision
	_queue_target_refresh()


## Classic code names and target kinds from `action-definition.list`.
func set_classic_definitions(items: Array) -> void:
	_targets.set_definitions(items)


func _title_text() -> String:
	if _header_prefix.is_empty(): return "STEPS · %d" % _steps.size()
	return "%s · %d STEP%s" % [_header_prefix, _steps.size(), "" if _steps.size() == 1 else "S"]


func set_available_actions(summaries: Array) -> void:
	_all_summaries = summaries.duplicate(true)
	_filter_available_actions()


func _filter_available_actions() -> void:
	_public_actions.clear()
	for raw in _all_summaries:
		var item: Dictionary = raw as Dictionary
		if _availability_problem(item).is_empty(): _public_actions.append(item.duplicate(true))
	_rebuild_action_option()
	if _selected_index >= 0:
		_render_steps()
		_render_selected_step()


# A reopen that brings back the steps already in the base keeps an unapplied
# draft, so a refresh after Apply never discards edits made meanwhile.
func set_timeline(owner_id: String, timeline: Variant, classic_fallback_actions: Array = []) -> void:
	if owner_id == _owner_id and _dirty and _same_steps(timeline, _applied_timeline): return
	_load_timeline(owner_id, timeline, classic_fallback_actions)


func _load_timeline(owner_id: String, timeline: Variant, classic_fallback_actions: Array) -> void:
	_updating = true
	# Reopening the same record (after Apply or a refresh) keeps the author's place.
	var keep := owner_id == _owner_id and _selected_index >= 0
	# Another record re-reads target names, so records made meanwhile appear.
	if owner_id != _owner_id: _targets.clear()
	_owner_id = owner_id
	_applied_timeline = timeline.duplicate(true) if timeline is Dictionary and timeline.has("steps") else null
	_classic_fallback = classic_fallback_actions.duplicate(true)
	_dirty = false
	_steps.clear()
	if _applied_timeline != null:
		_steps = (_applied_timeline.get("steps", []) as Array).duplicate(true)
	else:
		for raw in classic_fallback_actions:
			_steps.append({"kind": "classic", "action": (raw as Dictionary).duplicate(true)})
	_selected_index = mini(_selected_index, _steps.size() - 1) if keep else (0 if not _steps.is_empty() else -1)
	visible = _authoring_target == "rebuilt-enhanced" and not _owner_id.is_empty()
	_apply_btn.disabled = true
	_menu.get_popup().set_item_disabled(0, _applied_timeline == null)
	_updating = false
	_render_steps()
	_render_selected_step()
	presented_serial += 1


## Waits for a timeline newer than `after_serial`, then focuses + Call Action and scrolls it into view.
func focus_add_call_step(after_serial: int, max_frames := 300) -> bool:
	for _frame in max_frames:
		if presented_serial > after_serial: break
		await get_tree().process_frame
	await get_tree().process_frame
	if not is_visible_in_tree() or _add_call_btn.disabled: return false
	_add_call_btn.grab_focus()
	var scroll := get_parent()
	while scroll != null and not scroll is ScrollContainer: scroll = scroll.get_parent()
	if scroll != null: (scroll as ScrollContainer).ensure_control_visible(_add_call_btn)
	return _add_call_btn.has_focus()


func has_unapplied_changes() -> bool:
	return _dirty


## Steps that cannot do their job: `index`, `message` ("Step 2: …") and the bare
## `problem`, which a host that numbers steps its own way prefixes itself.
func draft_issues() -> Array:
	var issues := []
	for index in _steps.size():
		var problem := _step_issue(_steps[index])
		if not problem.is_empty(): issues.append({"index": index, "message": "Step %d: %s" % [index + 1, problem], "problem": problem})
	return issues


func _step_issue(step: Dictionary) -> String:
	var action_id := str(step.get("action_id", ""))
	return Steps.issue(step, _find_action_meta(action_id), _action_problem(action_id), _targets)


func select_first_issue() -> void:
	var issues := draft_issues()
	if not issues.is_empty(): _select_step(int(issues[0].index))


func owner_identity() -> String:
	return _owner_id


## A host footer owns Apply and the issue line, and the host's own scroll
## carries the panel, so it takes its content height instead of scrolling inside.
func set_hosted_apply(hosted: bool) -> void:
	_hosted = hosted
	_apply_btn.visible = not hosted
	_status_card.visible = not hosted
	var mode := ScrollContainer.SCROLL_MODE_DISABLED if hosted else ScrollContainer.SCROLL_MODE_AUTO
	_steps_scroll.vertical_scroll_mode = mode
	# The scrolling column reserves height for its own scroll; hosted, the cards set it.
	_steps_scroll.get_parent().custom_minimum_size.y = 0.0 if hosted else 160.0
	# Room for one card below the last lets the host's scroll stop on a card edge.
	%StepsTail.visible = hosted
	_inspector_scroll.vertical_scroll_mode = mode


func discard_changes() -> void:
	if _dirty: _load_timeline(_owner_id, _applied_timeline, _classic_fallback)
	draft_changed.emit()


func step_count() -> int:
	return _steps.size()


func current_timeline_payload() -> Dictionary:
	return _normalize_json_ints({"ownerId": _owner_id, "steps": _steps}) as Dictionary


## The steps the author opened, as an apply's `baseTimeline` (null: none yet).
func base_timeline() -> Variant:
	return _normalize_json_ints(_applied_timeline) if _applied_timeline != null else null


## Parameters that let a record's apply-draft request carry these steps.
func apply_params() -> Dictionary:
	_sent = current_timeline_payload()
	return {"enhancedTimeline": _sent, "baseTimeline": base_timeline()}


## The sent steps were stored (`sent`, or the last apply_params payload): they
## become the base and Revert target. Edits made while the request ran stay
## unapplied on top of them.
func accept_applied(sent: Variant = null) -> void:
	var stored: Dictionary = sent if sent is Dictionary else _sent
	_sent = {}
	if stored.is_empty() or str(stored.get("ownerId", _owner_id)) != _owner_id: return
	var pending := _steps.duplicate(true)
	var selected := _selected_index
	var edited := not _same_steps(stored, {"steps": pending})
	_load_timeline(_owner_id, stored, _classic_fallback)
	if edited:
		_steps = pending
		_selected_index = selected
		_dirty = true
		_apply_btn.disabled = false
		_render_steps()
		_render_selected_step()
	draft_changed.emit()


static func _same_steps(a: Variant, b: Variant) -> bool:
	var steps := func(t: Variant) -> Variant: return _normalize_json_ints(t.get("steps", [])) if t is Dictionary else null
	return Equality.equal(steps.call(a), steps.call(b))


static func _normalize_json_ints(value: Variant) -> Variant:
	if value is float and is_finite(value) and value == floor(value):
		return int(value)
	if value is Dictionary:
		var out := {}
		for k in (value as Dictionary).keys():
			out[k] = _normalize_json_ints((value as Dictionary)[k])
		return out
	if value is Array:
		var out := []
		for item in (value as Array):
			out.append(_normalize_json_ints(item))
		return out
	return value


func _rebuild_action_option() -> void:
	if _action_option == null: return
	_action_option.clear()
	# A call step needs a target; never invent one when the scenario has none yet.
	_add_call_btn.disabled = _public_actions.is_empty()
	_add_call_btn.tooltip_text = "Create a Scenario Action first, then call it here." if _public_actions.is_empty() else "Add a step that runs a Scenario Action."
	_status_label.text = _status_text()
	for item in _public_actions:
		var d: Dictionary = item as Dictionary
		var title := str(d.get("name", d.get("id", "")))
		var desc := str(d.get("description", "")).strip_edges()
		var label := "%s — %s" % [title, desc] if not desc.is_empty() and desc != title else title
		_action_option.add_item(label)
		_action_option.set_item_metadata(_action_option.item_count - 1, str(d.get("id", "")))


func _render_steps() -> void:
	if _steps_cards == null: return
	_title.text = _title_text()
	# An empty timeline collapses to one line instead of reserving the editor.
	_steps_split.visible = not _steps.is_empty()
	size_flags_vertical = Control.SIZE_FILL if _steps.is_empty() or _hosted else Control.SIZE_EXPAND_FILL
	_selected_card = null
	for child in _steps_cards.get_children():
		_steps_cards.remove_child(child)
		child.queue_free()
	for i in _steps.size():
		var step: Dictionary = _steps[i]
		var act: Dictionary = step.get("action", {}) as Dictionary
		var unchosen := str(step.get("kind", "")) != "call-scenario-action" and Steps.unchosen(int(act.get("rawOpcode", act.get("code", 0))), int(act.get("targetNativeId", 0)), _targets)
		var card := Steps.build_card(i, step, i == _selected_index, _step_name(step), _step_issue(step), _target_text(step), self, _select_step, unchosen)
		_steps_cards.add_child(card)
		if i == _selected_index:
			_selected_card = card
	_move_up_btn.disabled = _selected_index <= 0
	_move_down_btn.disabled = _selected_index < 0 or _selected_index >= _steps.size() - 1
	_remove_btn.disabled = _selected_index < 0
	_request_targets()
	# Scrolls on the next frame, after layout has measured a newly added card.
	if is_inside_tree() and not get_tree().process_frame.is_connected(_scroll_selected_into_view):
		get_tree().process_frame.connect(_scroll_selected_into_view, CONNECT_ONE_SHOT)


func _step_name(step: Dictionary) -> String:
	if str(step.get("kind", "")) == "call-scenario-action":
		var action_id := str(step.get("action_id", ""))
		return str(_find_action_meta(action_id).get("name", action_id))
	var act: Dictionary = step.get("action", {}) as Dictionary
	return _targets.code_name(int(act.get("rawOpcode", act.get("code", 0))))


func _target_text(step: Dictionary) -> String:
	return Steps.target_text(step.get("action", {}) as Dictionary, _targets)


func _request_targets() -> void:
	_targets.refresh_if_stale()
	for step in _steps:
		var act: Dictionary = (step as Dictionary).get("action", {}) as Dictionary
		if str(step.get("kind", "")) == "call-scenario-action": continue
		var opcode := int(act.get("rawOpcode", act.get("code", 0)))
		var id := int(act.get("targetNativeId", 0))
		if _targets.existence(opcode, id) == -1: _targets.request(opcode, id)


# Target reads can answer while a render is still running, so their refresh
# waits for the frame's idle time and happens once.
func _queue_target_refresh() -> void:
	if _refresh_queued: return
	_refresh_queued = true
	_refresh_after_targets.call_deferred()


func _refresh_after_targets() -> void:
	_refresh_queued = false
	if _steps_cards == null or _steps.is_empty(): return
	_render_steps()
	# Rebuilding the inspector would close a target picker the author has open.
	if not _classic_box.find_children("*", "Button", true, false).any(func(button): return button.has_method("is_open") and button.is_open()):
		_render_selected_step()
	draft_changed.emit()


# A hosted panel does not scroll itself; the host's nearest scroll does. The
# view starts at the STEPS section when it and the card fit, and otherwise at
# a card's top edge, so a header pinned above the scroll never cuts a card,
# the step toolbar or the step heading in half.
func _scroll_selected_into_view() -> void:
	if _selected_card == null or not is_instance_valid(_selected_card) or not is_inside_tree(): return
	var scroll: ScrollContainer = _steps_scroll if not _hosted else _host_scroll()
	if scroll == null: return
	# Content coordinates: positions measured before the scroll moves.
	var origin := scroll.global_position.y - scroll.scroll_vertical
	var section := (global_position.y if _hosted else _steps_cards.global_position.y) - origin
	var card_top := _selected_card.global_position.y - origin
	var low := card_top + _selected_card.size.y - scroll.size.y
	if low <= section:
		scroll.scroll_vertical = int(maxf(section, 0.0))
		return
	# StepsTail lets the scroll reach a card edge; failing that, the nearest
	# edge above wins, which keeps the selected card's title in view.
	var high := minf(card_top, scroll.get_v_scroll_bar().max_value - scroll.size.y)
	var wanted := clampf(scroll.scroll_vertical, low, high)
	var best := -1.0
	for card in _steps_cards.get_children():
		var top: float = (card as Control).global_position.y - origin
		if top > high or card.is_queued_for_deletion(): continue
		var fits := top >= low
		if best < 0.0 or (fits and (best < low or absf(top - wanted) < absf(best - wanted))) or (not fits and best < low and top > best): best = top
	scroll.scroll_vertical = int(maxf(best, 0.0))


func _host_scroll() -> ScrollContainer:
	var node := get_parent()
	while node != null:
		if node is ScrollContainer and (node as ScrollContainer).vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED: return node
		node = node.get_parent()
	return null


func _select_step(index: int) -> void:
	_selected_index = index
	_render_steps()
	_render_selected_step()


func _render_selected_step() -> void:
	for box in [_args_box, _classic_box]:
		for child in box.get_children():
			box.remove_child(child)
			child.queue_free()
	# Preview and status always describe the current timeline; a stale preview
	# from the previously opened record must never survive an empty one.
	_status_label.text = _status_text()
	if _selected_index < 0 or _selected_index >= _steps.size():
		_step_kind_label.text = "No steps yet" if _steps.is_empty() else "Select a step"
		_step_kind_badge.visible = false
		_action_picker_row.visible = false
		_classic_box.visible = false
		_open_script_btn.visible = false
		_preview_card.visible = false
		return
	_preview_card.visible = true
	var step: Dictionary = _steps[_selected_index] as Dictionary
	if str(step.get("kind", "")) != "call-scenario-action":
		_render_classic_inspector(step)
		return
	var action_id := str(step.get("action_id", ""))
	_step_kind_label.text = "Step %d · Call Scenario Action" % (_selected_index + 1)
	_show_badge("SCENARIO ACTION", "call")
	_action_picker_row.visible = true
	_classic_box.visible = false
	_open_script_btn.visible = not action_id.is_empty()
	_rebuild_action_option()
	_select_action_option(action_id)
	var meta := _find_action_meta(action_id)
	var args: Dictionary = step.get("arguments", {}) as Dictionary
	for raw_p in meta.get("parameters", []) as Array:
		Inspector.parameter_row(_args_box, raw_p as Dictionary, args, _set_arg_literal)
	_render_call_preview(action_id, meta)


func _render_call_preview(action_id: String, meta: Dictionary) -> void:
	var step_count_val := int(meta.get("stepCount", 0))
	var callers := int(meta.get("callerCount", 0))
	var desc := str(meta.get("description", "")).strip_edges()
	var desc_line := ("\n" + desc) if not desc.is_empty() and desc != str(meta.get("name", "")) else ""
	_preview_heading.text = "WHAT IT DOES · %s" % str(meta.get("name", action_id)).to_upper()
	_preview_label.text = "%d %s · called from %d %s · %s%s" % [
		step_count_val, "step" if step_count_val == 1 else "steps", callers, "place" if callers == 1 else "places",
		str(meta.get("visibility", "public")).capitalize(), desc_line]


func _show_badge(text: String, color_name: String) -> void:
	_step_kind_badge.text = text
	_step_kind_badge.add_theme_color_override("font_color", get_theme_color(color_name, "TimelineCard"))
	_step_kind_badge.visible = true


func _render_classic_inspector(step: Dictionary) -> void:
	var act: Dictionary = step.get("action", {}) as Dictionary
	var opcode := int(act.get("rawOpcode", act.get("code", 0)))
	_step_kind_label.text = "Step %d · %s" % [_selected_index + 1, _targets.code_name(opcode)]
	_show_badge("CLASSIC CODE", "classic")
	_action_picker_row.visible = false
	_classic_box.visible = true
	_open_script_btn.visible = false
	# A host that cannot change routes (an encounter editor) gets no "Open …" button.
	var route := Callable(route_requested.emit) if route_requested.has_connections() else Callable()
	Inspector.classic_rows(_classic_box, act, _targets, _step_issue(step), func(id): _set_classic_field("targetNativeId", id), route)
	_preview_heading.text = "WHAT IT DOES"
	_preview_label.text = "%s · %s\nClassic codes run in order with Scenario Action calls and may go past eight." % [_targets.code_name(opcode), _target_text(step)]


func _status_text() -> String:
	var count := _steps.size()
	if count == 0: return "No steps yet · %s" % ("add a Scenario Action call or a Classic code" if not _public_actions.is_empty() else "create a Scenario Action to call, or add a Classic code")
	var issues := draft_issues().size()
	return "%d step%s · %s" % [count, "" if count == 1 else "s", "no issues" if issues == 0 else "%d issue%s" % [issues, "" if issues == 1 else "s"]]


func _set_classic_field(field: String, val: int) -> void:
	if _selected_index < 0 or _selected_index >= _steps.size(): return
	var step: Dictionary = _steps[_selected_index] as Dictionary
	var act: Dictionary = (step.get("action", {}) as Dictionary).duplicate(true)
	act[field] = val
	step["action"] = act
	_steps[_selected_index] = step
	_mark_dirty()
	_render_steps()
	_render_selected_step.call_deferred()


func _set_arg_literal(param_name: String, kind: String, value: Variant) -> void:
	if _selected_index < 0 or _selected_index >= _steps.size(): return
	var step: Dictionary = _steps[_selected_index] as Dictionary
	var args: Dictionary = (step.get("arguments", {}) as Dictionary).duplicate(true)
	args[param_name] = {"kind": "literal", "value": {"kind": kind, "value": value}}
	step["arguments"] = args
	_steps[_selected_index] = step
	_mark_dirty()
	_render_steps()


func _add_call_step() -> void:
	if _steps.size() >= 4096 or _public_actions.is_empty(): return
	var first_id := str((_public_actions[0] as Dictionary).get("id", ""))
	var args := Steps.default_args_for(_find_action_meta(first_id))
	_steps.append({"kind": "call-scenario-action", "action_id": first_id, "arguments": args})
	_selected_index = _steps.size() - 1
	_mark_dirty()
	_render_steps()
	_render_selected_step()


func _add_classic_step() -> void:
	if _steps.size() >= 4096: return
	_steps.append({"kind": "classic", "action": {"slot": mini(_steps.size(), 255), "rawOpcode": 1, "targetNativeId": 0}})
	_selected_index = _steps.size() - 1
	_mark_dirty()
	_render_steps()
	_render_selected_step()


func _move_selected(delta: int) -> void:
	var next := _selected_index + delta
	if _selected_index < 0 or next < 0 or next >= _steps.size(): return
	var item: Dictionary = _steps[_selected_index]
	_steps[_selected_index] = _steps[next]
	_steps[next] = item
	_selected_index = next
	_mark_dirty()
	_render_steps()
	_render_selected_step()


func _remove_selected() -> void:
	if _selected_index < 0 or _selected_index >= _steps.size(): return
	_steps.remove_at(_selected_index)
	_selected_index = mini(_selected_index, _steps.size() - 1)
	_mark_dirty()
	_render_steps()
	_render_selected_step()


func _on_action_chosen(index: int) -> void:
	if _selected_index < 0 or _selected_index >= _steps.size(): return
	var new_id := str(_action_option.get_item_metadata(index))
	var step: Dictionary = _steps[_selected_index] as Dictionary
	step["action_id"] = new_id
	step["arguments"] = Steps.default_args_for(_find_action_meta(new_id))
	_steps[_selected_index] = step
	_mark_dirty()
	_render_steps()
	_render_selected_step()


func _on_open_script() -> void:
	if _selected_index < 0 or _selected_index >= _steps.size(): return
	var slug := str((_steps[_selected_index] as Dictionary).get("action_id", ""))
	if not slug.is_empty():
		open_scenario_action_requested.emit(slug)


func _emit_apply() -> void:
	if _owner_id.is_empty(): return
	timeline_apply_requested.emit(_owner_id, current_timeline_payload())


func _mark_dirty() -> void:
	if _updating: return
	_dirty = true
	_apply_btn.disabled = false
	draft_changed.emit()


# A step naming an action the picker cannot offer shows why, disabled, so the
# author sees the problem instead of a silently different choice.
func _select_action_option(action_id: String) -> void:
	_action_option.remove_theme_color_override("font_color")
	for idx in _action_option.item_count:
		if str(_action_option.get_item_metadata(idx)) == action_id:
			_action_option.select(idx)
			return
	var problem := _action_problem(action_id)
	_action_option.add_item(problem.get_slice(":", 0) if not problem.is_empty() else "Missing action %s" % action_id)
	_action_option.set_item_metadata(_action_option.item_count - 1, action_id)
	_action_option.set_item_disabled(_action_option.item_count - 1, true)
	_action_option.select(_action_option.item_count - 1)
	_action_option.add_theme_color_override("font_color", get_theme_color("issue", "TimelineCard"))


# Why a called action cannot run here, or "" when it can. While no catalog is
# known, nothing is claimed missing.
func _action_problem(action_id: String) -> String:
	if _all_summaries.is_empty(): return ""
	var meta := _find_action_meta(action_id)
	if meta.is_empty(): return "Missing action %s: choose a Scenario Action" % action_id
	return _availability_problem(meta)


func _availability_problem(meta: Dictionary) -> String:
	var name := str(meta.get("name", meta.get("id", "")))
	if str(meta.get("visibility", "public")) != "public": return "Scenario Action %s is private: choose a public one" % name
	var contexts: Array = meta.get("allowedContexts", []) as Array
	if not contexts.is_empty() and not contexts.has(_allowed_context): return "Scenario Action %s is not allowed here: choose another" % name
	return ""


func _find_action_meta(action_id: String) -> Dictionary:
	for item in _all_summaries:
		var d: Dictionary = item as Dictionary
		if str(d.get("id", "")) == action_id: return d
	return {}
