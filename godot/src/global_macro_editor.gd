class_name ProvidenceGlobalMacroEditor
extends VBoxContainer

signal hooks_update_requested(hooks: Dictionary)
signal extra_action_point_open_requested(native_id: int)
signal compile_requested
signal selection_changed(hook_row: Dictionary)
signal reference_requested(hook: String, context: Dictionary)
signal preview_requested(identity: String, generation: int)
signal discovery_requested(direction: String)
signal apply_state_changed
signal create_for_hook_requested(hook: String)
# Delete runs in two steps: the controller re-reads the record and asks
# confirm_delete, and only the dialog's Delete emits delete_confirmed.
signal delete_created_requested(native_id: int)
signal delete_confirmed(native_id: int)

const HOOK_ORDER := ["start", "death", "quit", "shop", "temple"]
const Steps = preload("res://src/enhanced_timeline_steps.gd")
const Targets = preload("res://src/enhanced_timeline_targets.gd")
var commit_handler: Callable
var _draft: Dictionary = {}
var _baseline: Dictionary = {}
var _scripts: Dictionary = {}
var _missing_targets: Dictionary = {}
var _cards: Dictionary = {}
var _selected_hook := "start"
var _revision := 0
var _generation := 0
var _busy := false
var _unknown := false
var _loaded := false
var _enhanced := false
var _action_names := {}
# Extra Action Points made by + New this session, so Revert can say they remain.
var _created := {}
# Records Revert left unassigned and the workbench offers to delete. A reload
# or a saved assignment withdraws the offer.
var _offered: Array = []
# One delete button per offered record, kept across renders so focus survives.
var _offer_buttons: Dictionary = {}
# Names and checks the Classic targets of Enhanced steps in the preview.
var _targets: RefCounted = Targets.new()
var picker: Window:
	get: return %GlobalMacroPicker

func _ready() -> void:
	for card in %GlobalMacroAssignments.get_children():
		if not card.has_signal("choose_requested"): continue
		_cards[card.hook] = card
		card.selected.connect(select_hook.bind(card.hook))
		card.choose_requested.connect(_choose.bind(card.hook))
		card.clear_requested.connect(set_draft_target.bind(card.hook, null))
		card.open_requested.connect(_open_hook.bind(card.hook))
	%ApplyHooks.pressed.connect(commit_selected)
	%DiscardHooks.pressed.connect(discard_draft)
	%OpenSelectedXAP.pressed.connect(_open_hook.bind(""))
	%ChooseSelected.pressed.connect(func(): _choose(_selected_hook))
	%EmptyChoose.pressed.connect(func(): _choose(_selected_hook))
	%ClearSelected.pressed.connect(func(): set_draft_target(_selected_hook, null))
	%CreateForHook.pressed.connect(func(): create_for_hook_requested.emit(_selected_hook))
	%TraceSelectedXAP.pressed.connect(func(): discovery_requested.emit("incoming"))
	%DeleteConfirm.confirmed.connect(func(): delete_confirmed.emit(int(%DeleteConfirm.get_meta("native_id", -1))))
	# Deferred: a target read can answer while the preview is being built.
	_targets.changed.connect(_render, CONNECT_DEFERRED)
	visibility_changed.connect(func(): if not is_visible_in_tree(): _generation += 1; picker.cancel(false))
	set_document({})

func owns_apply_action() -> bool:
	return true

func set_enhanced_timeline_context(target: String, actions: Array) -> void:
	_enhanced = target == "rebuilt-enhanced"
	_action_names.clear()
	for action in actions: _action_names[str(action.get("id", ""))] = str(action.get("name", action.get("id", "")))
	_render()

## Same contract as the timeline panel's set_target_source.
func set_step_targets(source: Callable, revision: Callable) -> void:
	_targets.source = source
	_targets.stamp = revision


func set_classic_definitions(items: Array) -> void:
	_targets.set_definitions(items)

func route_identity() -> String:
	return "scripts.global-macros"

func focus_source(_source: String, _slot: int, field: String) -> bool:
	if not supports_source_field(field): return false
	var key := str({"startGame":"start", "partyDeath":"death", "endAdventure":"quit", "shop":"shop", "temple":"temple"}.get(field.get_slice(".", 2), "start"))
	select_hook(key)
	_choose_button().grab_focus()
	return true

func set_document(result: Dictionary, preserve_drafts := false) -> void:
	_generation += 1
	picker.cancel(false)
	_revision = int(result.get("revision", _revision))
	_loaded = not result.get("hooks", []).is_empty()
	_baseline.clear()
	for hook in HOOK_ORDER: _baseline[hook] = null
	for row in result.get("hooks", []): _baseline[str(row.hook)] = null if row.get("targetNativeId") == null else int(row.targetNativeId)
	if not preserve_drafts: _draft = _baseline.duplicate(true)
	_scripts.clear()
	for script in result.get("assignedScripts", []): _scripts[int(script.nativeId)] = script
	_missing_targets.clear()
	for target in _baseline.values():
		if target != null and not _scripts.has(int(target)): _missing_targets[int(target)] = true
	%GlobalMacroSourceEvidence.text = ""
	%GlobalMacroDraftValidation.text = ""
	_offer_delete([])
	_render()

func read_state() -> Dictionary:
	return _draft.duplicate(true)

func accept_saved_hooks(hooks: Dictionary) -> void:
	for hook in HOOK_ORDER:
		_baseline[hook] = null if hooks[hook] == null else str(hooks[hook]).get_slice(":", 1).to_int()
	_offer_delete([])
	_render()

func has_unapplied_changes() -> bool:
	return _draft != _baseline

func can_apply_draft() -> bool:
	return _loaded and not _busy and not _unknown and has_unapplied_changes()

func discard_draft() -> void:
	if _unknown or _busy: return
	var kept: Array = _created.keys().filter(func(id): return _draft.values().has(id) and not _baseline.values().has(id))
	_draft = _baseline.duplicate(true)
	_generation += 1
	picker.cancel()
	_tone(not kept.is_empty())
	%GlobalMacroDraftValidation.text = "" if kept.is_empty() else "Extra Action Point %s stays in Extra Action Points, unassigned." % ", ".join(kept.map(func(id): return "%03d" % id))
	_offer_delete(kept)
	_render()


# After Revert, each record + New made can be removed again. A record any hook
# draft names again is not offered.
func _offer_delete(native_ids: Array) -> void:
	_offered = native_ids.duplicate()
	_render_offers()


func _render_offers() -> void:
	var open := _offered.filter(func(id): return not _draft.values().has(id) and not _baseline.values().has(id))
	%DeleteOffers.visible = not open.is_empty()
	for id in _offer_buttons.keys():
		if open.has(id): continue
		(_offer_buttons[id] as Button).queue_free()
		_offer_buttons.erase(id)
	for id in open:
		if not _offer_buttons.has(id):
			var button := Button.new()
			button.text = "Delete Extra Action Point %03d…" % id
			button.custom_minimum_size.y = 30
			button.pressed.connect(func(): delete_created_requested.emit(int(id)))
			%DeleteOffers.add_child(button)
			_offer_buttons[id] = button
		(_offer_buttons[id] as Button).disabled = _busy or _unknown


## The controller re-read the record and found it safe to delete; `uses` says
## what still names it, if anything.
func confirm_delete(native_id: int, uses: String) -> void:
	%DeleteConfirm.set_meta("native_id", native_id)
	%DeleteConfirm.dialog_text = "Delete Extra Action Point %03d? %s Undo remains available." % [native_id, uses]
	%DeleteConfirm.popup_centered()
	%DeleteConfirm.get_cancel_button().grab_focus()


## The record was deleted, or (with `error`) is no longer safe to delete and
## stops being offered.
func accept_deleted(native_id: int, error: String) -> void:
	_tone(error.is_empty())
	_offered.erase(native_id)
	_render_offers()
	if not error.is_empty():
		%GlobalMacroDraftValidation.text = error
		return
	_created.erase(native_id)
	%GlobalMacroDraftValidation.text = "Extra Action Point %03d was deleted." % native_id


## + New made the Extra Action Point immediately; the hook takes it as a draft.
func accept_created(hook: String, native_id: int, steps_problem: String) -> void:
	_created[native_id] = true
	_offer_delete([])
	set_draft_target(hook, native_id)
	var made := "Extra Action Point %03d was created. Apply assigns it to the %s hook." % [native_id, hook.capitalize()]
	_tone(steps_problem.is_empty())
	%GlobalMacroDraftValidation.text = made if steps_problem.is_empty() else "%s Its Enhanced steps could not be started: %s" % [made, steps_problem]

func commit_selected() -> void:
	if not _loaded or _busy or _unknown or not has_unapplied_changes(): return
	var hooks := {}
	for hook in HOOK_ORDER: hooks[hook] = null if _draft[hook] == null else "extra-action-point:%d" % int(_draft[hook])
	if commit_handler.is_valid(): await commit_handler.call(hooks)
	else: hooks_update_requested.emit(hooks)

func set_draft_target(hook: String, target: Variant) -> void:
	if not _draft.has(hook) or _unknown or _draft[hook] == target: return
	_draft[hook] = target
	_generation += 1
	_render()
	_request_preview()

func accept_choice(choice: Dictionary, destination: Dictionary) -> void:
	if not context_matches(destination) or not choice.get("available", false): return
	var target: Variant = null if choice.get("identity") == "none" else int(choice.value)
	set_draft_target(str(destination.hook), target)

func context_matches(destination: Dictionary) -> bool:
	return _loaded and not _unknown and destination.get("generation", -1) == _generation and destination.get("revision", -1) == _revision and _draft.get(destination.get("hook")) == destination.get("target")

func select_hook(hook: String) -> void:
	if not _draft.has(hook): return
	_selected_hook = hook
	selection_changed.emit({"hook": hook, "targetNativeId": _draft[hook]})
	_render()
	_request_preview()

func _choose(hook: String) -> void:
	if not _loaded or _busy or _unknown: return
	var destination := {"field":"globalHook", "label":"Extra Action Point", "hook":hook,
		"destination":"Global Macros · %s hook" % hook.capitalize(), "currentValue":0 if _draft[hook] == null else int(_draft[hook]),
		"target":_draft[hook], "generation":_generation, "revision":_revision, "allowNone":true}
	reference_requested.emit(hook, destination)

func _request_preview() -> void:
	var identity := current_selection()
	if not identity.is_empty() and not _scripts.has(int(_draft[_selected_hook])):
		preview_requested.emit.call_deferred(identity, _generation)

func receive_preview(response: Dictionary, identity: String, generation: int) -> void:
	if generation != _generation or identity != current_selection(): return
	if response.get("ok", false):
		var script: Dictionary = response.result.extraActionPoint.duplicate(true)
		script["steps"] = response.result.get("steps", [])
		script["timeline"] = response.result.get("timeline")
		_scripts[int(script.nativeId)] = script
		_render()
	else:
		_tone(false)
		%GlobalMacroDraftValidation.text = str(response.get("error", "This Extra Action Point cannot be previewed."))

func current_selection() -> String:
	var target: Variant = _draft.get(_selected_hook)
	return "" if target == null else "extra-action-point:%d" % int(target)

func discovery_selection() -> Dictionary:
	return {"kind":"extra-action-point", "nativeId":str(_draft.get(_selected_hook, "")), "identity":current_selection(), "scope":"scenario"}

func _open_hook(hook: String) -> void:
	if not hook.is_empty(): select_hook(hook)
	var target: Variant = _draft.get(_selected_hook)
	if target != null and _scripts.has(int(target)): extra_action_point_open_requested.emit(int(target))

func _render() -> void:
	for hook in HOOK_ORDER:
		var target: Variant = _draft.get(hook)
		var script: Dictionary = _scripts.get(int(target), {}) if target != null else {}
		var description := str(script.get("descriptor", "")) if not script.is_empty() else ("Missing imported assignment" if target != null and _missing_targets.has(int(target)) else "Preview pending · select this hook")
		_cards[hook].present(target, description, not script.is_empty(), hook == _selected_hook, _busy or _unknown or not _loaded, target != _baseline.get(hook))
	var assigned := HOOK_ORDER.filter(func(hook): return _baseline.get(hook) != null).size()
	var pending := _dirty_count()
	%HookCount.text = "%d hooks · %d assigned%s" % [HOOK_ORDER.size(), assigned, " · %d pending" % pending if pending > 0 else ""]
	_render_offers()
	_render_preview()
	var dirty := has_unapplied_changes()
	%ApplyHooks.disabled = not can_apply_draft()
	%DiscardHooks.disabled = not dirty or _busy or _unknown
	var changed := _dirty_count()
	%DraftState.text = ("● Unapplied changes · %d hook%s" % [changed, "" if changed == 1 else "s"]) if dirty else "No unapplied changes"
	%DraftSummary.text = %DraftState.text
	apply_state_changed.emit()

func _dirty_count() -> int:
	var count := 0
	for hook in HOOK_ORDER: if _draft.get(hook) != _baseline.get(hook): count += 1
	return count

# An Enhanced timeline, when present, is what the hook runs; Classic previews
# list only the used slots of the eight.
func _render_preview() -> void:
	%PreviewTitle.text = "%s hook" % _selected_hook.capitalize()
	%PreviewCondition.text = "Runs when: %s" % _cards[_selected_hook].condition
	var target: Variant = _draft.get(_selected_hook)
	var script: Dictionary = _scripts.get(int(target), {}) if target != null else {}
	var locked := _busy or _unknown or not _loaded
	%SelectedAssignment.text = "No script" if target == null else _cards[_selected_hook].get_node("%Assignment").text
	%ChooseSelected.disabled = locked
	%ClearSelected.disabled = locked or target == null
	%EmptyChoose.disabled = locked
	%CreateForHook.visible = _enhanced
	%CreateForHook.disabled = locked
	%EmptyHookEnhanced.visible = _enhanced
	# An empty hook offers its choices once, in the empty panel.
	%EmptyHook.visible = target == null
	%AssignmentRow.visible = target != null
	for link in [%OpenSelectedXAP, %TraceSelectedXAP, %ViewFlow]: link.visible = target != null
	%OpenSelectedXAP.disabled = script.is_empty() or _busy or _unknown
	%TraceSelectedXAP.disabled = target == null or _busy or _unknown
	var rows := _preview_rows(script, target)
	%StepsHeading.visible = target != null
	%PreviewSteps.get_parent().visible = target != null
	%StepsHeading.text = rows.pop_front()
	%PreviewSteps.clear()
	# A row with an issue arrives as [text, true] and reads in the issue colour.
	for row in rows:
		%PreviewSteps.add_item(str(row[0]) if row is Array else str(row))
		if row is Array and bool(row[1]): %PreviewSteps.set_item_custom_fg_color(%PreviewSteps.item_count - 1, get_theme_color("font_color", "ScriptIssue"))

func _choose_button() -> Button:
	return %ChooseSelected if %AssignmentRow.visible else %EmptyChoose


func _preview_rows(script: Dictionary, target: Variant) -> Array:
	if target == null: return ["STEPS"]
	if script.is_empty():
		return ["STEPS", "Missing Extra Action Point · keep it or choose a replacement" if _missing_targets.has(int(target)) else "Reading the assigned Extra Action Point…"]
	var timeline: Variant = script.get("timeline")
	if timeline is Dictionary and timeline.has("steps"):
		var steps: Array = timeline.steps
		var rows: Array = ["ENHANCED STEPS · %d" % steps.size()]
		_targets.refresh_if_stale()
		for index in steps.size():
			var step: Dictionary = steps[index]
			var issue := Steps.issue(step, {}, "", _targets) if str(step.get("kind", "")) != "call-scenario-action" else ""
			rows.append(["%d  %s%s" % [index + 1, _enhanced_step_text(step), "\n    " + issue if not issue.is_empty() else ""], not issue.is_empty()])
		if steps.is_empty(): rows.append("No steps yet · open the Extra Action Point to add them")
		return rows
	var used: Array = script.get("steps", []).filter(func(step): return int(step.get("slot", -1)) >= 0 and not (step.get("definition", {}) as Dictionary).is_empty())
	var rows: Array = ["STEPS · %d OF 8 USED" % used.size()]
	for step in used:
		var definition: Dictionary = step.get("definition", {})
		rows.append("%d  %s\n    %s" % [int(step.get("slot", 0)) + 1, str(definition.get("label", "Step")), preload("res://src/action_step_presentation.gd").step_detail(step, definition)])
	if used.is_empty(): rows.append("No steps yet · open the Extra Action Point to add them")
	return rows

func set_operation_state(busy: bool, unknown: bool) -> void:
	_busy = busy
	_unknown = unknown
	_render()
	if unknown: picker.cancel(false); _tone(false); %GlobalMacroDraftValidation.text = "The write outcome is uncertain. Reopen this project before making further changes. Your draft is retained."

func show_failure(response: Dictionary) -> void:
	_tone(false)
	%GlobalMacroDraftValidation.text = ("Write outcome uncertain · reopen this project. Your draft is retained. " if _unknown else "") + str(response.get("error", "The Global Macro form could not be applied. Your draft is retained."))

# Validation and compilation live in the top bar, not in this workbench.
func set_compile_available(_available: bool, _reason := "") -> void:
	pass


# A notice about a record + New made reads as pending work, not as a failure.
func _tone(notice: bool) -> void:
	%GlobalMacroDraftValidation.add_theme_color_override("font_color", %GlobalMacroDraftValidation.get_theme_color("font_color", "ScriptPending" if notice else "ScriptIssue"))


func _enhanced_step_text(step: Dictionary) -> String:
	if str(step.get("kind", "")) == "call-scenario-action":
		var id := str(step.get("action_id", ""))
		return "Call %s" % str(_action_names.get(id, id))
	var act: Dictionary = step.get("action", {}) as Dictionary
	var opcode := int(act.get("rawOpcode", 0))
	if _targets.existence(opcode, int(act.get("targetNativeId", 0))) == -1: _targets.request(opcode, int(act.get("targetNativeId", 0)))
	return "%s · %s" % [_targets.code_name(opcode), Steps.target_text(act, _targets)]

func read_navigation_state() -> Dictionary:
	var focus := get_viewport().gui_get_focus_owner()
	return {"hook":_selected_hook,"previewScroll":%PreviewSteps.get_v_scroll_bar().value,"hookScroll":%HookScroll.scroll_vertical,"focus":str(get_path_to(focus)) if focus != null and is_ancestor_of(focus) else ""}

func restore_navigation_state(state: Dictionary) -> bool:
	select_hook(str(state.get("hook","start")))
	%PreviewSteps.get_v_scroll_bar().value = float(state.get("previewScroll",0))
	%HookScroll.scroll_vertical = int(state.get("hookScroll",0))
	var focus := get_node_or_null(NodePath(str(state.get("focus","")))) as Control
	if focus != null: focus.grab_focus()
	else: _choose_button().grab_focus()
	return true

func apply_theme(mode := "dark", density := "balanced") -> void:
	var controls := preload("res://src/story_text_theme.gd").new()
	controls.mode = mode; controls.density = density; theme = controls
	picker.theme = controls

func supports_source_field(field: String) -> bool:
	return field.begins_with("scenarioApplication.hooks.") and field.get_slice(".",2) in ["startGame","partyDeath","endAdventure","shop","temple"]
