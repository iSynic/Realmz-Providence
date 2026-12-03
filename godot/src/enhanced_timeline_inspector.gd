extends RefCounted

# Field rows for the selected step. A Classic step shows its kind as a label
# (a different kind is a different step, added with + Classic code) and picks
# its target by name; a call step shows one row per Scenario Action parameter.
# Value fields stop at FIELD_MAX so wide hosts do not stretch them.

const Steps = preload("res://src/enhanced_timeline_steps.gd")
const Picker = preload("res://src/enhanced_timeline_target_picker.gd")
const FIELD_MAX := 640.0
# A number needs only a few digits; a wide spin box reads as a text field.
const NUMBER_MAX := 160.0
const LABEL_WIDTH := 170.0
# Parameter types as an author reads them.
const TYPE_WORDS := {"int": "number", "string": "text", "bool": "yes/no"}
const PARTY_TARGETS := [
	["Lead character", "lead"],
	["Picked character", "picked"],
	["Whole party", "party"],
]
# Where each record kind is written, for a scenario that has none of it yet.
const ROUTES := {
	"message": ["Open Strings", "text.messages"], "simple-encounter": ["Open Simple Encounters", "encounters.simple"],
	"complex-encounter": ["Open Complex Encounters", "encounters.complex"], "shop": ["Open Shops", "economy.shops"],
	"treasure": ["Open Treasure", "economy.treasure"], "picture": ["Open Scenario Pictures", "assets.pictures"],
	"sound": ["Open Scenario Sounds", "assets.sounds"], "player-map": ["Open Player Maps", "player-maps.map-records"],
	"extra-action-point": ["Open Extra Action Points", "scripts.macros"], "quest": ["Open Quests", "scripts.quests"],
	"text-resource": ["Open Reference Strings", "text.text-resources"], "monster": ["Open Monster Editor", "combat.monsters"],
}


static func cap_width(row: Control, field: Control, widest := FIELD_MAX) -> void:
	field.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	# The row is laid out (and resized) after it enters the tree, which sizes the field.
	row.resized.connect(func(): field.custom_minimum_size.x = clampf(row.size.x - LABEL_WIDTH - 12.0, 120.0, widest))


static func _row(box: Container, caption: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var label := Label.new()
	label.custom_minimum_size = Vector2(LABEL_WIDTH, 0)
	label.text = caption
	row.add_child(label)
	box.add_child(row)
	return row


# `on_route` opens another workbench (Strings) when the scenario has none of
# the records this step needs yet.
static func classic_rows(box: Container, act: Dictionary, targets: RefCounted, problem: String, on_target: Callable, on_route: Callable) -> void:
	var opcode := int(act.get("rawOpcode", act.get("code", 0)))
	var id := int(act.get("targetNativeId", 0))
	var kind_row := _row(box, "Kind")
	var kind := Label.new()
	kind.text = targets.code_name(opcode)
	kind.tooltip_text = "To use a different kind of step, add it with + Classic code."
	kind_row.add_child(kind)
	var noun: String = targets.noun(opcode)
	if not targets.checked(opcode):
		var caption := "Settings row" if targets.is_parameter_row(opcode) else (Steps._capital(noun) if not targets.kind_for(opcode).is_empty() else "Value")
		var value_row := _row(box, caption)
		var spin := _number(id, -32768, on_target)
		value_row.add_child(spin)
		cap_width(value_row, spin, NUMBER_MAX)
		if targets.is_parameter_row(opcode): _issue_line(box, "Edit this row's settings in the Classic step editor.").get_child(0).theme_type_variation = &"ScriptQuiet"
		return
	var row := _row(box, Steps._capital(noun))
	if targets.kind_is_empty(opcode):
		_no_records(row, noun, targets.kind_for(opcode), on_route)
		return
	var picker: Button = Picker.new()
	picker.setup(targets, opcode, id, _picker_text(targets, opcode, id, noun))
	picker.chosen.connect(func(chosen_id): on_target.call(chosen_id))
	row.add_child(picker)
	cap_width(row, picker)
	if not problem.is_empty():
		for state in ["normal", "hover", "focus", "pressed"]: picker.add_theme_stylebox_override(state, _issue_border(picker, state))
		_issue_line(box, problem)


static func _picker_text(targets: RefCounted, opcode: int, id: int, noun: String) -> String:
	if Steps.unchosen(opcode, id, targets): return "Choose %s" % Steps.with_article(noun)
	var label: String = targets.label(opcode, id)
	if not label.is_empty() or targets.existence(opcode, id) == 1: return targets.option_text(id, label)
	return "Missing %s %d" % [noun, id] if targets.existence(opcode, id) == 0 else str(id)


static func _number(id: int, minimum: int, on_target: Callable) -> SpinBox:
	var spin := SpinBox.new()
	spin.min_value = minimum
	spin.max_value = 32767
	spin.value = id
	spin.value_changed.connect(func(value): on_target.call(int(value)))
	return spin


# The scenario has none of this kind yet: say so and offer where to make one.
static func _no_records(row: HBoxContainer, noun: String, kind: String, on_route: Callable) -> void:
	var line := Label.new()
	line.theme_type_variation = &"ScriptIssue"
	line.text = "This scenario has no %ss yet" % noun
	row.add_child(line)
	if ROUTES.has(kind) and on_route.is_valid():
		var open := Button.new()
		open.text = str(ROUTES[kind][0])
		open.pressed.connect(func(): on_route.call(str(ROUTES[kind][1])))
		row.add_child(open)


static func _issue_line(box: Container, problem: String) -> Control:
	var line := Label.new()
	line.theme_type_variation = &"ScriptIssue"
	line.text = problem
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var indent := MarginContainer.new()
	indent.add_theme_constant_override("margin_left", int(LABEL_WIDTH) + 10)
	indent.add_child(line)
	box.add_child(indent)
	return indent


static func _issue_border(field: Control, style_name: String) -> StyleBox:
	var base := field.get_theme_stylebox(style_name)
	var style: StyleBoxFlat = base.duplicate() if base is StyleBoxFlat else StyleBoxFlat.new()
	style.border_color = field.get_theme_color("font_color", "ScriptIssue")
	style.set_border_width_all(2)
	return style


# An argument with no value and no binding shows blank ("Required") rather than
# a default the author did not choose, and stays marked until a value is entered.
static func parameter_row(box: Container, param: Dictionary, args: Dictionary, on_value: Callable) -> void:
	var name := str(param.get("name", ""))
	var type := str(param.get("valueType", "string"))
	var is_party := type == "string" and name in Steps.PARTY_PARAMETERS
	var row := _row(box, "%s (%s)" % [name, "party member" if is_party else TYPE_WORDS.get(type, type)])
	var missing := not Steps.argument_supplied(args.get(name))
	var literal: Variant = ((args.get(name, {}) as Dictionary).get("value", {}) as Dictionary).get("value", null)
	var field := _argument_field(name, type, is_party, missing, literal, on_value)
	row.add_child(field)
	cap_width(row, field, NUMBER_MAX if type in ["int", "bool"] else FIELD_MAX)
	if not missing: return
	for state in ["normal", "focus", "hover"]: field.add_theme_stylebox_override(state, _issue_border(field, state))
	var line := _issue_line(box, Steps.argument_issue(name))
	# The first value clears the mark; the step list recounts issues itself.
	field.set_meta("settle", func():
		for state in ["normal", "focus", "hover"]: field.remove_theme_stylebox_override(state)
		if is_instance_valid(line): line.queue_free())


static func _argument_field(name: String, type: String, is_party: bool, missing: bool, literal: Variant, on_value: Callable) -> Control:
	if type == "int" and not missing:
		var spin := SpinBox.new()
		spin.min_value = -999999
		spin.max_value = 999999
		spin.value = int(literal)
		spin.value_changed.connect(func(value): on_value.call(name, "int", int(value)))
		return spin
	if type == "int":
		var number := LineEdit.new()
		number.placeholder_text = "Required"
		number.text_changed.connect(func(text: String):
			if not text.strip_edges().is_valid_int(): return
			on_value.call(name, "int", text.strip_edges().to_int())
			_settle(number))
		return number
	if type == "bool":
		# Yes/No with nothing chosen, so an unset value never reads as No.
		var choice := OptionButton.new()
		choice.add_item("Yes")
		choice.add_item("No")
		choice.select(-1 if missing else (0 if bool(literal) else 1))
		if missing: choice.text = "Required"
		choice.item_selected.connect(func(index):
			on_value.call(name, "bool", index == 0)
			_settle(choice))
		return choice
	if is_party:
		var option := OptionButton.new()
		for index in PARTY_TARGETS.size():
			option.add_item(PARTY_TARGETS[index][0])
			option.set_item_metadata(index, PARTY_TARGETS[index][1])
		option.select(-1)
		for index in PARTY_TARGETS.size():
			if str(literal) == PARTY_TARGETS[index][1]: option.select(index)
		if option.selected < 0: option.text = "Required"
		option.item_selected.connect(func(index):
			on_value.call(name, "string", str(option.get_item_metadata(index)))
			_settle(option))
		return option
	var edit := LineEdit.new()
	edit.text = str(literal) if literal != null else ""
	edit.placeholder_text = "Required" if missing else ""
	edit.text_changed.connect(func(text):
		on_value.call(name, "string", text)
		_settle(edit))
	return edit


static func _settle(field: Control) -> void:
	if field.has_meta("settle"):
		(field.get_meta("settle") as Callable).call()
		field.remove_meta("settle")
