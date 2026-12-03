class_name ProvidenceActionPointEditor
extends VBoxContainer

signal discovery_requested(direction: String)
signal navigation_requested(action: Callable, destination: String)

const LegacyLabels = preload("res://src/action_point_legacy_labels.gd")
const LegacyTree = preload("res://src/legacy_action_tree.gd")

signal map_changed_requested(map_identity: String)
signal row_open_requested(identity: String)
signal row_update_requested(action_point: Dictionary)
signal action_retarget_requested(identity: String, slot: int, target_native_id: int)
signal extra_code_update_requested(row: Dictionary)
signal message_open_requested(native_id: int)
signal sound_open_requested(native_id: int)
signal sound_preview_requested(native_id: int, identity: String, status: String)
signal sound_stop_requested
signal simple_encounter_open_requested(native_id: int)
signal extra_action_point_open_requested(native_id: int)
signal action_point_open_requested(record_index: int)
signal semantic_target_open_requested(kind: String, native_id: int, identity: String, context: Dictionary)
signal map_behavior_requested(map_identity: String, x: int, y: int)
signal map_reveal_requested(map_identity: String, x: int, y: int)
signal action_target_search_requested(query: Dictionary)
signal action_form_describe_requested(query: Dictionary, request_id: int, draft_slot: int)
signal code_help_requested(code: int, origin: Control)
signal catalog_query_requested(preferred_identity: String)
signal create_requested(map_identity: String, x: int, y: int)
signal duplicate_requested(source: String, x: int, y: int)
signal clear_requested(source: String)
signal compile_requested
signal selection_changed(action_point: Dictionary, references: Array)
signal apply_state_changed(can_apply: bool)
signal enhanced_timeline_apply_requested(owner_id: String, timeline: Dictionary)
signal enhanced_timeline_clear_requested(owner_id: String)
signal scenario_action_open_requested(action_id: String)
signal route_requested(identity: String)


func owns_apply_action() -> bool:
	return true


func route_identity() -> String:
	return "scripts.action-points"

var _maps: Array = []
var _map_identity := ""
var _map_name := "No map"
var _summaries: Array = []
var _document: Dictionary = {}
var _saved_record_draft: Dictionary = {}
var _references: Array = []
var _used_by: Array = []
var _working_actions: Array = []
var _revision := 0
var _catalog_revision := -1
var _page_offset := 0
var _page_limit := 128
var _list_total := 0
var _search_generation := 0
var _updating := false
var _selected_action_slot := -1
var commit_handler: Callable
var _draft_controls_locked := false
@onready var _map_picker: OptionButton = %ActionPointMapPicker
@onready var _catalog: HFlowContainer = %ActionPointFilters
@onready var _entry: PanelContainer = %EntryPanel
@onready var _search: LineEdit = %ActionPointSearch
@onready var _list: ItemList = %ActionPointCollection
@onready var _previous_page: Button = %ActionPointPreviousPage
@onready var _next_page: Button = %ActionPointNextPage
@onready var _page_status: Label = %ActionPointPageStatus
@onready var _identity: Label = %ActionPointIdentity
@onready var _descriptor: LineEdit = %ActionPointDescriptor
@onready var _validation: Label = %ActionPointDraftValidation
@onready var _placed: CheckBox = %ActionPointPlaced
@onready var _chance: SpinBox = %ActionPointChance
@onready var _activation_status: Label = %SemanticActivationStatus
@onready var _trigger_map: Label = %ActionPointTriggerMap
@onready var _trigger_x: SpinBox = %ActionPointTriggerX
@onready var _trigger_y: SpinBox = %ActionPointTriggerY
@onready var _post_level: SpinBox = %ActionPointPostLevel
@onready var _post_x: SpinBox = %ActionPointPostX
@onready var _post_y: SpinBox = %ActionPointPostY
@onready var _destination_summary: Label = %ActionPointDestinationSummary
@onready var _actions: Tree = %ActionPointActions
@onready var _action_heading: Label = %ActionPointActionSummary
@onready var _action_opcode: SpinBox = %ActionPointSelectedOpcode
@onready var _action_target: SpinBox = %ActionPointSelectedTarget
@onready var _apply_action: Button = %ApplyActionPointSlot
@onready var _repair_action: Button = %RepairActionPointTarget
@onready var _peek_action: Button = %PeekActionPointTarget
@onready var _source: Label = %ActionPointSourceEvidence
@onready var _commit: Button = %ApplyActionPoint
var _draft_footer := ProvidenceScriptDraftFooter.new()
var _new_square := preload("res://src/action_point_new_square.gd").new()
@onready var _compile: Button = %CompileActionPointSlice
@onready var _semantic_steps: ProvidenceActionStepWorkbench = %SemanticActionSteps
@onready var _header_grid: GridContainer = %ActionPointHeaderGrid
@onready var _record_header: PanelContainer = %ActionPointRecordHeader
@onready var _step_authoring: HSplitContainer = %ActionPointStepAuthoring
@onready var _empty_state: PanelContainer = %ActionPointEmptyState
@onready var _new_x: SpinBox = %NewActionPointX
@onready var _new_y: SpinBox = %NewActionPointY
@onready var _create_button: Button = %CreateActionPoint
@onready var _duplicate_button: Button = %DuplicateActionPoint
@onready var _clear_button: Button = %ClearActionPoint
@onready var _clear_confirmation: ConfirmationDialog = %ClearActionPointConfirmation
@onready var _enhanced_timeline: PanelContainer = %EnhancedTimelinePanel
var _call_focus := preload("res://src/action_point_call_focus.gd").new()


func focus_source(identity: String, slot: int, field: String) -> bool:
	preload("res://src/record_navigation.gd").select_summary(_list, _summaries, identity)
	if slot >= 0: return await _semantic_steps.focus_source_target(slot, field)
	return true


func focus_action_slot(slot: int) -> bool:
	return preload("res://src/record_navigation.gd").focus_action(_actions, _action_target, slot)


func draft_focus_fallback() -> Control:
	return _semantic_steps.draft_focus_control()


func _ready() -> void:
	%DiscardActionPoint.pressed.connect(discard_draft)
	_draft_footer.bind(%DraftFooter, %DraftState, %GoToIssue, _commit, %DiscardActionPoint, _enhanced_timeline, func(): preload("res://src/editor_draft_apply.gd").focus_error(draft_error(), draft_focus_fallback()))
	_new_square.bind(_new_x, _new_y, _create_button, %NewAtProblem)
	%DestinationMapPicker.bind(_post_level)
	_semantic_steps.target_search_requested.connect(func(query): action_target_search_requested.emit(query))
	_semantic_steps.form_describe_requested.connect(func(query, request_id, slot): action_form_describe_requested.emit(query, request_id, slot))
	_semantic_steps.validation_changed.connect(_update_validation)
	_semantic_steps.help_requested.connect(func(code, origin): code_help_requested.emit(code, origin))
	_semantic_steps.peek_requested.connect(_open_semantic_target)
	_semantic_steps.preview_requested.connect(func(kind, id, identity, status):
		if kind == "sound": sound_preview_requested.emit(id, identity, status)
		elif kind == "sound-stop": sound_stop_requested.emit())
	_catalog.changed.connect(func(): reset_catalog_page(); catalog_query_requested.emit(selected_identity()))
	_entry.changed.connect(_update_validation)
	_entry.earlier_requested.connect(func(identity): navigation_requested.emit(row_open_requested.emit.bind(identity), "opening the earlier Action Point"))
	_entry.secret_requested.connect(func(): map_behavior_requested.emit(_map_identity, int(_trigger_x.value), int(_trigger_y.value)))
	_create_button.pressed.connect(func(): _call_focus.create_started(_map_identity, int(_new_x.value), int(_new_y.value)); create_requested.emit(_map_identity, int(_new_x.value), int(_new_y.value)))
	_duplicate_button.pressed.connect(func(): duplicate_requested.emit(str(_document.get("identity", "")), int(_new_x.value), int(_new_y.value)))
	_clear_button.pressed.connect(_show_clear_confirmation)
	%EmptyCreate.pressed.connect(_create_button.pressed.emit)
	%EmptyOpenScenarioActions.pressed.connect(func(): route_requested.emit("scripts.scenario-actions"))
	_clear_confirmation.confirmed.connect(func(): clear_requested.emit(str(_document.get("identity", ""))))
	_descriptor.text_changed.connect(func(_text): _update_validation())
	_descriptor.get_parent().resized.connect(func(): _descriptor.custom_minimum_size.x = clampf(_descriptor.get_parent().size.x - 640.0, 160.0, 560.0))
	if _enhanced_timeline != null:
		_enhanced_timeline.timeline_apply_requested.connect(func(owner_id, timeline): enhanced_timeline_apply_requested.emit(owner_id, timeline))
		_enhanced_timeline.timeline_clear_requested.connect(func(owner_id): enhanced_timeline_clear_requested.emit(owner_id))
		_enhanced_timeline.open_scenario_action_requested.connect(func(action_id): scenario_action_open_requested.emit(action_id))
		_enhanced_timeline.draft_changed.connect(_update_validation)
	LegacyTree.configure(_actions)
	_header_grid.columns = 2
	_activation_status.visible = false


func set_enhanced_timeline_context(target: String, actions: Array) -> void:
	if _enhanced_timeline == null: return
	_enhanced_timeline.set_authoring_target(target)
	_enhanced_timeline.set_available_actions(actions)
	%EnhancedHint.visible = target == "rebuilt-enhanced"
	%EmptyOpenScenarioActions.visible = target == "rebuilt-enhanced"
	_sync_timeline_surface()
	for row in _list.item_count: _list.set_item_text(row, _row_text(_summaries[int(_list.get_item_metadata(row))]))


func set_enhanced_timeline(owner_id: String, timeline: Variant) -> void:
	if _enhanced_timeline == null: return
	_enhanced_timeline.set_timeline(owner_id, timeline, _document.get("actions", []) as Array)
	_sync_timeline_surface()
	_call_focus.presented(_map_identity, _document, _enhanced_timeline)


func _sync_timeline_surface() -> void:
	if _enhanced_timeline == null or _semantic_steps == null: return
	_semantic_steps.visible = not _enhanced_timeline.visible and not _document.is_empty()
	_update_validation()


func set_maps(maps: Array) -> void:
	_maps = maps.duplicate(true)
	if not _maps.any(func(map): return str(map.get("identity", "")) == _map_identity):
		_map_identity = ""
		_map_name = "No map"
	_updating = true
	_map_picker.clear()
	for map_value in _maps:
		var map := map_value as Dictionary
		_map_picker.add_item(str(map.get("name", "Unnamed map")))
		_map_picker.set_item_metadata(_map_picker.item_count - 1, str(map.get("identity", "")))
		if str(map.get("identity", "")) == _map_identity:
			_map_picker.select(_map_picker.item_count - 1)
	_updating = false
	if _map_identity.is_empty() and not _maps.is_empty():
		var first := _maps[0] as Dictionary
		_map_identity = str(first.get("identity", ""))
		_map_name = str(first.get("name", "Unnamed map"))
	_trigger_map.text = _map_name
	%DestinationMapPicker.set_maps(_maps, str(_document.get("levelType", "land")))


func selected_identity() -> String: return str(_document.get("identity", ""))


# focus_call_step: once Create succeeds at this cell, the new Action Point opens on + Call Action.
func set_creation_destination(x: int, y: int, focus_call_step := false) -> void:
	_new_x.value = x; _new_y.value = y
	_call_focus.arm_cell(_map_identity, x, y, focus_call_step)
	_new_square.render()
	_create_button.grab_focus()
	_create_button.tooltip_text = "Create one Action Point at (%d, %d) on %s. Occupied cells and full fixed-slot ranges cannot be overwritten." % [x,y,_map_name]


func set_summaries(result: Dictionary, revision: int, preferred_identity: String = "") -> void:
	var previous_identity := preferred_identity if not preferred_identity.is_empty() else str(_document.get("identity", ""))
	_summaries = (result.get("items", []) as Array).duplicate(true)
	_page_offset = int(result.get("offset", 0))
	_page_limit = int(result.get("limit", _page_limit))
	_list_total = int(result.get("total", _summaries.size()))
	_catalog.present(result.get("counts", {}))
	_catalog_revision = revision
	_revision = revision
	var map := result.get("map", {}) as Dictionary
	if not map.is_empty():
		_map_identity = str(map.get("identity", _map_identity))
		_map_name = str(map.get("name", _map_name))
		_select_map_picker(_map_identity)
	_trigger_map.text = _map_name
	_render_list(previous_identity)
	_render_catalog_page()
	_new_square.present(result.get("occupied", _summaries) as Array)


func list_query() -> Dictionary: return {"offset": 0, "limit": 128, "search": _search.text, "filter": _catalog.scope, "activationFilters": _catalog.filters()}


func catalog_revision() -> int: return _catalog_revision


func set_document(result: Dictionary) -> void:
	var previous_identity := str(_document.get("identity", ""))
	var previous_slot := _selected_action_slot
	_document = (result.get("actionPoint", {}) as Dictionary).duplicate(true)
	_references = (result.get("references", []) as Array).duplicate(true)
	_used_by = (result.get("usedBy", []) as Array).duplicate(true)
	_working_actions = (_document.get("actions", []) as Array).duplicate(true)
	%Callers.tooltip_text = "%d known direct-call / chance-change fields. Open incoming Links for exact owners; these links do not establish execution order." % int(result.get("knownActivationLinksTotal", 0))
	_revision = int(result.get("revision", _revision))
	var map := result.get("map", {}) as Dictionary
	if not map.is_empty():
		_map_identity = str(map.get("identity", _map_identity))
		_map_name = str(map.get("name", _map_name))
	_trigger_map.text = _map_name
	_call_focus.document_changed(_map_identity, _document)
	_empty_state.hide()
	_record_header.show()
	_header_grid.show()
	_step_authoring.hide()
	_semantic_steps.show()
	_sync_timeline_surface()
	_entry.set_document(_document)
	_populate_document()
	%DestinationMapPicker.set_maps(_maps, str(_document.get("levelType", "land")))
	_duplicate_button.disabled = false
	_clear_button.disabled = false
	_semantic_steps.set_document(str(_document.get("identity", "")), result.get("steps", []) as Array,
		{"mapIdentity": _map_identity, "levelType": str(map.get("levelType", "")), "scriptKind": "action-point"})
	_saved_record_draft = _record_draft()
	_update_validation()
	if previous_identity == str(_document.get("identity", "")):
		preload("res://src/record_navigation.gd").focus_action(_actions, _action_target, previous_slot, false)
	restore_catalog_selection()
	selection_changed.emit(_document.duplicate(true), _references.duplicate(true))


func set_action_catalog(page: Dictionary) -> void: _semantic_steps.set_catalog(page)
func set_action_target_page(page: Dictionary) -> void: _semantic_steps.set_target_page(page)
func set_action_form_description(description: Dictionary, request_id: int) -> void: _semantic_steps.set_form_description(description, request_id)
func cancel_call_focus() -> void: _call_focus.disarm()
func focus_call_step_on_open(identity: String) -> void: _call_focus.arm_identity(identity)
func create_finished(created_identity: String) -> void: _call_focus.create_finished(created_identity)


func review_settings_change(impact: Dictionary) -> String:
	return await _semantic_steps.review_settings_change(impact)


func _open_semantic_target(kind: String, native_id: int, identity: String, context: Dictionary) -> void:
	semantic_target_open_requested.emit(kind, native_id, identity, context)


func read_state() -> Dictionary:
	return {"identity": str(_document.get("identity", "")), "draft": _record_draft(), "query": _search.text, "filter": _catalog.scope, "activationFilters": _catalog.filters(), "offset": _page_offset, "mapIdentity": _map_identity, "slot": _selected_action_slot, "step": _semantic_steps.read_state()}


func read_navigation_state() -> Dictionary:
	var state := read_state()
	state["listScroll"] = _list.get_v_scroll_bar().value
	state["step"] = _semantic_steps.read_navigation_state()
	return state


func prime_navigation_state(state: Dictionary) -> void:
	_search.set_block_signals(true)
	_search.text = str(state.get("query", ""))
	_search.set_block_signals(false)
	_catalog.restore(state)
	_page_offset = maxi(0, int(state.get("offset", 0)))
	_map_identity = str(state.get("mapIdentity", _map_identity))
	_render_catalog_page()


func restore_navigation_state(state: Dictionary) -> void:
	_selected_action_slot = int(state.get("slot", _selected_action_slot))
	_semantic_steps.restore_navigation_state(state.get("step", {}) as Dictionary)
	_list.get_v_scroll_bar().value = float(state.get("listScroll", 0.0))


func catalog_identity(items: Array, preferred: String = "") -> String:
	return preload("res://src/record_navigation.gd").catalog_identity(items, "", preferred if not preferred.is_empty() else str(_document.get("identity", "")), "recordIndex")


func restore_catalog_selection() -> void:
	var scroll := _list.get_v_scroll_bar().value
	preload("res://src/record_navigation.gd").select_summary(_list, _summaries, str(_document.get("identity", "")))
	_list.get_v_scroll_bar().value = scroll
	_select_map_picker(_map_identity)


func accept_saved_document(document: Dictionary) -> void:
	_document = document.duplicate(true)
	_update_validation()


func accept_saved_draft(record_draft: Dictionary) -> void:
	_entry.acknowledge(record_draft.get("entryMarker"), int(record_draft.get("header", {}).get("chancePercent", 0)))
	_saved_record_draft = record_draft.duplicate(true)
	_saved_record_draft["entryMarker"] = null
	_semantic_steps.accept_saved_draft(record_draft)
	_update_validation()


func current_action_point() -> Dictionary:
	return _document.duplicate(true)


func current_map_identity() -> String:
	return _map_identity


func reset_catalog_page() -> void:
	_page_offset = 0


func has_unapplied_changes() -> bool:
	return not _document.is_empty() and (_record_dirty() or _draft_footer.timeline_dirty())


func _record_dirty() -> bool:
	return _semantic_steps.has_unapplied_changes() or not preload("res://src/document_value_equality.gd").equal(_record_draft(), _saved_record_draft)


func set_timeline_commit_handler(handler: Callable, applied := Callable()) -> void:
	_draft_footer.timeline_commit_handler = handler
	_draft_footer.timeline_applied_handler = applied


func discard_draft() -> void:
	_semantic_steps.discard_draft()
	_apply_saved_header()
	_entry.discard()
	_draft_footer.discard_timeline()
	_update_validation()


# One Apply commits the Enhanced timeline and the record draft together. Both
# paths re-read the list rows inside their own workflow.
func commit_selected() -> void:
	if _document.is_empty():
		return
	var problem := _draft_footer.first_issue(str(draft_error().get("error", "")))
	if not problem.is_empty():
		_validation.text = problem
		return
	var record_dirty := _record_dirty()
	var draft := _record_draft()
	await _draft_footer.apply(record_dirty, draft, commit_handler, row_update_requested.emit)


func set_compile_available(available: bool, reason: String = "") -> void:
	_compile.disabled = not available
	_compile.tooltip_text = reason if not available else "Export the supported Legacy Realmz scenario files."


func _render_list(preferred_identity: String) -> void:
	_list.clear()
	for index in range(_summaries.size()):
		var summary := _summaries[index] as Dictionary
		var problem_count := int(summary.get("problems", 0))
		var state := "READY" if problem_count == 0 else "%d PROBLEM%s" % [problem_count, "" if problem_count == 1 else "S"]
		_list.add_item(_row_text(summary))
		_list.set_item_tooltip(_list.item_count - 1, "%s · %s · %s" % [_row_title(summary), _map_name, state])
		_list.set_item_metadata(_list.item_count - 1, index)
		if problem_count > 0:
			_list.set_item_custom_fg_color(_list.item_count - 1, Color("ff9cad"))
	if _list.item_count == 0:
		_document.clear()
		_clear_document()
		return
	var visible_index := 0
	for index in range(_list.item_count):
		var summary := _summaries[int(_list.get_item_metadata(index))] as Dictionary
		if str(summary.get("identity", "")) == preferred_identity:
			visible_index = index
			break
		if preferred_identity.is_empty() and bool(summary.get("active", false)):
			visible_index = index
			break
	_list.select(visible_index)
	_select_summary(visible_index)


# Enhanced rows count their timeline steps; Classic rows count populated slots.
func _row_text(summary: Dictionary) -> String:
	var steps := int(summary.get("populatedActions", 0)) if summary.get("enhancedSteps") == null else int(summary.enhancedSteps)
	var counted := "%d step%s · " % [steps, "" if steps == 1 else "s"]
	return "%03d  %s  ·  %s%d%%" % [int(summary.get("recordIndex", 0)), _row_title(summary), counted, int(summary.get("chancePercent", 0))]


func _row_title(summary: Dictionary) -> String:
	var name := str(summary.get("descriptor", "")).strip_edges()
	return name if not name.is_empty() else str(summary.get("label", "Unnamed Action Point"))


func _select_summary(visible_index: int) -> void:
	if visible_index < 0 or visible_index >= _list.item_count:
		return
	var summary := _summaries[int(_list.get_item_metadata(visible_index))] as Dictionary
	var identity := str(summary.get("identity", ""))
	if has_unapplied_changes() and navigation_requested.has_connections():
		if identity == selected_identity(): return
		restore_catalog_selection()
		navigation_requested.emit(row_open_requested.emit.bind(identity), "opening another Action Point")
	else: row_open_requested.emit(identity)


func _populate_document() -> void:
	if _document.is_empty():
		_clear_document()
		return
	_updating = true
	var record_index := int(_document.get("recordIndex", 0))
	var coordinate_value: Variant = _document.get("coordinate", {})
	var coordinate := coordinate_value as Dictionary if coordinate_value is Dictionary else {}
	_identity.text = "Action Point %d · Unplaced" % record_index if coordinate.is_empty() else "Action Point %d (%d, %d)" % [record_index, int(coordinate.x), int(coordinate.y)]
	_descriptor.text = str(_document.get("descriptor", ""))
	_placed.button_pressed = not coordinate.is_empty()
	_trigger_x.value = int(coordinate.get("x", 0))
	_trigger_y.value = int(coordinate.get("y", 0))
	_chance.value = int(_document.get("chancePercent", 0))
	_post_level.value = int(_document.get("postActionLevel", 0))
	_post_x.value = int(_document.get("postActionX", 0))
	_post_y.value = int(_document.get("postActionY", 0))
	_render_actions()
	var absolute_record := int(_document.get("levelIndex", 0)) * 100 + record_index
	var start := absolute_record * 40
	_source.text = "Data DD row %d · bytes %d…%d · action targets %d…%d · revision %d" % [absolute_record, start, start + 39, start + 24, start + 39, _revision]
	_updating = false
	_update_validation()


func _render_actions() -> void:
	_actions.clear()
	_action_heading.text = "%d OF 8 USED  ·  STEPS" % _working_actions.size()
	var root := _actions.create_item()
	_selected_action_slot = -1
	_apply_action.disabled = true
	_repair_action.disabled = true
	_peek_action.disabled = true
	var absolute_record := int(_document.get("levelIndex", 0)) * 100 + int(_document.get("recordIndex", 0))
	LegacyTree.render(_actions, root, _working_actions, _references, absolute_record)


func _select_action() -> void:
	var selected := _actions.get_selected()
	if selected == null:
		return
	var metadata: Variant = selected.get_metadata(0)
	if not metadata is Dictionary:
		return
	var row := metadata as Dictionary
	_selected_action_slot = int(row.get("slot", -1))
	_action_opcode.value = int(row.get("rawOpcode", 0))
	_action_target.value = int(row.get("target", 0))
	_apply_action.disabled = _selected_action_slot < 0
	var opcode := LegacyTree.normalized_opcode(int(_action_opcode.value))
	_repair_action.disabled = _selected_action_slot < 0 or not [1, 4, 8, 39].has(opcode)
	_repair_action.text = "Retarget → %s" % LegacyLabels.repair_label(opcode)
	_peek_action.disabled = _selected_action_slot < 0 or not [1, 4, 8, 39].has(opcode)


func _apply_selected_action() -> void:
	if _selected_action_slot < 0:
		return
	var raw_opcode := int(_action_opcode.value)
	var target := int(_action_target.value)
	for index in range(_working_actions.size()):
		var action := _working_actions[index] as Dictionary
		if int(action.get("slot", -1)) == _selected_action_slot:
			if raw_opcode == 0 and target == 0:
				_working_actions.remove_at(index)
			else:
				action["rawOpcode"] = raw_opcode
				action["targetNativeId"] = target
				_working_actions[index] = action
			_render_actions()
			_update_validation()
			return
	if raw_opcode != 0 or target != 0:
		_working_actions.append({"slot": _selected_action_slot, "rawOpcode": raw_opcode, "targetNativeId": target})
		_working_actions.sort_custom(func(left: Dictionary, right: Dictionary) -> bool: return int(left.get("slot", 0)) < int(right.get("slot", 0)))
	_render_actions()
	_update_validation()


func _repair_selected_action() -> void:
	if _document.is_empty() or _selected_action_slot < 0:
		return
	action_retarget_requested.emit(
		str(_document.get("identity", "")),
		_selected_action_slot,
		int(_action_target.value)
	)


func _peek_selected_action() -> void:
	if _selected_action_slot < 0:
		return
	var opcode := LegacyTree.normalized_opcode(int(_action_opcode.value))
	var target := int(_action_target.value)
	match opcode:
		1:
			message_open_requested.emit(target)
		4:
			simple_encounter_open_requested.emit(target)
		8:
			action_point_open_requested.emit(target)
		39:
			extra_action_point_open_requested.emit(target)


func _record_draft() -> Dictionary:
	if _document.is_empty(): return {}
	var coordinate: Variant = null
	if _placed.button_pressed:
		coordinate = {"x": int(_trigger_x.value), "y": int(_trigger_y.value)}
	return {
		"source": str(_document.get("identity", "")),
		"descriptor": _descriptor.text.strip_edges(),
		"header": {
			"coordinate": coordinate,
			"postActionLevel": int(_post_level.value),
			"postActionX": int(_post_x.value),
			"postActionY": int(_post_y.value),
			"chancePercent": int(_chance.value),
		},
		"steps": _semantic_steps.draft_steps(),
		"entryMarker": _entry.draft_value(),
	}


func _apply_saved_header() -> void:
	var header := _saved_record_draft.get("header", {}) as Dictionary
	var coordinate: Variant = header.get("coordinate")
	_updating = true
	_descriptor.text = str(_saved_record_draft.get("descriptor", ""))
	_placed.button_pressed = coordinate is Dictionary
	if coordinate is Dictionary:
		var placed := coordinate as Dictionary
		_trigger_x.value = int(placed.get("x", 0))
		_trigger_y.value = int(placed.get("y", 0))
	_chance.value = int(header.get("chancePercent", 0))
	_post_level.value = int(header.get("postActionLevel", 0))
	_post_x.value = int(header.get("postActionX", 0))
	_post_y.value = int(header.get("postActionY", 0))
	_updating = false


func set_draft_controls_locked(locked: bool) -> void:
	_draft_controls_locked = locked
	_update_validation()


func draft_error() -> Dictionary:
	var step_problem := _semantic_steps.draft_error()
	if not step_problem.is_empty(): return step_problem
	var result = preload("res://src/editor_draft_apply.gd")
	if _placed.button_pressed and int(_document.get("levelIndex", 0)) == 0 and int(_trigger_x.value) == 0 and int(_trigger_y.value) == 0:
		return result.failure("This Action Point cannot be placed at 0,0 on the first land level. Choose another location or turn off Placed.", _trigger_x.get_line_edit())
	return {}

func can_apply_draft() -> bool:
	return not _document.is_empty() and draft_error().is_empty() and _draft_footer.timeline_issues().is_empty()

func _update_validation() -> void:
	if _updating or _validation == null:
		return
	var coordinate: Variant = {"x": int(_trigger_x.value), "y": int(_trigger_y.value)} if _placed.button_pressed else null
	_entry.update_placement(coordinate, _draft_controls_locked)
	_catalog.set_locked(_draft_controls_locked or has_unapplied_changes())
	var problem := str(draft_error().get("error", ""))
	%Callers.disabled = _document.is_empty()
	_draft_footer.render(not _document.is_empty(), has_unapplied_changes(), problem, _draft_controls_locked)
	var same_destination := _placed.button_pressed and int(_post_level.value) == int(_document.get("levelIndex", 0)) and int(_post_x.value) == int(_trigger_x.value) and int(_post_y.value) == int(_trigger_y.value)
	_destination_summary.text = "Same as trigger" if same_destination else "Explicit destination"
	_validation.text = problem
	apply_state_changed.emit(can_apply_draft())


func _on_search_changed(_text: String) -> void:
	_search_generation += 1
	var generation := _search_generation
	await get_tree().create_timer(0.18).timeout
	if generation != _search_generation or has_unapplied_changes(): return
	_page_offset = 0
	catalog_query_requested.emit(str(_document.get("identity", "")))


func _render_catalog_page() -> void:
	_previous_page.hide(); _next_page.hide()
	_page_status.text = "%d Action Point%s" % [_list_total, "" if _list_total == 1 else "s"]


func _on_context_changed(_value: Variant) -> void:
	_update_validation()


func _on_compile_pressed() -> void:
	compile_requested.emit()


func _on_map_selected(index: int) -> void:
	if _updating or index < 0 or index >= _map_picker.item_count:
		return
	var identity := str(_map_picker.get_item_metadata(index))
	if not identity.is_empty() and identity != _map_identity:
		reset_catalog_page()
		map_changed_requested.emit(identity)


func _select_map_picker(identity: String) -> void:
	_updating = true
	for index in range(_map_picker.item_count):
		if str(_map_picker.get_item_metadata(index)) == identity:
			_map_picker.select(index)
			break
	_updating = false


func _reveal_trigger() -> void:
	if _placed.button_pressed:
		map_reveal_requested.emit(_map_identity, int(_trigger_x.value), int(_trigger_y.value))


func _reveal_destination() -> void:
	var destination_identity := "%s:%d" % [str(_document.get("levelType", "land")), int(_post_level.value)]
	map_reveal_requested.emit(destination_identity, int(_post_x.value), int(_post_y.value))


func _clear_document() -> void:
	_semantic_steps.clear_document()
	_saved_record_draft.clear()
	_semantic_steps.hide()
	_header_grid.hide()
	_step_authoring.hide()
	%Callers.disabled = true
	_record_header.hide()
	_validation.hide()
	_empty_state.show()
	%DraftFooter.hide()
	_used_by.clear()
	_duplicate_button.disabled = true
	_clear_button.disabled = true
	_identity.text = "Action Point"
	%EmptyTitle.text = "No Action Points on this map" if _search.text.is_empty() else "Nothing matches"
	_apply_saved_header()
	_trigger_x.value = 0
	_trigger_y.value = 0
	_actions.clear()
	_source.text = "Import a certified Data DD source to edit Action Points."
	_validation.text = "No Action Point selected"
	_commit.disabled = true


func _show_clear_confirmation() -> void:
	var coordinate := _document.get("coordinate", {}) as Dictionary
	var impacts := ["Map cell %d,%d on %s" % [int(coordinate.get("x", 0)), int(coordinate.get("y", 0)), _map_name]]
	for value in _used_by:
		var use := value as Dictionary
		impacts.append("%s · %s" % [str(use.get("source", "Unknown caller")), str(use.get("field", "unknown field"))])
	_clear_confirmation.dialog_text = "Clear this fixed slot? Its steps and map marker will be removed.\n\nAffected uses:\n• %s\n\nExisting records are not renumbered or retargeted. Undo remains available." % "\n• ".join(impacts)
	_clear_confirmation.popup_centered()
	_clear_confirmation.get_cancel_button().grab_focus.call_deferred()
