extends RefCounted
## Resolves the pictures and spells a Status Effect names so authors choose them
## by thumbnail and name. Icons are exact CICN resources, read through the same
## rule-reference catalog the Caste portrait uses; spells come from the complete
## spell catalog. Accepted choices change only the view's draft.

const ICON_FIELD := "defaultIcon"

var _view: Control
var _operations: ProvidenceEditorOperation
var _read_context: Callable
var _read_bridge: Callable
var _open_target: Callable
var _picker
var _generation := 0
var _choices: Dictionary = {}


func initialize(view: Control, operations: ProvidenceEditorOperation, read_context: Callable, read_bridge: Callable) -> void:
	_view = view; _operations = operations; _read_context = read_context; _read_bridge = read_bridge
	_picker = preload("res://src/rule_reference_picker.tscn").instantiate()
	view.add_child(_picker)
	view.icon_choice_requested.connect(choose_icon)
	view.icon_preview_requested.connect(preview_icon)
	view.icon_open_requested.connect(open_icon)
	_picker.search_requested.connect(_search)
	_picker.preview_requested.connect(_preview_choice)
	_picker.accepted.connect(func(choice: Dictionary, context: Dictionary):
		if choice.get("available", false) and context.get("generation") == _generation:
			_view.accept_icon(str(context.slot), int(choice.value)))


func configure_navigation(open_target: Callable) -> void:
	_open_target = open_target


func reset() -> void:
	_generation += 1
	_choices.clear()
	if is_instance_valid(_picker) and _picker.visible: _picker.cancel(false)


func dispose() -> void:
	reset()
	_view = null; _read_context = Callable(); _read_bridge = Callable(); _open_target = Callable()


func load_spells(operation: ProvidenceEditorOperation) -> void:
	var reader := preload("res://src/record_catalog_reader.gd")
	var generation := _generation
	var response: Dictionary = await reader.load_all(operation.request, "spell.catalog", func(): return generation == _generation,
		{"class": 0, "level": 0, "query": "", "showUnused": false})
	if generation == _generation and response.get("ok", false): _view.set_spell_choices(response.result.get("items", []))


func choose_icon(slot: String, current: int) -> void:
	if _read_bridge.call() == null: return
	_picker.begin({"field": ICON_FIELD, "slot": slot, "currentValue": current, "label": "icon",
		"destination": "%s · %s" % [_view.current_effect_name(), slot.capitalize()], "allowNone": false,
		"requirePreview": true, "picturePreview": true, "generation": _generation}, _view.get_viewport().gui_get_focus_owner())


func preview_icon(slot: String, value: int) -> void:
	var generation := _generation
	var response := await _read_preview(value)
	if generation != _generation or not is_instance_valid(_view): return
	var decoded := preload("res://src/spell_presentation.gd").decode(response)
	var textures: Array = decoded.get("textures", [])
	_choices[slot] = decoded.get("choice", {})
	_view.show_icon(slot, textures[0] if not textures.is_empty() else null, str(decoded.get("choice", {}).get("label", "")))


func open_icon(slot: String) -> void:
	var choice: Dictionary = _choices.get(slot, {})
	if choice.get("targetIdentity") == null or not _open_target.is_valid(): return
	var context := {"targetStatus": "application-resource" if choice.get("ownership") == "stock" else "scenario-resource"}
	await _open_target.call("monster-appearance", int(choice.get("value", 0)), str(choice.targetIdentity), context)


func _read_preview(value: int) -> Dictionary:
	while is_instance_valid(_view) and _operations.busy: await _view.get_tree().process_frame
	if not is_instance_valid(_view) or _read_bridge.call() == null: return {"ok": false, "error": "No active project session."}
	return await _operations.run_workflow(_read_bridge.call(), "", func(operation):
		return await operation.request("rule-reference.preview", {"expectedRevision": int(_read_context.call().revision), "field": ICON_FIELD, "value": value}))


func _search(query: Dictionary, generation: int) -> void:
	var response: Dictionary = await _operations.run_workflow(_read_bridge.call(), "Browse icons", func(operation):
		return await operation.request("rule-reference.list", {"expectedRevision": int(_read_context.call().revision), "query": query}))
	if response.get("busy", false): _picker.retry_search(query, generation)
	else: _picker.receive_page(response, generation)


func _preview_choice(choice: Dictionary, generation: int) -> void:
	if not choice.get("available", false): return
	var response := await _read_preview(int(choice.value))
	_picker.receive_spell_preview(response, generation, int(choice.value))
