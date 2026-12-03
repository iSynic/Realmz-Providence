class_name ProvidenceComplexEncounterEditor
extends HSplitContainer

signal discovery_requested(direction: String)

const DraftProjection = preload("res://src/action_step_draft_projection.gd")
const TEXT_BYTES := 39
const RESULT_COUNT := 4
const STEPS_PER_RESULT := 8

signal encounter_open_requested(identity: String)
signal encounter_apply_draft_requested(draft: Dictionary)
signal create_requested
signal copy_source_requested(source: String)
## Copies the open record, by identity, into a new applied record.
signal duplicate_requested(source: String)
signal prompt_search_requested(query: String)
signal response_search_requested(kind: String, query: String)
signal test_label_requested(kind: String, id: int)
## Asks the host to name a step target, such as a message's text.
signal target_label_requested(kind: String, id: int)
signal rogue_search_requested(query: String)
signal message_open_requested(native_id: int)
signal compile_requested
signal selection_changed(encounter: Dictionary, references: Array)
signal action_form_describe_requested(query: Dictionary, request_id: int, draft_slot: int)
signal action_target_search_requested(query: Dictionary)
signal semantic_target_open_requested(kind: String, native_id: int, identity: String, context: Dictionary)
signal sound_preview_requested(native_id: int, identity: String, status: String)
signal code_help_requested(code: int, origin: Control)
signal manual_requested(page: int, origin: Control)
signal enhanced_result_selected(owner_id: String)
signal enhanced_timeline_apply_requested(owner_id: String, timeline: Dictionary)
signal enhanced_timeline_clear_requested(owner_id: String)
signal scenario_action_open_requested(action_id: String)
## The result timeline asks for another route, such as Strings for a message.
signal route_requested(identity: String)

var _summaries: Array = []
var _document: Dictionary = {}
var _baseline_fields: Dictionary = {}
var _references: Array = []
var _projection_steps: Array = []
var _draft_steps := {}
var _baseline_steps: Array = []
var _definitions := {}
var _forms := {}
var _revision := 0
var _updating := false
var _selected_result := 0
var _selected_step := 0
var _physical: Array = []
var _physical_actions: ProvidenceComplexPhysicalActions
var _magic: Array = []
var _items: Array = []
var _spell_tests: ProvidenceComplexEncounterTests
var _item_tests: ProvidenceComplexEncounterTests
var _prompt_items: Array = []
var _response_items: Array = []
var _picker_kind := ""
var _picker_slot := -1
var commit_handler: Callable

@onready var _list: ItemList = %EncounterCollection
@onready var _search: LineEdit = %EncounterSearch
@onready var _identity: Label = %EncounterIdentity
@onready var _prompt: LineEdit = %PromptMessage
@onready var _back_out: CheckBox = %CanBackOut
@onready var _attempts: SpinBox = %MaximumTimes
@onready var _technical: Label = %TechnicalText
@onready var _physical_result: OptionButton = %PhysicalResult
var _typed_stored := ""
@onready var _typed: LineEdit = %TypedReply
@onready var _typed_count: Label = %TypedCount
@onready var _typed_result: OptionButton = %TypedResult
@onready var _rogue_enabled: CheckBox = %RogueEnabled
@onready var _rogue_choice: Button = %RogueChoice
@onready var _rogue_preview: Label = %RoguePreview
@onready var _rogue_reset: CheckBox = %RogueReset
@onready var _open_rogue_button: Button = %OpenRogue
@onready var _flow_text: Label = %FlowText
@onready var _validation: Label = %EncounterDraftValidation
@onready var _commit: Button = %ApplyEncounter
@onready var _compile: Button = %CompileEncounterSlice
@onready var _prompt_picker: PopupPanel = %PromptPicker
@onready var _prompt_search: LineEdit = %Search
@onready var _prompt_results: ItemList = %Results
@onready var _response_picker: PopupPanel = %ResponsePicker
@onready var _response_search: LineEdit = %ResponsePickerSearch
@onready var _response_results: ItemList = %ResponsePickerResults
@onready var _step_dialog: ProvidenceSimpleEncounterStepDialog = %SimpleEncounterStepDialog
@onready var _copy_dialog: Window = %SimpleEncounterCopyDialog
@onready var _columns: ProvidenceEncounterResultPrograms = %ResultColumns
@onready var _enhanced_results: VBoxContainer = %EnhancedResultSection

func route_identity() -> String: return "encounters.complex"
func owns_apply_action() -> bool: return true


func select_result(index: int) -> void:
	if index < 0 or index >= RESULT_COUNT: return
	_selected_result = index
	_highlight_result(index)
	if _enhanced_results != null:
		_enhanced_results.select_result(_selected_result, true)


func set_enhanced_timeline_context(target: String, actions: Array) -> void:
	if _enhanced_results == null: return
	_enhanced_results.set_context(target, actions)
	%EmptyState.enhanced = target == "rebuilt-enhanced"
	_sync_result_surface()


func set_enhanced_timeline(owner_id: String, timeline: Variant) -> void:
	if _enhanced_results == null: return
	_enhanced_results.set_timeline(owner_id, timeline)
	_present_footer()
	_sync_result_surface()


func current_enhanced_owner_id() -> String:
	return _enhanced_results.current_owner_id() if _enhanced_results != null else ""


func _sync_result_surface() -> void:
	if _enhanced_results == null or _columns == null: return
	var enhanced: bool = bool(_enhanced_results.is_enhanced_active())
	_columns.visible = not enhanced; %ResultHeader.visible = not enhanced
	_enhanced_results.visible = enhanced
func trusted_applied_native_id(draft_active := false) -> int:
	return -1 if draft_active or _document.is_empty() else int(_document.get("nativeId", -1))
func current_encounter() -> Dictionary: return _document.duplicate(true)
func list_query() -> Dictionary: return {"offset": 0, "limit": 128}
func selected_identity() -> String:
	var selected := _list.get_selected_items()
	return "" if selected.is_empty() else str((_summaries[int(_list.get_item_metadata(selected[0]))] as Dictionary).get("identity", ""))

func _ready() -> void:
	_physical_actions = ProvidenceComplexPhysicalActions.new(%PhysicalRows, %AddPhysicalAction); _physical = _physical_actions.rows
	_physical_actions.changed.connect(_changed)
	_spell_tests = ProvidenceComplexEncounterTests.new(%MagicRows, %AddSpellTest, "magic", 10, _populate_result_picker)
	_item_tests = ProvidenceComplexEncounterTests.new(%ItemRows, %AddItemTest, "item", 5, _populate_result_picker)
	_magic = _spell_tests.rows; _items = _item_tests.rows
	ProvidenceEncounterChrome.bordered(_typed)
	for tests in [_spell_tests, _item_tests]:
		tests.changed.connect(_changed); tests.pick_requested.connect(_open_response_picker); tests.label_requested.connect(test_label_requested.emit); tests.changed_labels.connect(_update_validation)
	_columns.step_requested.connect(_open_step)
	_columns.result_selected.connect(func(index): _selected_result = index)
	_columns.target_label_requested.connect(target_label_requested.emit)
	_prompt_search.text_changed.connect(func(value): prompt_search_requested.emit(value))
	_prompt_results.item_activated.connect(_accept_prompt)
	_response_search.text_changed.connect(_response_query_changed)
	_response_results.item_activated.connect(_accept_response)
	_step_dialog.done.connect(_accept_step_dialog)
	_step_dialog.form_describe_requested.connect(func(query, request_id, slot): action_form_describe_requested.emit(query, request_id, slot))
	_step_dialog.target_search_requested.connect(func(query): action_target_search_requested.emit(query))
	_step_dialog.peek_requested.connect(func(kind, id, identity, context): semantic_target_open_requested.emit(kind, id, identity, context))
	_step_dialog.preview_requested.connect(func(kind, id, identity, status):
		if kind == "sound": sound_preview_requested.emit(id, identity, status)
		else: semantic_target_open_requested.emit(kind, id, identity, {}))
	_step_dialog.help_requested.connect(func(code, origin): code_help_requested.emit(code, origin))
	_copy_dialog.source_requested.connect(func(identity): copy_source_requested.emit(identity))
	_copy_dialog.accepted.connect(_accept_copy_source)
	_typed.text_changed.connect(_changed)
	_physical_result.item_selected.connect(func(_i): _changed())
	_typed_result.item_selected.connect(func(_i): _changed())
	_back_out.toggled.connect(func(_v): _changed())
	_attempts.value_changed.connect(func(_v): _changed())
	_rogue_enabled.toggled.connect(_rogue_toggled)
	_rogue_reset.toggled.connect(func(_v): _changed())
	if _enhanced_results != null:
		_enhanced_results.result_selected.connect(func(idx, owner_id):
			_selected_result = idx
			enhanced_result_selected.emit(owner_id))
		_enhanced_results.timeline_apply_requested.connect(func(owner_id, timeline): enhanced_timeline_apply_requested.emit(owner_id, timeline))
		_enhanced_results.timeline_clear_requested.connect(func(owner_id): enhanced_timeline_clear_requested.emit(owner_id))
		_enhanced_results.open_scenario_action_requested.connect(func(action_id): scenario_action_open_requested.emit(action_id))
		_enhanced_results.draft_changed.connect(_present_footer)

func set_summaries(result: Dictionary, revision: int, preferred_identity: String = "") -> void:
	var preferred := preferred_identity if not preferred_identity.is_empty() else str(_document.get("identity", ""))
	_summaries = (result.get("items", []) as Array).duplicate(true)
	_revision = revision
	_render_list(preferred)

func set_action_catalog(page: Dictionary) -> void:
	_definitions.clear(); _forms.clear()
	for value in page.get("items", []) as Array:
		var item := value as Dictionary
		_definitions[str(item.get("identity", ""))] = item
	for value in page.get("forms", []) as Array:
		var form := value as Dictionary
		_forms[str(form.get("identity", ""))] = form
	_step_dialog.set_catalog(page)
	_rebuild_drafts()

func set_document(result: Dictionary) -> void:
	_step_dialog.invalidate_document()
	_document = (result.get("encounter", {}) as Dictionary).duplicate(true); _baseline_fields = _document.duplicate(true)
	_references = (result.get("references", []) as Array).duplicate(true)
	_projection_steps = (result.get("steps", []) as Array).duplicate(true)
	_document["promptPreview"] = ProvidenceEncounterChrome.text_or_empty(result.get("promptPreview"))
	_document["responseControls"] = result.get("responseControls", {})
	_document["roguePreview"] = result.get("roguePreview", {})
	_revision = int(result.get("revision", _revision))
	_rebuild_drafts(); _populate_document(); restore_catalog_selection()
	if _enhanced_results != null:
		_enhanced_results.set_encounter(str(_document.get("identity", "")), _selected_result, _document.get("actions", []) as Array)
		_sync_result_surface()
	selection_changed.emit(_draft_encounter(), _references.duplicate(true))

func set_prompt_page(page: Dictionary) -> void:
	_prompt_items = (page.get("items", []) as Array).duplicate(true)
	_prompt_results.clear()
	for value in _prompt_items:
		var item := value as Dictionary
		_prompt_results.add_item("%d  ·  %s" % [int(item.get("nativeId", 0)), str(item.get("preview", ""))])
	if not _prompt_items.is_empty(): _prompt_results.select(0)

func set_target_label(kind: String, id: int, label: String) -> void: _columns.set_target_label(kind, id, label)
func set_test_label(kind: String, id: int, label: String) -> void: (_spell_tests if kind == "magic" else _item_tests).set_label(id, label)
func set_response_page(page: Dictionary) -> void:
	_response_items = (page.get("items", []) as Array).duplicate(true)
	_response_results.clear()
	for value in _response_items:
		var item := value as Dictionary
		_response_results.add_item("%d  ·  %s" % [int(item.get("nativeId", 0)), str(item.get("label", item.get("preview", "")))])
	if not _response_items.is_empty(): _response_results.select(0)

func set_rogue_page(page: Dictionary) -> void:
	_response_items = (page.get("items", []) as Array).duplicate(true)
	_response_results.clear()
	for value in _response_items:
		var item := value as Dictionary
		_response_results.add_item("%03d · %s · %s" % [int(item.get("nativeId", 0)), str(item.get("label", "Rogue Encounter")),
			preload("res://src/complex_rogue_response.gd").offered_text(int(item.get("enabledActions", 0)), item.get("returnedResults", []) as Array)])
	if not _response_items.is_empty(): _response_results.select(0)
func set_action_target_page(page: Dictionary) -> void: _step_dialog.set_action_target_page(page)
func set_action_form_description(description: Dictionary, request_id: int) -> void: _step_dialog.set_action_form_description(description, request_id)
func review_settings_change(impact: Dictionary) -> String: return await _step_dialog.review_settings_change(impact)
func set_copy_source_document(result: Dictionary) -> void: _copy_dialog.set_source_document(result)

func read_state() -> Dictionary:
	return {"identity": str(_document.get("identity", "")), "draft": _draft_encounter(), "query": _search.text, "result": _selected_result, "step": _selected_step}

func read_navigation_state() -> Dictionary:
	return preload("res://src/encounter_navigation_state.gd").capture(read_state(), _list, _step_dialog, _discovery_context)

var _discovery_context: Dictionary = {}

func set_discovery_context(selection: Dictionary) -> void:
	_discovery_context = selection.duplicate(true)

func prime_navigation_state(state: Dictionary) -> void:
	_search.set_block_signals(true)
	_search.text = str(state.get("query", ""))
	_search.set_block_signals(false)

func restore_navigation_state(state: Dictionary) -> void:
	_discovery_context = state.get("flowSelection", {}).duplicate(true)
	_selected_result = clampi(int(state.get("result", 0)), 0, RESULT_COUNT - 1)
	_selected_step = clampi(int(state.get("step", 0)), 0, STEPS_PER_RESULT - 1)
	_highlight_result(_selected_result)
	_list.get_v_scroll_bar().value = float(state.get("listScroll", 0))
	var dialog: Dictionary = state.get("dialog", {})
	if dialog.get("visible", false):
		_open_step(_selected_result * STEPS_PER_RESULT + _selected_step)
		_step_dialog.restore_navigation_state(dialog)

func catalog_identity(items: Array, preferred: String = "") -> String:
	return preload("res://src/record_navigation.gd").catalog_identity(items, _search.text, preferred if not preferred.is_empty() else str(_document.get("identity", "")), "nativeId")

func restore_catalog_selection() -> void:
	var scroll := _list.get_v_scroll_bar().value
	preload("res://src/record_navigation.gd").select_summary(_list, _summaries, str(_document.get("identity", "")))
	_list.get_v_scroll_bar().value = scroll

func accept_saved_document(draft: Dictionary) -> void:
	_step_dialog.accept_saved_document(draft)
	for key in ["promptMessageNativeId", "canBackOut", "maxTimes", "actionResult", "wordResult", "groups", "spellIds", "spellResults", "itemIds", "itemResults", "thief", "casteSuccess", "thiefSuccess", "thiefFail", "texts"]:
		_document[key] = draft.get(key); _baseline_fields[key] = draft.get(key)
	_baseline_steps = (draft.get("steps", []) as Array).duplicate(true)
	_update_validation()

func has_unapplied_changes() -> bool: return _record_dirty() or timeline_dirty()
func _record_dirty() -> bool:
	return _step_dialog.has_unapplied_changes() or (not _document.is_empty() and not preload("res://src/document_value_equality.gd").equal(_draft_encounter(), _baseline_draft()))
## The record's apply-draft request stores the steps, so only `applied` is kept.
func set_timeline_commit_handler(_handler: Callable, applied := Callable()) -> void:
	if _enhanced_results != null: _enhanced_results.timeline_applied_handler = applied
func enhanced_results() -> Control: return _enhanced_results
## The selected result has unapplied Enhanced steps; a timeline reload would lose them.
func timeline_dirty() -> bool: return _enhanced_results != null and _enhanced_results.dirty()
func _timeline_issue() -> Dictionary:
	var text: String = _enhanced_results.issue_text(false) if _enhanced_results != null else ""
	return {} if text.is_empty() else preload("res://src/editor_draft_apply.gd").failure(text, null)

func discard_draft() -> void:
	_step_dialog.cancel(); _document.merge(_baseline_fields, true); _rebuild_drafts(); _populate_document()
	if _enhanced_results != null: _enhanced_results.discard()


## Reopen after a stale-steps refusal: drops every unapplied edit, then reads
## the record and its selected result's steps again.
func reopen_after_refusal() -> void:
	var identity := str(_document.get("identity", ""))
	discard_draft()
	_enhanced_results.reopen()
	encounter_open_requested.emit(identity)

func commit_selected() -> void:
	if _document.is_empty(): return
	if _step_dialog.has_unapplied_changes() and not _step_dialog.accept_local_draft(): return
	var error := draft_error()
	if not error.is_empty(): _validation.text = str(error.get("error", "Complete the encounter draft.")); return
	await _enhanced_results.apply_with(_apply_record)


## Applies the record with the open result's steps (`timeline`) in one
## revision; null when neither changed.
func _apply_record(timeline: Dictionary) -> Variant:
	if not _record_dirty() and timeline.is_empty(): return null
	var draft := _draft_encounter()
	if commit_handler.is_valid(): return await commit_handler.call(draft, timeline)
	encounter_apply_draft_requested.emit(draft)
	return null

func set_compile_available(available: bool, reason: String = "") -> void:
	_compile.set_meta(&"available", available)
	_compile.disabled = not available or _enhanced_results.applying
	_compile.tooltip_text = reason if not available else "Compile the certified Classic encounter slice."

func focus_source(identity: String, slot: int, field: String) -> bool:
	preload("res://src/record_navigation.gd").select_summary(_list, _summaries, identity)
	if slot >= 0:
		_open_step(slot)
		return await _step_dialog.focus_source_target(slot % STEPS_PER_RESULT, field)
	_spell_tests.reveal_for_field(field); _item_tests.reveal_for_field(field)
	return preload("res://src/encounter_reference_navigation.gd").focus(field, {"promptMessage":_prompt, "thiefSuccess":_rogue_choice, "actionResult":_physical_result, "wordResult":_typed_result}, _magic, _items, %EncounterDetailScroll)

func _render_list(preferred_identity: String) -> void:
	var query := _search.text.strip_edges().to_lower()
	_list.clear()
	for index in range(_summaries.size()):
		var summary := _summaries[index] as Dictionary
		if not query.is_empty() and not ("%s %s" % [summary.get("nativeId", ""), summary.get("label", "")]).to_lower().contains(query): continue
		_list.add_item("%d · %s" % [int(summary.get("nativeId", 0)), ProvidenceEncounterChrome.visible_text(str(summary.get("label", "Unnamed encounter")))])
		_list.set_item_metadata(_list.item_count - 1, index)
	ProvidenceEncounterChrome.present_list(self, _summaries.size(), _list.item_count)
	if _list.item_count == 0: _clear_document(); return
	var selected := 0
	for visible in range(_list.item_count):
		if str((_summaries[int(_list.get_item_metadata(visible))] as Dictionary).get("identity", "")) == preferred_identity: selected = visible; break
	_list.select(selected); _list.ensure_current_is_visible.call_deferred()
	_select_summary(selected)

func _select_summary(visible_index: int) -> void:
	if visible_index >= 0 and visible_index < _list.item_count:
		encounter_open_requested.emit(str((_summaries[int(_list.get_item_metadata(visible_index))] as Dictionary).get("identity", "")))

func _populate_document() -> void:
	if _document.is_empty(): _clear_document(); return
	_updating = true; %EmptyState.dismiss()
	_identity.text = "Complex Encounter %d" % int(_document.get("nativeId", 0))
	_prompt.text = ProvidenceEncounterChrome.prompt_label(int(_document.get("promptMessageNativeId", 0)), str(_document.get("promptPreview", "")))
	_back_out.button_pressed = bool(_document.get("canBackOut", false))
	_attempts.value = int(_document.get("maxTimes", 0))
	_populate_result_picker(_physical_result, int(_document.get("actionResult", 0)))
	var texts := _document.get("texts", []) as Array
	_physical_actions.populate(texts, _document.get("groups", []) as Array)
	_typed_stored = str(texts[8]) if texts.size() > 8 else ""
	_typed.text = ProvidenceEncounterChrome.visible_text(_typed_stored)
	_populate_result_picker(_typed_result, int(_document.get("wordResult", 0)))
	_spell_tests.populate(_document.get("spellIds", []) as Array, _document.get("spellResults", []) as Array, _references, _populate_result_picker)
	_item_tests.populate(_document.get("itemIds", []) as Array, _document.get("itemResults", []) as Array, _references, _populate_result_picker)
	_rogue_enabled.button_pressed = bool(_document.get("thief", false))
	_rogue_reset.button_pressed = int(_document.get("thiefFail", 0)) != 0
	_render_rogue()
	_typed_count.text = "%d/%d" % [_typed.text.length(), TEXT_BYTES]
	_technical.text = "Data ED2 record %d · preserved casteSuccess %d · alignment byte and unknown encodings retained · revision %d" % [int(_document.get("nativeId", 0)), int(_document.get("casteSuccess", 0)), _revision]
	_updating = false
	_render_steps(); _update_flow(); _update_validation()

func _populate_result_picker(picker: OptionButton, value: int) -> void:
	picker.clear()
	var selected := -1
	for number in range(5):
		picker.add_item("Unavailable" if number == 0 else "Result %d" % number)
		picker.set_item_metadata(number, number)
		if number == value: selected = number
	if selected < 0:
		picker.add_item("Imported value %d" % value)
		picker.set_item_metadata(picker.item_count - 1, value)
		selected = picker.item_count - 1
	picker.select(selected)

func _render_rogue() -> void:
	preload("res://src/complex_rogue_response.gd").render(_document, _rogue_enabled, _rogue_choice, _open_rogue_button, _rogue_preview)

func _render_steps() -> void:
	_columns.render(_draft_steps, _definitions); _highlight_result(_selected_result)

func _open_step(global_slot: int) -> void:
	if _document.is_empty(): return
	_selected_result = global_slot / STEPS_PER_RESULT
	_selected_step = global_slot % STEPS_PER_RESULT
	_highlight_result(_selected_result)
	_step_dialog.open_step_for_kind(str(_document.get("identity", "")), "complex-encounter", "Complex Encounter", _selected_result, _selected_step, _projections_for_result(_selected_result), _columns.anchor_for(global_slot))

func _accept_step_dialog(result_index: int, local_steps: Array) -> void:
	for slot in range(result_index * STEPS_PER_RESULT, (result_index + 1) * STEPS_PER_RESULT): _draft_steps.erase(slot)
	for value in local_steps:
		var draft := (value as Dictionary).duplicate(true)
		draft["slot"] = result_index * STEPS_PER_RESULT + int(draft.get("slot", 0))
		_draft_steps[int(draft.slot)] = draft
	_render_steps(); _update_flow(); _update_validation()

func _projections_for_result(result_index: int) -> Array:
	return preload("res://src/encounter_step_projection.gd").for_result(result_index, _draft_steps, _definitions)

func _rebuild_drafts() -> void:
	_draft_steps = _draft_steps_from_projections(_projection_steps)
	_baseline_steps = _ordered_global_drafts()

func _draft_steps_from_projections(projections: Array) -> Dictionary:
	var result := {}
	if _forms.is_empty(): return result
	for result_index in range(RESULT_COUNT):
		var local_projections: Array = []
		for value in projections:
			var projection := value as Dictionary
			var slot := int(projection.get("slot", 0))
			if slot / STEPS_PER_RESULT != result_index: continue
			var local := projection.duplicate(true)
			local["slot"] = slot % STEPS_PER_RESULT
			local_projections.append(local)
		var local_drafts := (DraftProjection.from_steps(local_projections, _forms).drafts as Dictionary)
		for local_slot in local_drafts:
			var draft := (local_drafts[local_slot] as Dictionary).duplicate(true)
			draft["slot"] = result_index * STEPS_PER_RESULT + int(local_slot)
			result[int(draft.slot)] = draft
	return result

func _ordered_global_drafts() -> Array:
	var result: Array = []
	for result_index in range(RESULT_COUNT):
		var local := {}
		for local_slot in range(STEPS_PER_RESULT):
			var global_slot := result_index * STEPS_PER_RESULT + local_slot
			if _draft_steps.has(global_slot):
				var draft := (_draft_steps[global_slot] as Dictionary).duplicate(true)
				draft["slot"] = local_slot
				local[local_slot] = draft
		for value in DraftProjection.ordered(local):
			var draft := (value as Dictionary).duplicate(true)
			draft["slot"] = result_index * STEPS_PER_RESULT + int(draft.get("slot", 0))
			result.append(draft)
	return result

func _draft_encounter() -> Dictionary:
	if _document.is_empty(): return {}
	var texts: Array = _physical_actions.texts() + [ProvidenceEncounterChrome.stored_text(_typed_stored, _typed.text)]
	var groups: Array = _physical_actions.groups()
	return {
		"source": str(_document.get("identity", "")), "nativeId": int(_document.get("nativeId", 0)),
		"promptMessageNativeId": int(_document.get("promptMessageNativeId", 0)), "canBackOut": _back_out.button_pressed,
		"maxTimes": int(_attempts.value), "actionResult": _selected_value(_physical_result), "wordResult": _selected_value(_typed_result),
		"groups": groups, "spellIds": _test_values(_magic), "spellResults": _test_results(_magic),
		"itemIds": _test_values(_items), "itemResults": _test_results(_items), "thief": _rogue_enabled.button_pressed,
		"casteSuccess": int(_document.get("casteSuccess", 0)), "thiefSuccess": int(_document.get("thiefSuccess", 0)),
		"thiefFail": 1 if _rogue_reset.button_pressed else 0, "texts": texts, "steps": _ordered_global_drafts(),
	}

func _baseline_draft() -> Dictionary:
	if _document.is_empty(): return {}
	var result := _draft_encounter()
	for key in ["promptMessageNativeId", "canBackOut", "maxTimes", "actionResult", "wordResult", "groups", "spellIds", "spellResults", "itemIds", "itemResults", "thief", "casteSuccess", "thiefSuccess", "thiefFail", "texts"]:
		result[key] = _baseline_fields.get(key)
	result["steps"] = _baseline_steps.duplicate(true)
	return result

func _test_values(rows: Array) -> Array:
	var result: Array = []
	for row in rows: result.append(int((row as Dictionary).value))
	return result

func _test_results(rows: Array) -> Array:
	var result: Array = []
	for row in rows: result.append(_selected_value((row as Dictionary).result as OptionButton))
	return result

func _selected_value(picker: OptionButton) -> int:
	return int(picker.get_item_metadata(picker.selected)) if picker.selected >= 0 else 0

func draft_error() -> Dictionary:
	for slot in range(_physical.size()):
		var error := _text_error((_physical[slot] as Dictionary).text, "Physical action %d" % (slot + 1))
		if not error.is_empty(): return error
	var typed_error := _text_error(_typed, "Typed word")
	if not typed_error.is_empty(): return typed_error
	if _rogue_enabled.button_pressed and int(_document.get("thiefSuccess", 0)) < 0:
		return preload("res://src/editor_draft_apply.gd").failure("Choose a Rogue Encounter before enabling the Rogue response.", _rogue_choice)
	return _timeline_issue()

func _text_error(field: LineEdit, label: String) -> Dictionary:
	if field.text.length() > TEXT_BYTES: return preload("res://src/editor_draft_apply.gd").failure("%s is longer than 39 characters." % label, field)
	return {}

## Footer state only: timeline edits refresh it without re-announcing the selection,
## which would reload the timeline.
func _present_footer() -> void:
	if not _updating: ProvidenceEncounterChrome.present_with_results(self, not _document.is_empty(), has_unapplied_changes(), str(draft_error().get("error", "")), _enhanced_results, _footer_warning())


func _update_validation() -> void:
	if _updating: return
	%Callers.disabled = _document.is_empty()
	var error := draft_error()
	_present_footer()
	for field in _physical.map(func(row): return row.text) + [_typed]: ProvidenceEncounterChrome.mark_invalid(field, field == error.get("control"))
	selection_changed.emit(_draft_encounter(), _references.duplicate(true))

func _changed(_value = null) -> void:
	if _updating: return
	_typed_count.text = "%d/%d" % [_typed.text.length(), TEXT_BYTES]
	_update_flow(); _update_validation()

func _open_response_picker(kind: String, slot: int) -> void:
	_picker_kind = kind; _picker_slot = slot
	%ResponsePickerHeading.text = "CHOOSE %s" % kind.to_upper()
	_response_search.text = ""
	response_search_requested.emit(kind, "")
	_response_picker.popup_centered(Vector2i(680, 480)); _response_search.grab_focus()

func _choose_rogue() -> void:
	_picker_kind = "rogue-encounter"; _picker_slot = -1
	%ResponsePickerHeading.text = "CHOOSE ROGUE ENCOUNTER"
	_response_search.text = ""; rogue_search_requested.emit("")
	_response_picker.popup_centered(Vector2i(680, 480)); _response_search.grab_focus()

func _response_query_changed(query: String) -> void:
	if _picker_kind == "rogue-encounter": rogue_search_requested.emit(query)
	elif not _picker_kind.is_empty(): response_search_requested.emit(_picker_kind, query)

func _accept_response(index: int) -> void:
	if index < 0 or index >= _response_items.size(): return
	var item := _response_items[index] as Dictionary
	var id := int(item.get("nativeId", 0))
	if _picker_kind == "rogue-encounter":
		_document["thiefSuccess"] = id
		_document["roguePreview"] = {"summary": "%s · %s" % [str(item.get("label", "Rogue Encounter %d" % id)),
			preload("res://src/complex_rogue_response.gd").offered_text(int(item.get("enabledActions", 0)), item.get("returnedResults", []) as Array)]}
	else:
		(_spell_tests if _picker_kind == "magic" else _item_tests).set_choice(_picker_slot, id, str(item.get("label", "Selected")))
	_response_picker.hide(); _render_rogue(); _changed()

func _rogue_toggled(_enabled: bool) -> void: _render_rogue(); _changed()

func _open_rogue() -> void:
	var id := int(_document.get("thiefSuccess", 0))
	if id >= 0:
		semantic_target_open_requested.emit("rogue-encounter", id, "rogue-encounter:%d" % id, {"returnIdentity": str(_document.get("identity", "")), "result": _selected_result, "step": _selected_step, "field": "rogue"})

func _update_flow() -> void:
	var lines: Array[String] = []
	lines.append("Physical exact set → %s" % _result_label(_selected_value(_physical_result)))
	lines.append("Magic tests in order → %s" % ("disabled by slot 1" if _magic.is_empty() or int((_magic[0] as Dictionary).value) == 0 else "configured results"))
	lines.append("Item tests in order → %s" % ("disabled by slot 1" if _items.is_empty() or int((_items[0] as Dictionary).value) == 0 else "configured results"))
	lines.append("Typed reply → %s" % _result_label(_selected_value(_typed_result)))
	lines.append("Unmatched attempt → Result 4")
	if int(_attempts.value) > 1: lines.append("Final failed attempt → Result 3")
	if _rogue_enabled.button_pressed: lines.append("Rogue Encounter %d returns → results in this Complex Encounter" % int(_document.get("thiefSuccess", 0)))
	_flow_text.text = "\n".join(lines)

func _result_label(value: int) -> String: return "unavailable" if value == 0 else "Result %d" % value

func _highlight_result(result_index: int) -> void: _columns.select(result_index)

func _find_prompt() -> void:
	_prompt_search.text = ""; prompt_search_requested.emit("")
	_prompt_picker.popup_centered(Vector2i(620, 430)); _prompt_search.grab_focus()

func _accept_prompt(index: int) -> void:
	if index < 0 or index >= _prompt_items.size(): return
	var item := _prompt_items[index] as Dictionary
	_document["promptMessageNativeId"] = int(item.get("nativeId", 0))
	_document["promptPreview"] = str(item.get("preview", ""))
	_prompt.text = "%d  ·  %s" % [int(item.get("nativeId", 0)), str(item.get("preview", ""))]
	_prompt_picker.hide(); _changed()

func _preview_prompt() -> void:
	if not _document.is_empty(): message_open_requested.emit(int(_document.get("promptMessageNativeId", 0)))


func _copy() -> void:
	if not _document.is_empty(): _copy_dialog.open_for(str(_document.get("identity", "")), _summaries, %CopyEncounter, "Complex")

func _duplicate() -> void:
	if not _document.is_empty(): duplicate_requested.emit(str(_document.get("identity", "")))
func _accept_copy_source(source: Dictionary, sections: Dictionary) -> void:
	var encounter := source.get("encounter", {}) as Dictionary
	if encounter.is_empty(): return
	_updating = true
	if bool(sections.get("promptSettings", false)):
		for key in ["promptMessageNativeId", "canBackOut", "maxTimes", "casteSuccess", "thief", "thiefSuccess", "thiefFail"]: _document[key] = encounter.get(key)
		_document["promptPreview"] = str(source.get("promptPreview", ""))
		_document["roguePreview"] = source.get("roguePreview", {})
	if bool(sections.get("responses", false)):
		for key in ["actionResult", "wordResult", "groups", "spellIds", "spellResults", "itemIds", "itemResults", "texts"]:
			_document[key] = (encounter.get(key) as Array).duplicate(true) if encounter.get(key) is Array else encounter.get(key)
	if bool(sections.get("programs", false)):
		_draft_steps = _draft_steps_from_projections(source.get("steps", []) as Array)
		_enhanced_results.request_copy(str(encounter.get("identity", "")), "Complex %d" % int(encounter.get("nativeId", 0)))
	_updating = false; _populate_document()


func _previous() -> void: _step_list(-1)
func _next() -> void: _step_list(1)
func _step_list(delta: int) -> void:
	var selected := _list.get_selected_items()
	var target: int = (selected[0] + delta) if not selected.is_empty() else -1
	if target >= 0 and target < _list.item_count: _list.select(target); _select_summary(target)

func _lowercase_typed() -> void: _typed.text = _typed.text.to_lower(); _changed()
func _toggle_technical(visible: bool) -> void: _technical.visible = visible; %TechnicalDetails.text = ("▾" if visible else "▸") + "  Developer details"
func _go_to_issue() -> void:
	var missing := _missing_test()
	if draft_error().get("control") == null and not _enhanced_results.issues().is_empty(): _enhanced_results.focus_first_issue(); return
	if draft_error().is_empty() and missing != null: missing.grab_focus(); return
	preload("res://src/editor_draft_apply.gd").focus_error(draft_error(), _prompt)
func _missing_test() -> Control: return _spell_tests.first_missing() if _spell_tests.first_missing() != null else _item_tests.first_missing()
func _test_warning() -> String:
	var count := (_spell_tests.rows + _item_tests.rows).filter(func(row): return row.missing and int(row.value) != 0).size()
	return "" if count == 0 else ProvidenceEncounterChrome.issue_count_text(count, "a test names a missing spell or item")
## A failed Apply, else steps or tests naming missing records; none block Apply.
func _footer_warning() -> String:
	if not _enhanced_results.commit_problem.is_empty(): return _enhanced_results.commit_problem
	var timeline: String = _enhanced_results.issue_text(true)
	return timeline if not timeline.is_empty() else _test_warning()
func _toggle_flow() -> void:
	_flow_text.visible = not _flow_text.visible
	%FlowSummary.text = ("▾" if _flow_text.visible else "▸") + "  RESULT FLOW SUMMARY"

func _open_code_helper() -> void:
	var draft := _draft_steps.get(_selected_result * STEPS_PER_RESULT + _selected_step, {}) as Dictionary
	code_help_requested.emit(abs(int((_definitions.get(str(draft.get("actionIdentity", "")), {}) as Dictionary).get("opcode", 0))), %OpenCodeHelper)

func _preview_selected_sound() -> void:
	var draft := _draft_steps.get(_selected_result * STEPS_PER_RESULT + _selected_step, {}) as Dictionary
	var definition := _definitions.get(str(draft.get("actionIdentity", "")), {}) as Dictionary
	if str(definition.get("targetFamily", "")) != "sound":
		_validation.text = "Select a Play Sound step to audition it."
		return
	sound_preview_requested.emit(int(draft.get("targetNativeId", 0)), "", "")

func _open_manual() -> void: manual_requested.emit(17, %OpenManual)
func _on_search_changed(_text: String) -> void:
	if not has_unapplied_changes(): _render_list(str(_document.get("identity", "")))

func _clear_document() -> void:
	%Callers.disabled = true
	_step_dialog.invalidate_document()
	_document.clear(); _baseline_fields.clear(); _projection_steps.clear(); _draft_steps.clear(); _baseline_steps.clear()
	_identity.text = ""; _prompt.text = ""; %EmptyState.present(_summaries.size(), _search.text, true)
	_render_steps(); ProvidenceEncounterChrome.present(self, false, false, "")
