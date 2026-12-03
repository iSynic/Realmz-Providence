class_name ProvidenceEncounterResultPrograms
extends VBoxContainer
## The four Classic result programs of a Simple or Complex Encounter, one tab per
## result. Only authored steps are listed, then one add row: empty slots are not
## drawn. Steps keep their Classic slot numbers, so a gap stays visible.

signal step_requested(global_slot: int)
signal result_selected(result_index: int)
## Asks the host for the name of a step's target, such as a message's text.
signal target_label_requested(kind: String, id: int)

const RESULTS := 4
const STEPS := 8
const Presentation = preload("res://src/action_step_presentation.gd")

var selected := 0
var _steps := {}
var _definitions := {}
var _buttons := {}
var _callers: Array = []
var _labels := {}


func _ready() -> void:
	for index in RESULTS:
		(%Tabs.get_child(index) as Button).pressed.connect(select.bind(index, true))
	%AddStep.pressed.connect(func(): step_requested.emit(selected * STEPS + _first_free()))
	render({}, {})


## `draft_steps` maps global slot (result * 8 + step) to a step draft.
func render(draft_steps: Dictionary, definitions: Dictionary) -> void:
	_steps = draft_steps
	_definitions = definitions
	for index in RESULTS:
		var used := _used(index)
		(%Tabs.get_child(index) as Button).text = "Result %d  ·  %s" % [index + 1,
			"empty" if used == 0 else "%d step%s" % [used, "" if used == 1 else "s"]]
	_render_selected()


func select(index: int, notify := false) -> void:
	selected = clampi(index, 0, RESULTS - 1)
	for tab in RESULTS: (%Tabs.get_child(tab) as Button).set_pressed_no_signal(tab == selected)
	_render_selected()
	if notify: result_selected.emit(selected)


## Names what runs the selected result, for example "Run by Option 1 and Option 3".
func set_callers(per_result: Array) -> void:
	_callers = per_result.duplicate()
	%RunBy.text = str(_callers[selected]) if selected < _callers.size() else ""


## Names a step target; an empty label keeps the plain "Message 25" summary.
func set_target_label(kind: String, id: int, label: String) -> void:
	_labels["%s:%d" % [kind, id]] = label.replace("\n", " ").strip_edges()
	_render_selected()


func anchor_for(global_slot: int) -> Control:
	return _buttons.get(global_slot % STEPS, %AddStep)


func _render_selected() -> void:
	for button in _buttons.values():
		(button as Node).get_parent().remove_child(button); (button as Node).queue_free()
	_buttons.clear()
	for local in STEPS:
		var draft := _steps.get(selected * STEPS + local, {}) as Dictionary
		if not draft.is_empty(): _add_step_button(local, draft)
	var used := _used(selected)
	%StepCount.text = "%d of %d steps" % [used, STEPS]
	%AddStep.disabled = used >= STEPS
	%AddStep.text = "+ Add step" if used > 0 else "+ Add the first step"
	%EmptyHint.visible = used == 0
	%RunBy.text = str(_callers[selected]) if selected < _callers.size() else ""


func _add_step_button(local: int, draft: Dictionary) -> void:
	var definition := _definitions.get(str(draft.get("actionIdentity", "")), {}) as Dictionary
	var button := Button.new()
	# The action name leads in primary text; its Classic code is developer detail.
	button.text = "Slot %d    %s  ·  %s" % [local + 1, str(definition.get("label", "Classic action")), _summary(draft, definition)]
	button.tooltip_text = "%s\n%s" % [button.text, Presentation.action_label(definition, "Classic action")]
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.custom_minimum_size.y = 30
	button.pressed.connect(func(): step_requested.emit(selected * STEPS + local))
	%Steps.add_child(button)
	%Steps.move_child(button, %AddRow.get_index())
	_buttons[local] = button


func _summary(draft: Dictionary, definition: Dictionary) -> String:
	if draft.has("settings"):
		var values := (draft.settings as Dictionary).get("values", {}) as Dictionary
		var parts: Array[String] = []
		for key in values.keys().slice(0, 2): parts.append("%s %s" % [str(key).replace("_", " "), str(values[key])])
		if not parts.is_empty(): return " · ".join(parts)
	var raw: Variant = definition.get("targetKind", definition.get("targetFamily"))
	var kind := "" if raw == null else str(raw)
	if kind.is_empty(): return "no arguments"
	var id := int(draft.get("targetNativeId", 0))
	var key := "%s:%d" % [kind, id]
	if not _labels.has(key): _labels[key] = ""; target_label_requested.emit(kind, id)
	var label := str(_labels[key])
	return "%s %d" % [kind.replace("-", " ").capitalize(), id] + ("" if label.is_empty() else " · " + label)


func _used(result_index: int) -> int:
	var used := 0
	for local in STEPS: if _steps.has(result_index * STEPS + local): used += 1
	return used


func _first_free() -> int:
	for local in STEPS: if not _steps.has(selected * STEPS + local): return local
	return STEPS - 1
