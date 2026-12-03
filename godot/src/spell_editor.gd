class_name ProvidenceSpellEditor
extends MarginContainer

signal document_applied(result: Dictionary)
signal route_requested(tab_index: int)
signal navigation_requested(action: Callable)
signal catalog_requested(query: Dictionary)
signal open_requested(identity: String)
signal record_requested(kind: String)
signal recovery_requested
signal saved_version_requested
signal draft_edited
signal selection_changed(definition: Dictionary)
signal used_by_requested(reference: Dictionary)
signal uses_page_requested(offset: int)
signal script_hooks_refresh_requested(owner_kind: String, owner_id: String, owner_label: String)
signal script_hooks_apply_requested(owner_kind: String, owner_id: String, hooks: Dictionary)
signal script_hook_preview_requested(hook_key: String, action_id: String)
signal script_hook_open_action_requested(action_id: String)
signal script_hook_open_effect_requested(effect_id: String)
signal script_hook_new_action_requested(required_context: String)
## Replaces the shell status line; empty clears a message Revert made stale.
signal status_requested(message: String)

const ScriptHooksPanelScript = preload("res://src/record_script_hooks_panel.gd")
# A transparent 24 px icon gives text-only spell rows the family's 30 px row height.
static var ROW_ICON := ImageTexture.create_from_image(Image.create_empty(1, 24, false, Image.FORMAT_RGBA8))

var draft := preload("res://src/spell_record_draft.gd").new()
var commit_handler: Callable
var open_handler: Callable
var _query := {"class": 1, "level": 0, "query": "", "offset": 0, "limit": 128, "showUnused": false}
var _rows: Array = []
# Rows as listed: the catalog page plus, while a new spell is unapplied, its own
# selected row at its destination number.
var _list_rows: Array = []
var _pending_listed := false
# The record a copy came from; Revert returns to it.
var _copy_source_id := ""
var _total := 0
var _locked := false
var _pending := false
var _valid := true
var _uses: Array = []
var _uses_offset := 0
var _script_hooks_target := "classic-compatible"
var _issues := preload("res://src/rule_field_issues.gd").new()
@onready var _hooks_tab_bar: HBoxContainer = %SectionTabs
@onready var _mechanics_tab_btn: Button = %MechanicsTab
@onready var _hooks_tab_btn: Button = %HooksTab
@onready var _hooks_panel: ScriptHooksPanelScript = %ScriptHooks
var form: HBoxContainer:
	get: return get_node("Split/Main/SpellDetailScroll/SpellForm")


func _ready() -> void:
	resized.connect(queue_redraw)
	for text in ["All classes", "Sorcerer", "Priest", "Enchanter", "Special", "Custom"]: %SpellClassFilter.add_item(text)
	%SpellClassFilter.select(1)
	for level in 8: %SpellLevelFilter.add_item("All levels" if level == 0 else "Level %d" % level)
	%SpellClassFilter.item_selected.connect(_filter.bind("class"))
	%SpellLevelFilter.item_selected.connect(_filter.bind("level"))
	%ShowUnusedSpells.toggled.connect(func(enabled: bool):
		if _locked: return
		_query.showUnused = enabled; _query.offset = 0; catalog_requested.emit(catalog_query()))
	%SpellSearch.text_changed.connect(func(text: String):
		if _locked: return
		_query.query = text; _query.offset = 0; $SearchDelay.start())
	$SearchDelay.timeout.connect(func(): catalog_requested.emit(catalog_query()))
	%SpellRecordList.item_selected.connect(_select_row)
	%PreviousSpell.pressed.connect(_neighbor.bind(-1))
	%NextSpell.pressed.connect(_neighbor.bind(1))
	%NewCustomSpell.pressed.connect(_record.bind("new"))
	%CopyToCustomSpell.pressed.connect(_record.bind("copy"))
	%ClearScenarioCustom.pressed.connect(_record.bind("clear"))
	%CommitSpellEdit.pressed.connect(commit_selected)
	%DiscardSpell.pressed.connect(discard_draft)
	%FirstIssue.pressed.connect(_issues.focus_first)
	%CheckOriginalResult.pressed.connect(recovery_requested.emit)
	%ReviewSavedVersion.pressed.connect(saved_version_requested.emit)
	%Uses.item_activated.connect(func(index: int): if index < _uses.size(): used_by_requested.emit(_uses[index].duplicate(true)))
	%UsesPrevious.pressed.connect(func(): uses_page_requested.emit(maxi(0, _uses_offset - 64)))
	%UsesNext.pressed.connect(func(): uses_page_requested.emit(_uses_offset + 64))
	form.field_edited.connect(_field_edited)
	draft.changed.connect(_draft_changed)
	_mount_script_hooks()
	bind_document({})


func route_identity() -> String: return "rules.spells"
func workbench_title() -> String: return "CHARACTERS & MAGIC / SPELLS"
func apply_label() -> String: return "Apply spell"
func owns_apply_action() -> bool: return true
func has_unapplied_changes() -> bool: return draft.dirty() or _pending
func selected_definition() -> Dictionary: return draft.definition.duplicate(true)
func catalog_query() -> Dictionary: return _query.duplicate(true)


func set_catalog_query(query: Dictionary) -> void:
	_query = query.duplicate(true)
	%SpellClassFilter.select(int(_query.get("class", 1)))
	%SpellLevelFilter.select(int(_query.level))
	%SpellSearch.set_block_signals(true); %SpellSearch.text = str(_query.query); %SpellSearch.set_block_signals(false)
func current_applied_record_index() -> int: return int(draft.definition.get("recordIndex", -1))
func current_selection() -> int: return current_applied_record_index()
func command_state(command_id: String) -> String:
	return "working" if command_id in ["rules.spells", "rules.spells.edit", "rules.spells.create", "rules.spells.copy", "rules.spells.clear"] else "unavailable"
func can_apply_draft() -> bool: return not _locked and _valid and draft.dirty()


func apply_theme(mode := "dark", density := "balanced") -> void:
	var controls = preload("res://src/rules_theme.gd").new()
	controls.mode = mode; controls.density = density
	theme = controls
	queue_redraw()


func _draw() -> void:
	# Transparent form labels need their own theme surface, independent of shell chrome.
	draw_rect(Rect2(Vector2.ZERO, size), get_theme_stylebox("panel", "ItemPanel").bg_color)


func _filter(index: int, field: String) -> void:
	if _locked: return
	_query[field] = index; _query.offset = 0
	catalog_requested.emit(catalog_query())


func _neighbor(direction: int) -> void:
	if _locked: return
	var index := _list_index()
	if index + direction >= 0 and index + direction < _list_rows.size(): _select_row(index + direction)


func _select_row(index: int) -> void:
	if _locked or index < 0 or index >= _list_rows.size(): return
	var identity := str(_list_rows[index].identity)
	if identity == draft.definition.get("id"): return
	_restore_selection()
	if has_unapplied_changes(): navigation_requested.emit(open_spell.bind(identity))
	else: open_requested.emit(identity)


func _restore_selection() -> void:
	%SpellRecordList.deselect_all()
	var index := _list_index()
	if index >= 0:
		%SpellRecordList.select(index)
		%SpellRecordList.ensure_current_is_visible()


func _list_index() -> int:
	var identity := str(draft.definition.get("id", ""))
	return _list_rows.find_custom(func(row): return str(row.identity) == identity) if not draft.definition.is_empty() else -1


func _render_list() -> void:
	_list_rows = _rows.duplicate()
	_pending_listed = draft.allocation != null
	if _pending_listed:
		var pending := {"identity": str(draft.definition.get("id", "")), "classicId": int(draft.definition.get("classicId", 0)), "pending": true}
		var at := _list_rows.find_custom(func(row): return str(row.identity) == pending.identity)
		if at >= 0: _list_rows[at] = pending
		else:
			at = _list_rows.find_custom(func(row): return int(row.classicId) > pending.classicId)
			if at < 0: _list_rows.append(pending)
			else: _list_rows.insert(at, pending)
	%SpellRecordList.clear()
	for row in _list_rows: %SpellRecordList.add_item(_row_text(row), ROW_ICON)
	_restore_selection()
	_render_counts()


# The pending spell counts as new, never as the empty slot it fills.
func _render_counts() -> void:
	var counts := {"stock": 0, "custom": 0, "empty": 0, "new": 0}
	for row in _list_rows: counts["new" if row.get("pending", false) else "empty" if row.get("empty", false) else "custom" if row.scope == "scenario" else "stock"] += 1
	var parts: Array[String] = ["%d stock" % counts.stock]
	if counts.custom > 0: parts.append("%d custom" % counts.custom)
	parts.append("%d empty slots" % counts.empty if _query.get("showUnused", false) else "empty slots hidden")
	if counts.new > 0: parts.append("%d new" % counts.new)
	%SpellRecordStatus.text = " · ".join(parts)


func _row_text(row: Dictionary) -> String:
	if row.get("pending", false): return "%d · %s · new" % [int(row.classicId), str(draft.definition.get("name", ""))]
	var kind := "empty" if row.get("empty", false) else "custom" if row.scope == "scenario" else "stock"
	return "%d · %s%s" % [int(row.classicId), "Empty custom slot" if kind == "empty" else str(row.name), "  · Custom" if kind == "custom" else ""]


# Keeps the unapplied record's row present, named and selected as the draft changes.
func _sync_pending_row() -> void:
	if (draft.allocation != null) != _pending_listed: _render_list()
	elif _pending_listed and _list_index() >= 0: %SpellRecordList.set_item_text(_list_index(), _row_text(_list_rows[_list_index()]))


func _record(kind: String) -> void:
	if _locked: return
	if has_unapplied_changes(): navigation_requested.emit(func(): record_requested.emit(kind))
	else: record_requested.emit(kind)


func open_spell(identity: String) -> Dictionary:
	if identity == draft.definition.get("id"): return {"ok": true, "unchanged": true}
	if not open_handler.is_valid(): return {"ok": false, "error": "The spell controller is unavailable."}
	return await open_handler.call(identity)


func open_classic_id(classic_id: int) -> Dictionary:
	return await open_spell("classic.spell.%d" % classic_id)


func bind_document(document: Dictionary) -> void:
	draft.bind_document(document)
	form.set_definition(draft.definition, draft.editable)
	_reset_record_feedback()
	show_uses({"items": document.get("uses", []), "total": document.get("usedBy", 0), "offset": 0})
	_restore_selection()
	document_applied.emit({"spell": {"definition": draft.definition}, "revision": draft.revision})
	selection_changed.emit(selected_definition())
	_request_spell_hooks_refresh()


func _mount_script_hooks() -> void:
	_mechanics_tab_btn.pressed.connect(func(): show_script_hooks_tab(false))
	_hooks_tab_btn.pressed.connect(func(): show_script_hooks_tab(true))
	_hooks_panel.configure("spell")
	_hooks_panel.hooks_apply_requested.connect(func(k: String, id: String, h: Dictionary): script_hooks_apply_requested.emit(k, id, h))
	_hooks_panel.slot_selected.connect(func(k: String, aid: String): script_hook_preview_requested.emit(k, aid))
	_hooks_panel.open_script_requested.connect(func(aid: String): script_hook_open_action_requested.emit(aid))
	_hooks_panel.open_status_effect_requested.connect(func(eid: String): script_hook_open_effect_requested.emit(eid))
	_hooks_panel.new_action_requested.connect(func(ctx: String): script_hook_new_action_requested.emit(ctx))


func set_script_hooks_target(target: String) -> void:
	var changed := target != _script_hooks_target
	_script_hooks_target = target
	var enhanced := target == "rebuilt-enhanced"
	if _hooks_tab_bar != null:
		_hooks_tab_bar.visible = enhanced
	if not enhanced:
		show_script_hooks_tab(false)
		if _hooks_panel != null: _hooks_panel.clear_state()
	elif changed:
		_request_spell_hooks_refresh()


func show_script_hooks_tab(show: bool) -> void:
	var active := show and _script_hooks_target == "rebuilt-enhanced"
	if _mechanics_tab_btn != null: _mechanics_tab_btn.set_pressed_no_signal(not active)
	if _hooks_tab_btn != null: _hooks_tab_btn.set_pressed_no_signal(active)
	if %SpellDetailScroll != null: %SpellDetailScroll.visible = not active
	if _hooks_panel != null: _hooks_panel.visible = active
	if active: _request_spell_hooks_refresh()


func set_script_hooks_payload(payload: Dictionary, owner_label: String = "") -> void:
	if _hooks_panel == null: return
	_hooks_panel.set_hooks_payload(payload, owner_label)
	if _hooks_tab_btn != null:
		_hooks_tab_btn.text = "Script hooks (%d)" % _hooks_panel.bound_count()


func set_script_hook_preview(doc: Dictionary) -> void:
	if _hooks_panel != null:
		_hooks_panel.set_action_preview(doc)


func _request_spell_hooks_refresh() -> void:
	if _script_hooks_target != "rebuilt-enhanced": return
	var owner_id := str(draft.definition.get("id", ""))
	if owner_id.is_empty(): return
	script_hooks_refresh_requested.emit("spell", owner_id, str(draft.definition.get("name", owner_id)))


func begin_allocation(value: Dictionary, revision: int) -> void:
	_copy_source_id = str(draft.definition.get("id", "")) if value.get("copySource") != null else ""
	if not _copy_source_id.is_empty():
		value = value.duplicate(true)
		value.definition.name = str(value.definition.get("name", "")) + " (copy)"
	draft.begin_allocation(value, revision)
	form.set_definition(draft.definition, true)
	_reset_record_feedback()
	show_uses({"items": [], "total": 0})
	selection_changed.emit(selected_definition())
	draft_edited.emit()


func discard_draft() -> void:
	if _locked: return
	var source := _copy_source_id if draft.allocation != null else ""
	_copy_source_id = ""
	draft.discard()
	form.set_definition(draft.definition, draft.editable)
	_reset_record_feedback()
	selection_changed.emit(selected_definition())
	status_requested.emit("")
	# Reverting a copy returns to the record it came from.
	if not source.is_empty(): open_requested.emit(source)


func _reset_record_feedback() -> void:
	_valid = true
	show_submission({"ok": true})
	_issues.clear(%IssueCount, %FirstIssue)
	# Baseline and copy-source names have already passed native MacRoman decoding,
	# where every character is one stored byte.
	%NameFeedback.text = "255 characters maximum" if draft.definition.is_empty() else "%d / 255 characters" % str(draft.definition.name).length()


func commit_selected() -> Dictionary:
	if not draft.dirty(): return {"ok": true, "unchanged": true}
	return await commit_handler.call() if commit_handler.is_valid() else {"ok": false, "error": "The spell controller is unavailable."}


func _field_edited(field: String, value: Variant) -> void:
	if _locked: return
	var sequence: int = draft.edit_sequence
	draft.edit_field(field, value)
	if sequence == draft.edit_sequence: return
	if field in ["special", "size", "targetType", "rangeMin", "rangeMax"]: form.set_definition(draft.definition, draft.editable)
	draft_edited.emit()


func accept_reference(field: String, value: int) -> void:
	_field_edited(field, value)
	form.set_definition(draft.definition, draft.editable)
	selection_changed.emit(selected_definition())


func _draft_changed() -> void:
	var definition: Dictionary = draft.definition
	var empty_slot: bool = draft.document.get("empty", false)
	%SpellIdentity.text = "No spell selected" if definition.is_empty() else str(definition.name)
	%SpellIdChip.text = "Spell %d" % int(definition.classicId) if not definition.is_empty() else ""
	%SpellClassChip.text = _class_level_label(definition)
	%SpellSource.text = "No spell selected" if definition.is_empty() else "Custom · new, unapplied" if draft.allocation != null else "Custom · scenario-owned" if draft.editable else "Empty custom slot" if empty_slot else "Stock · read-only"
	for chip in [%SpellIdChip, %SpellClassChip, %SpellSource]: chip.visible = not chip.text.is_empty() and not definition.is_empty()
	%ReadOnlyNotice.text = "Stock spells are protected. Duplicate makes a custom scenario spell you can edit." if not definition.is_empty() and not draft.editable and not empty_slot else "Create a custom spell in this empty slot before editing." if empty_slot else ""
	%ReadOnlyNotice.visible = not %ReadOnlyNotice.text.is_empty()
	%CopyToCustomSpell.theme_type_variation = &"" if draft.editable or empty_slot else &"RulePrimary"
	%NewCustomSpell.disabled = _locked
	%CopyToCustomSpell.disabled = _locked or definition.is_empty() or empty_slot or draft.allocation != null
	%CopyToCustomSpell.tooltip_text = "Apply or revert the new spell before duplicating again." if draft.allocation != null else "Make an editable scenario copy in a free custom slot."
	%ClearScenarioCustom.disabled = _locked or not draft.editable or draft.allocation != null
	%CommitSpellEdit.disabled = _locked or not draft.dirty() or not _valid
	%DiscardSpell.disabled = _locked or not draft.dirty()
	%DraftStatus.text = "● Unapplied changes" if draft.dirty() else "No spell selected" if definition.is_empty() else "No unapplied changes"
	_sync_pending_row()


func _class_level_label(definition: Dictionary) -> String:
	var id := int(definition.get("classicId", 0))
	if id <= 0: return ""
	# Custom spells already say "Custom" in the ownership chip.
	var school: String = ["", "Sorcerer", "Priest", "Enchanter", "Special", ""][clampi(id / 1000, 0, 5)]
	return "Level %d" % ((id / 100) % 10) if school.is_empty() else "%s · Level %d" % [school, (id / 100) % 10]


func show_catalog(page: Dictionary) -> void:
	if draft.definition.is_empty() and not _pending: set_locked(false)
	_rows = page.get("items", [])
	_total = int(page.get("total", 0))
	_query.offset = int(page.get("offset", 0))
	_render_list()
	%CatalogTitle.text = "SPELLS · %d" % _total
	%CatalogPage.text = ""
	%PreviousSpellsPage.hide(); %NextSpellsPage.hide()


func show_catalog_loading() -> void:
	_rows.clear(); _list_rows.clear(); %SpellRecordList.clear()
	%SpellRecordStatus.text = "Loading…" if draft.definition.is_empty() else "Loading catalog · current spell kept"
	%CatalogPage.text = ""
	%PreviousSpellsPage.disabled = true; %NextSpellsPage.disabled = true
	if draft.definition.is_empty():
		set_locked(true)
		%DraftStatus.text = "Loading spell catalog…"


func show_catalog_failure(response: Dictionary) -> void:
	%SpellRecordStatus.text = str(response.get("error", "The spell catalog could not be read."))
	if draft.definition.is_empty():
		set_locked(false)
		%DraftStatus.text = "Catalog unavailable · refresh to try this read again."
	if response.get("outcomeUnknown", false): show_submission(response)


func show_uses(page: Dictionary) -> void:
	_uses = page.get("items", [])
	_uses_offset = int(page.get("offset", 0))
	%Uses.clear()
	%UsedByCount.text = "USED BY" if draft.definition.is_empty() else "USED BY · %d" % int(page.get("total", 0))
	%UsesEmpty.visible = _uses.is_empty() and not draft.definition.is_empty()
	%Uses.visible = not _uses.is_empty()
	# Only a populated caller list grows; an empty one keeps its panel compact.
	%UsesPanel.size_flags_vertical = Control.SIZE_EXPAND_FILL if not _uses.is_empty() else Control.SIZE_SHRINK_BEGIN
	for row in _uses: %Uses.add_item("%s · %s" % [preload("res://src/monster_review_labels.gd").owner(str(row.source)), preload("res://src/monster_review_labels.gd").field(str(row.field), str(row.source))])
	%UsesPrevious.disabled = _locked or _uses_offset == 0
	%UsesNext.disabled = _locked or _uses_offset + _uses.size() >= int(page.get("total", 0))
	for button in [%UsesPrevious, %UsesNext]: button.visible = int(page.get("total", 0)) > 64


func set_locked(locked: bool) -> void:
	_locked = locked
	form.set_locked(locked)
	%SpellSearch.editable = not locked
	for control in [%SpellClassFilter, %SpellLevelFilter, %ShowUnusedSpells, %PreviousSpell, %NextSpell]: control.disabled = locked
	%PreviousSpellsPage.disabled = locked or int(_query.offset) == 0
	%NextSpellsPage.disabled = locked or int(_query.offset) + _rows.size() >= _total
	%UsesPrevious.disabled = locked or _uses_offset == 0
	%UsesNext.disabled = locked or _uses.size() < 64
	%SpellRecordList.mouse_filter = Control.MOUSE_FILTER_IGNORE if locked else Control.MOUSE_FILTER_STOP
	%Uses.mouse_filter = Control.MOUSE_FILTER_IGNORE if locked else Control.MOUSE_FILTER_STOP
	_draft_changed()


func show_submission(response: Dictionary) -> void:
	%SubmissionNotice.text = "" if response.get("ok", false) else str(response.get("error", "Your draft is kept."))
	%SubmissionNotice.visible = not %SubmissionNotice.text.is_empty()
	_pending = bool(response.get("outcomeUnknown", false))
	%CheckOriginalResult.visible = _pending
	%ReviewSavedVersion.visible = bool(response.get("revisionConflict", false))
	%CheckOriginalResult.text = "Check original result" if response.get("pendingMutation", false) else "Reconnect keeping draft"
	set_locked(_pending)


func show_validation(result: Dictionary) -> void:
	_valid = bool(result.get("valid", true))
	var grouped: Dictionary = _issues.group(result)
	var unplaced := _issues.show(grouped, _issue_control, %IssueCount, %FirstIssue)
	# A low/high pair names its low field; the paired high gets the border only.
	for path in grouped:
		if path is Array and path.size() == 2 and str(path[1]).ends_with("Min"):
			var high: Control = form.control_for(str(path[1]).trim_suffix("Min") + "Max")
			if high != null: _issues.mark_border(high)
	%SubmissionNotice.text = "\n".join(unplaced)
	%SubmissionNotice.visible = not %SubmissionNotice.text.is_empty()
	%NameFeedback.text = "%d / 255 characters" % int(result.get("nameBytes", 0))
	_draft_changed()


# Core paths read ["definition", <field>]; pickers own their field as "Choose<field>".
func _issue_control(path: Variant) -> Control:
	if not path is Array or path.size() != 2: return null
	var field := str(path[1])
	return form.control_for(field) if form.control_for(field) != null else form.find_child("Choose" + field, true, false)


func read_state() -> Dictionary:
	return {"generation": draft.generation, "editSequence": draft.edit_sequence, "draft": draft.submitted() if not draft.definition.is_empty() else {}}


func discovery_selection() -> Dictionary:
	return {"kind": "spell", "identity": str(draft.definition.get("id", "")), "nativeId": str(draft.definition.get("classicId", "")), "scope": "stock" if draft.document.get("scope") == "standard" else "scenario"}


func read_navigation_state() -> Dictionary:
	var focus := get_viewport().gui_get_focus_owner()
	return {"identity": str(draft.definition.get("id", "")), "query": catalog_query(), "scroll": %SpellDetailScroll.scroll_vertical,
		"catalogScroll": %SpellRecordList.get_v_scroll_bar().value, "focus": str(get_path_to(focus)) if is_instance_valid(focus) and is_ancestor_of(focus) else "",
		"caret": focus.caret_column if focus is LineEdit else 0}


func restore_navigation_state(state: Dictionary) -> bool:
	_query = state.get("query", _query).duplicate(true)
	%SpellSearch.text = str(_query.query)
	%SpellClassFilter.select(int(_query.get("class", 0))); %SpellLevelFilter.select(int(_query.level))
	var response := await open_spell(str(state.get("identity", "")))
	if not response.get("ok", false): return false
	%SpellDetailScroll.set_deferred("scroll_vertical", int(state.get("scroll", 0)))
	%SpellRecordList.get_v_scroll_bar().set_deferred("value", float(state.get("catalogScroll", 0)))
	var control := get_node_or_null(str(state.get("focus", ""))) as Control
	if is_instance_valid(control) and control.is_visible_in_tree():
		control.grab_focus()
		if control is LineEdit: control.caret_column = int(state.get("caret", 0))
	return true


func focus_source(identity: String, _slot: int, field: String) -> bool:
	if not (await open_spell(identity)).get("ok", false): return false
	var key := field.get_slice(".", 0)
	var control: Control = form.control_for(key)
	if field.contains(".frames["):
		control = form.find_child(key + "Frame" + str(field.get_slice("[", 1).to_int()), true, false)
	elif control == null: control = form.find_child("Choose" + key, true, false)
	if control == null: return false
	%SpellDetailScroll.ensure_control_visible(control)
	if control is SpinBox: control = control.get_line_edit()
	control.grab_focus()
	return true


func clear_selection() -> void: bind_document({})
func teardown_session() -> void: clear_selection(); show_catalog({})
func present_selection() -> void: document_applied.emit({"spell": {"definition": draft.definition}, "revision": draft.revision})

func supports_source_field(field: String) -> bool:
	var key:=field.get_slice(".",0)
	if field.contains(".frames["): return form.find_child(key+"Frame"+str(field.get_slice("[",1).to_int()),true,false)!=null
	return form.control_for(key)!=null or form.find_child("Choose"+key,true,false)!=null
