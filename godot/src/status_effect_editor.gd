class_name ProvidenceStatusEffectEditor
extends MarginContainer
## Native Godot Status Effects & Shapeshift Forms workbench (`rules.status-effects`).
## The fixed frame, the Identity card and the Form card are scenes; the traits,
## modifiers and summary cards are built at runtime because their rows change
## with the selected effect. Sibling routes live in the shell tabs.
##
## Draft lifecycle: edits are checked by the core (`status-effect.check-draft`)
## after a short pause; only the latest check may mark fields, and opening another
## record drops any check still in flight. Apply waits for a pending check so it
## never stores a draft the core has not seen.
##
## New and Duplicate stage an unapplied effect whose ID stays editable until
## Apply, which creates it and never replaces another record. "Create action for
## this hook" stages a Scenario Action the same Apply creates, so Revert or
## opening another record leaves nothing behind and one Undo removes both.

signal route_requested(tab_index: int)
signal target_switch_requested(target: String)
signal effect_open_requested(effect_id: String)
## `options` carries `create` and `newActions` for the core's single Apply step.
signal effect_upsert_requested(effect: Dictionary, options: Dictionary)
signal effect_delete_requested(effect_id: String)
signal open_script_requested(action_id: String)
signal caller_open_requested(source_identity: String)
signal apply_state_changed(can_apply: bool)
## Asks the shell to resolve unapplied changes before `action` runs.
signal navigation_requested(action: Callable, destination: String)
## Asks the core to check `effect`; `saved_id` is empty for an unapplied effect.
signal draft_check_requested(saved_id: String, effect: Dictionary, new_action_ids: Array, sequence: int)
signal icon_choice_requested(slot: String, current: int)
signal icon_preview_requested(slot: String, value: int)
signal icon_open_requested(slot: String)
## Replaces the shell status line; empty clears a message Revert made stale.
signal status_requested(message: String)

const DrawerScript = preload("res://src/status_effect_drawer.gd")
const IconField = preload("res://src/status_effect_icon_field.gd")
const Guard = preload("res://src/status_effect_target_guard.gd")
const ListScript = preload("res://src/status_effect_list.gd")
const IdentityCard = preload("res://src/status_effect_identity_card.gd")
const FormOverlayScript = preload("res://src/status_effect_form_overlay.gd")
const RuleRows = preload("res://src/status_effect_rule_rows.gd")
const UNTITLED := "Untitled effect"

var _authoring_target := "classic-compatible"
var _document: Dictionary = {}
var _draft_effect: Dictionary = {}
var _used_by: Array = []
var _dirty := false
var _updating := false
# A staged New or Duplicate: unapplied, and Revert returns to `_return_document`
# (the record it came from, or none).
var _staged_new := false
var _return_document: Dictionary = {}
# Hook actions staged in this draft, keyed by hook; Apply creates those still bound.
var _staged_actions: Dictionary = {}
# The list catalog's hook actions and action names, so an effect staged with no
# record open (the scenario's first) can still bind existing actions.
var _catalog_hook_actions: Array = []
var _catalog_action_names: Dictionary = {}
var _check_sequence := 0
var _checking := false
var _applying := false

@onready var _list: ListScript = %LeftRail
@onready var _identity: IdentityCard = %IdentityCard
@onready var _form_overlay: FormOverlayScript = %FormOverlay
var _rows := RuleRows.new()
var _summary_text: Label
var _summary_callers_box: HBoxContainer
var _drawer: DrawerScript
var _delete_confirm: ConfirmationDialog
var _field_issues := preload("res://src/rule_field_issues.gd").new()
var _field_result: Dictionary = {}
var _spell_names: Dictionary = {}
# Coalesces typing into one core check of the latest draft.
var _check_timer := Timer.new()


func route_identity() -> String: return "rules.status-effects"
func workbench_title() -> String: return "CHARACTERS & MAGIC / STATUS EFFECTS"
func apply_label() -> String: return "Apply status effect"
func owns_apply_action() -> bool: return true
func has_unapplied_changes() -> bool: return _dirty
func can_apply_draft() -> bool:
	return _dirty and _authoring_target == "rebuilt-enhanced" and not _draft_effect.is_empty() and _issue_count() == 0
func current_effect_id() -> String: return str(_draft_effect.get("id", ""))
func current_effect_name() -> String:
	return _identity.display_name() if not _identity.display_name().is_empty() else UNTITLED
func is_copy_pending() -> bool: return _staged_new
func navigation_subject() -> String: return "Status effect “%s”" % current_effect_name()


func _ready() -> void:
	resized.connect(queue_redraw)
	%NewEffectButton.pressed.connect(_guarded.bind(create_new_effect, "creating a status effect"))
	_list.effect_selected.connect(func(effect_id: String):
		if effect_id == current_effect_id() and not _staged_new: return
		_guarded(effect_open_requested.emit.bind(effect_id), "opening another status effect"))
	%DuplicateEffect.pressed.connect(_guarded.bind(_duplicate_current, "duplicating this status effect"))
	%DeleteEffect.pressed.connect(_confirm_delete)
	%ApplyEffect.pressed.connect(apply_current)
	%RevertEffect.pressed.connect(discard_draft)
	%FirstIssue.pressed.connect(_field_issues.focus_first)
	_check_timer.one_shot = true
	_check_timer.wait_time = 0.25
	_check_timer.timeout.connect(_request_check)
	add_child(_check_timer)
	%TargetGuardPanel.add_child(Guard.build(func(): route_requested.emit(ProvidenceRouteCatalog.tab_for_route("rules.spells")), func(): target_switch_requested.emit("rebuilt-enhanced")))
	_identity.changed.connect(_mark_dirty)
	_identity.kind_changed.connect(_sync_form_overlay_visibility)
	connect_icon_field(_identity.badge, "badge")
	_form_overlay.overlay_changed.connect(_mark_dirty)
	for slot in ["portrait", "token"]: connect_icon_field(_form_overlay.icon_field(slot), slot)
	_rows.build(_card)
	_rows.changed.connect(_mark_dirty)
	%CenterCards.move_child(%FormOverlay, 2)
	_build_summary_card()
	_build_drawer()
	_build_dialogs()
	set_authoring_target(_authoring_target)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), get_theme_stylebox("panel", "ItemPanel").bg_color)


func set_authoring_target(target: String) -> void:
	_authoring_target = target
	var enhanced := target == "rebuilt-enhanced"
	%ClassicLockedSidebar.visible = not enhanced
	for node in [%InventoryHeader, %FilterInput, %FilterRow, %EffectsScroll, %EffectsStatus, %AuthoringHost]: node.visible = enhanced
	%TargetGuardPanel.visible = not enhanced
	if enhanced: _list.render()
	_refresh_state()


func set_catalog(catalog: Dictionary) -> void:
	var stats := (catalog.get("knownStats", []) as Array).duplicate()
	_rows.set_known_stats(stats)
	_form_overlay.set_known_stats(stats)
	_form_overlay.set_damage_types(catalog.get("damageTypes", {}) as Dictionary)
	_catalog_hook_actions = (catalog.get("eligibleHookActions", []) as Array).duplicate(true)
	_catalog_action_names = (catalog.get("actionNames", {}) as Dictionary).duplicate()


func set_spell_choices(rows: Array) -> void:
	_spell_names.clear()
	for row in rows: _spell_names[str(row.get("identity", ""))] = str(row.get("name", ""))
	_form_overlay.set_spell_choices(rows)


func set_summaries(items: Array) -> void:
	_list.set_summaries(items)


## Shows `doc` as the applied record. Hooks opened with "+ Bind hook…" survive a
## reload of the same record unless `keep_pending` is false (Revert).
func set_document(doc: Dictionary, keep_pending := true) -> void:
	_updating = true
	var same_record := keep_pending and not doc.is_empty() and str(doc.get("effect", {}).get("id", "")) == current_effect_id()
	_document = doc.duplicate(true)
	_draft_effect = (doc.get("effect", {}) as Dictionary).duplicate(true)
	_used_by = (doc.get("usedBy", []) as Array).duplicate(true)
	_dirty = false
	_staged_new = false
	_return_document = {}
	_staged_actions = {}
	# A check still in flight belongs to the previous draft.
	_check_sequence += 1
	_checking = false
	_check_timer.stop()
	_field_result = {"fieldIssues": doc.get("fieldIssues", [])}
	var has_effect := not _draft_effect.is_empty()
	%EmptyNotice.visible = not has_effect
	%CenterCards.visible = has_effect
	%Header.visible = has_effect
	_identity.set_id_editable(false)
	if has_effect: _bind_draft_to_controls()
	var names: Dictionary = (doc.get("actionNames", {}) as Dictionary).duplicate()
	names.merge(_spell_names)
	_drawer.set_names(names)
	_drawer.set_data(_draft_effect.get("hooks", {}) as Dictionary, doc.get("eligibleHookActions", []) as Array, _used_by, same_record)
	_updating = false
	_list.set_pending({})
	_list.set_current(current_effect_id())
	_show_field_issues()
	_refresh_state()


## Marks the fields the latest core check named. Older results are ignored.
func show_field_issues(result: Dictionary, sequence: int) -> void:
	if sequence != _check_sequence: return
	_checking = false
	if result.has("fieldIssues"): _field_result = result.duplicate(true)
	_show_field_issues()
	_refresh_state()


func clear_document() -> void:
	set_document({})


## Ends the Apply that `effect_upsert_requested` started, whatever its result.
func finish_apply() -> void:
	_applying = false


## Stages a new Instant rule-modifier action named for the effect and hook and
## binds it; nothing reaches the project until Apply.
func stage_hook_action(hook_key: String) -> void:
	if _draft_effect.is_empty(): return
	var action_id := _free_action_id(hook_key, "")
	_staged_actions[hook_key] = {"id": action_id, "name": _hook_action_name(hook_key), "visibility": "public",
		"category": "story", "parameters": [], "returnType": "void", "allowedContexts": ["rule-modifier"], "body": []}
	_drawer.bind_staged_action(hook_key, {"id": action_id, "name": _hook_action_name(hook_key), "yields": false})


# `<effect>_<hook>`, numbered past every existing or other staged action ID.
func _free_action_id(hook_key: String, own_id: String) -> String:
	var taken: Array = (_document.get("actionNames", {}) as Dictionary).keys() + _catalog_action_names.keys() + _drawer.action_ids()
	taken.erase(own_id)
	var base := ("%s_%s" % [current_effect_id(), hook_key.to_snake_case()]).to_lower()
	var action_id := base
	var n := 2
	while taken.has(action_id):
		action_id = "%s_%d" % [base, n]
		n += 1
	return action_id


# Staged hook actions follow the effect: a renamed effect or a retyped ID renames them.
func _restage_actions() -> void:
	var hooks: Dictionary = (_draft_effect.get("hooks", {}) as Dictionary).duplicate(true)
	for hook_key in _staged_actions:
		var action: Dictionary = _staged_actions[hook_key]
		var old_id := str(action.id)
		if str(hooks.get(hook_key, "")) != old_id: continue
		var new_id := _free_action_id(hook_key, old_id)
		var name := _hook_action_name(hook_key)
		if new_id == old_id and name == str(action.get("name", "")): continue
		action["id"] = new_id
		action["name"] = name
		hooks[hook_key] = new_id
		_drawer.restage_action(hook_key, old_id, {"id": new_id, "name": name, "yields": false})
	_draft_effect["hooks"] = hooks


func _hook_action_name(hook_key: String) -> String:
	return "%s · %s" % [current_effect_name(), DrawerScript.hook_label(hook_key)]


## Staged hook actions still bound in the draft, named from the current effect name.
func _new_actions() -> Array:
	var hooks: Dictionary = _draft_effect.get("hooks", {})
	var actions: Array = []
	for hook_key in _staged_actions:
		var action: Dictionary = (_staged_actions[hook_key] as Dictionary).duplicate(true)
		if str(hooks.get(hook_key, "")) != str(action.id): continue
		action["name"] = _hook_action_name(hook_key)
		action["description"] = "Runs at “%s” for the %s status effect." % [DrawerScript.hook_label(hook_key), current_effect_name()]
		actions.append(action)
	return actions


func create_new_effect() -> void:
	if _authoring_target != "rebuilt-enhanced": return
	var existing_ids := _list.ids()
	var n := existing_ids.size() + 1
	while existing_ids.has("custom_effect_%d" % n): n += 1
	_stage({"id": "custom_effect_%d" % n, "name": "New status effect",
		"description": "Describe what players see on this status effect.", "iconResource": "",
		"kind": "buff", "tags": ["magic"], "combatOnly": false, "clearOnDeath": true,
		"durationUnit": "rounds", "defaultDuration": 5, "stackMode": "refresh", "maxStacks": 1,
		"formPriority": 0, "impliesConditions": [], "modifiers": [], "hooks": {}}, _document.duplicate(true))


# Stages an unapplied copy under the next free `<id>_copy`, `<id>_copy_2`… ID.
func _duplicate_current() -> void:
	if _draft_effect.is_empty() or _staged_new: return
	var copy := _collect_payload()
	var ids := _list.ids()
	var base := "%s_copy" % str(copy.get("id", "effect"))
	var candidate := base
	var n := 2
	while ids.has(candidate):
		candidate = "%s_%d" % [base, n]
		n += 1
	copy["id"] = candidate
	copy["name"] = "%s (copy)" % current_effect_name()
	_stage(copy, _document.duplicate(true))


func _stage(effect: Dictionary, return_to: Dictionary) -> void:
	var source := return_to if not return_to.is_empty() else {"eligibleHookActions": _catalog_hook_actions, "actionNames": _catalog_action_names}
	set_document({"effect": effect, "eligibleHookActions": source.get("eligibleHookActions", []),
		"actionNames": source.get("actionNames", {})}, false)
	_staged_new = true
	_return_document = return_to
	_identity.set_id_editable(true)
	_dirty = true
	_list.set_pending(_pending_summary())
	_refresh_state()
	_request_check()


## Applies the draft once the core has checked it; a check still pending runs
## first. Returns when the controller has finished the Apply.
func apply_current() -> void:
	if _draft_effect.is_empty() or _applying: return
	if not _check_timer.is_stopped(): _request_check()
	while _checking and is_inside_tree(): await get_tree().process_frame
	if not can_apply_draft(): return
	_restage_actions()
	_applying = true
	effect_upsert_requested.emit(_collect_payload(), {"create": _staged_new, "newActions": _new_actions()})
	while _applying and is_inside_tree(): await get_tree().process_frame


func commit_selected() -> void:
	await apply_current()


func discard_draft() -> void:
	status_requested.emit("")
	if not _staged_new:
		if not _document.is_empty(): set_document(_document, false)
		return
	var return_to := _return_document
	if not return_to.is_empty(): set_document(return_to, false)
	else:
		clear_document()
		var ids := _list.ids()
		if not ids.is_empty(): effect_open_requested.emit(ids[0])


func focus_first_modifier_value() -> void:
	var field := _rows.modifier_control(0)
	if field is SpinBox: (field as SpinBox).get_line_edit().grab_focus()


func accept_icon(slot: String, value: int) -> void:
	var field := _icon_field(slot)
	if field != null: field.choose(value)


func show_icon(slot: String, texture: Texture2D, label: String) -> void:
	var field := _icon_field(slot)
	if field != null: field.show_preview(texture, label)


func _icon_field(slot: String) -> IconField:
	return _identity.badge if slot == "badge" else _form_overlay.icon_field(slot)


func connect_icon_field(field: IconField, slot: String) -> void:
	field.choose_requested.connect(func(current: int): icon_choice_requested.emit(slot, current))
	field.preview_requested.connect(func(value: int): icon_preview_requested.emit(slot, value))
	field.open_requested.connect(func(): icon_open_requested.emit(slot))
	field.changed.connect(_mark_dirty)


func _guarded(action: Callable, destination: String) -> void:
	if _dirty and navigation_requested.has_connections(): navigation_requested.emit(action, destination)
	else: action.call()


func _pending_summary() -> Dictionary:
	return {"id": current_effect_id(), "name": _identity.display_name(), "kind": _identity.kind()}


func _build_dialogs() -> void:
	_delete_confirm = ConfirmationDialog.new()
	_delete_confirm.title = "Delete status effect"
	_delete_confirm.ok_button_text = "Delete"
	_delete_confirm.confirmed.connect(func():
		if not _draft_effect.is_empty(): effect_delete_requested.emit(current_effect_id()))
	add_child(_delete_confirm)


func _confirm_delete() -> void:
	if _draft_effect.is_empty(): return
	var callers: Array[String] = []
	for ref in _used_by: callers.append("• " + _drawer.format_caller(str(ref.get("source", ""))))
	_delete_confirm.dialog_text = "Delete “%s”?\n\n%s" % [current_effect_name(),
		"Nothing in this scenario uses it." if callers.is_empty() else "These callers will report a missing effect:\n" + "\n".join(callers)]
	_delete_confirm.popup_centered(Vector2i(520, 0))


func _request_check() -> void:
	_check_timer.stop()
	if not _dirty or _draft_effect.is_empty(): return
	_check_sequence += 1
	_checking = true
	var saved_id := "" if _staged_new else str(_document.get("effect", {}).get("id", ""))
	draft_check_requested.emit(saved_id, _collect_payload(), _new_actions().map(func(action): return str(action.id)), _check_sequence)


func _issue_count() -> int:
	return (_field_result.get("fieldIssues", []) as Array).size()


func _show_field_issues() -> void:
	var grouped: Dictionary = _field_issues.group({"fieldIssues": _field_result.get("fieldIssues", [])})
	var keyed: Array = []
	for field in grouped: keyed.append_array(grouped[field])
	# Saved-record diagnostics repeat field rules; only the rest belong in the notice.
	var notes: Array = []
	for diagnostic in ([] if _dirty else _document.get("diagnostics", [])):
		var text := str(diagnostic.get("message", diagnostic)) if diagnostic is Dictionary else str(diagnostic)
		text = text.get_slice("] ", 1) if text.begins_with("[") and text.contains("] ") else text
		if not text in keyed: notes.append(text)
	if not notes.is_empty(): grouped[""] = notes
	var unplaced := _field_issues.show(grouped, _issue_control, %IssueCount, %FirstIssue)
	%IssueNotice.text = "\n".join(unplaced)
	%IssueNotice.visible = not _draft_effect.is_empty() and not unplaced.is_empty()


# Core paths name record fields: ["name"], ["modifiers", 2, "value"], ["hooks", "onExpire"], ["formOverlay", …].
func _issue_control(path: Variant) -> Control:
	if not path is Array or (path as Array).is_empty(): return null
	match str(path[0]):
		"formOverlay": return _form_overlay.issue_control((path as Array).slice(1))
		"impliesConditions": return _rows.traits_heading
		"modifiers": return _rows.modifier_control(int(path[1]) if path.size() > 1 else -1)
		"hooks": return _drawer.hook_picker(str(path[1])) if path.size() > 1 else null
	return _identity.issue_control(str(path[0]))


func _build_summary_card() -> void:
	var body := _card("EFFECTIVE SUMMARY")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	body.add_child(row)
	_summary_text = Label.new()
	_summary_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_summary_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_summary_text)
	_summary_callers_box = HBoxContainer.new()
	row.add_child(_summary_callers_box)


func _build_drawer() -> void:
	_drawer = DrawerScript.new()
	_drawer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_drawer.hook_binding_changed.connect(func(hook_key: String, action_id: String):
		var hooks: Dictionary = (_draft_effect.get("hooks", {}) as Dictionary).duplicate(true)
		if action_id.is_empty(): hooks.erase(hook_key)
		else: hooks[hook_key] = action_id
		_draft_effect["hooks"] = hooks
		_mark_dirty())
	_drawer.open_script_requested.connect(func(aid: String): open_script_requested.emit(aid))
	_drawer.new_hook_action_requested.connect(stage_hook_action)
	_drawer.caller_open_requested.connect(func(src: String): caller_open_requested.emit(src))
	%DrawerHost.add_child(_drawer)


func _bind_draft_to_controls() -> void:
	var eff := _draft_effect
	%EffectTitle.text = str(eff.get("name", "")) if not str(eff.get("name", "")).is_empty() else UNTITLED
	%KindChip.text = ListScript.kind_label(str(eff.get("kind", "buff")))
	_identity.bind(eff)
	_rows.bind(eff)
	_sync_form_overlay_visibility()
	_refresh_summary()


func _sync_form_overlay_visibility() -> void:
	_form_overlay.set_state(_identity.kind() == "form", _identity.kind_text(), _draft_effect.get("formOverlay", null))


func _refresh_summary() -> void:
	var hook_count := 0
	for v in (_draft_effect.get("hooks", {}) as Dictionary).values():
		if not str(v).is_empty(): hook_count += 1
	%UsageChip.text = "%d hook%s · %d caller%s" % [hook_count, "" if hook_count == 1 else "s", _used_by.size(), "" if _used_by.size() == 1 else "s"]
	var parts: Array[String] = []
	var form_sum := _form_overlay.summary_line()
	if not form_sum.is_empty(): parts.append(form_sum)
	var active_traits := _rows.active_trait_count()
	if active_traits > 0: parts.append("%d inherited Classic trait%s" % [active_traits, "" if active_traits == 1 else "s"])
	var mods := _rows.modifier_count()
	if mods > 0: parts.append("%d stat modifier%s" % [mods, "" if mods == 1 else "s"])
	_summary_text.text = " · ".join(parts) if not parts.is_empty() else "No overrides or modifiers yet."
	for c in _summary_callers_box.get_children(): c.queue_free()
	for idx in mini(_used_by.size(), 2):
		var src := str(_used_by[idx].get("source", ""))
		var b := Button.new()
		b.text = "%s ↗" % _drawer.format_caller(src)
		b.tooltip_text = src
		b.pressed.connect(func(): caller_open_requested.emit(src))
		_summary_callers_box.add_child(b)


func _refresh_state() -> void:
	var has_effect := not _draft_effect.is_empty()
	%DraftStatus.text = "No status effect selected" if not has_effect else "● New effect, unapplied" if _staged_new else "● Unapplied changes" if _dirty else "No unapplied changes"
	%ApplyEffect.disabled = not can_apply_draft()
	%RevertEffect.disabled = not _dirty
	%DeleteEffect.disabled = not has_effect or _staged_new
	%DuplicateEffect.disabled = not has_effect or _staged_new or _issue_count() > 0
	%DuplicateEffect.tooltip_text = "Apply or revert the new effect before duplicating again." if _staged_new else "Fix the marked fields before duplicating." if _issue_count() > 0 else "Stage an editable copy with a new ID. The copy binds the same hook actions as the original."
	%NewEffectButton.disabled = _staged_new
	%NewEffectButton.tooltip_text = "Apply or revert the new effect first." if _staged_new else "Stage a new status effect; Apply adds it."
	apply_state_changed.emit(can_apply_draft())


func _collect_payload() -> Dictionary:
	var out := _draft_effect.duplicate(true)
	_identity.read_into(out)
	_rows.read_into(out)
	var ov: Variant = _form_overlay.read_overlay()
	if ov == null: out.erase("formOverlay")
	else: out["formOverlay"] = ov
	return _normalize_json_ints(out) as Dictionary


static func _normalize_json_ints(value: Variant) -> Variant:
	if value is float and is_finite(value) and value == floor(value): return int(value)
	if value is Dictionary:
		var res := {}
		for k in (value as Dictionary).keys(): res[k] = _normalize_json_ints((value as Dictionary)[k])
		return res
	if value is Array: return (value as Array).map(func(item): return _normalize_json_ints(item))
	return value


func _mark_dirty() -> void:
	if _updating: return
	_dirty = true
	# A staged effect's ID follows its editable field.
	if _staged_new: _draft_effect["id"] = _collect_payload().get("id", current_effect_id())
	if not _staged_actions.is_empty(): _restage_actions()
	%EffectTitle.text = current_effect_name()
	%KindChip.text = ListScript.kind_label(_identity.kind())
	if _staged_new: _list.set_pending(_pending_summary())
	_refresh_summary()
	_refresh_state()
	_check_timer.start()


func _card(heading: String) -> VBoxContainer:
	var card := PanelContainer.new()
	card.theme_type_variation = &"ItemEquipmentPanel"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	%CenterCards.add_child(card)
	var body := VBoxContainer.new()
	card.add_child(body)
	var top := HBoxContainer.new()
	body.add_child(top)
	var title := Label.new()
	title.text = heading
	title.theme_type_variation = &"ItemEquipmentHeading"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(title)
	return body
