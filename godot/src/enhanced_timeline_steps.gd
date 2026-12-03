extends RefCounted

# Step vocabulary for the Rebuilt Enhanced timeline: plain names for Classic
# codes, the step cards, call arguments, and the issues a step can carry. An
# issue is anything that leaves a step unable to do its job (a Classic code
# with no target, a call to a Scenario Action that no longer exists); hosts
# count issues in their footer and Apply stays disabled until they are fixed.

const PARTY_PARAMETERS := ["recipient", "hero_id", "who", "target"]
# Codes that name no record and whose stored number means nothing to an author.
const PLAIN_DETAILS := {24: "Continue to the next step", 14: "Choose who the next steps affect"}


# `action_problem` names why a call cannot run (missing, private, not allowed
# here); the panel knows the whole catalog. `targets` answers whether a Classic
# target exists; while it does not know, only an unchosen zero is an issue.
static func issue(step: Dictionary, meta: Dictionary, action_problem: String, targets: RefCounted) -> String:
	if str(step.get("kind", "")) == "call-scenario-action":
		if not action_problem.is_empty(): return action_problem
		# Scenario Action parameters have no defaults, so each needs a value or binding.
		var supplied: Dictionary = step.get("arguments", {}) as Dictionary
		for raw in meta.get("parameters", []) as Array:
			var name := str((raw as Dictionary).get("name", ""))
			if not argument_supplied(supplied.get(name)): return argument_issue(name)
		return ""
	var act: Dictionary = step.get("action", {}) as Dictionary
	var opcode := int(act.get("rawOpcode", act.get("code", 0)))
	if targets == null or not targets.checked(opcode): return ""
	var id := int(act.get("targetNativeId", 0))
	var noun: String = targets.noun(opcode)
	var known: int = targets.existence(opcode, id)
	if unchosen(opcode, id, targets): return "%s needs a value" % _capital(noun)
	if known == 0 and targets.is_blank(opcode, id): return "%s %d is empty: choose another %s" % [_capital(noun), id, noun]
	if known == 0: return "Missing %s %d: choose %s" % [noun, id, with_article(noun)]
	return ""


# Native 0 means no record was chosen, except Extra Action Point 0, which is a
# real record. A record 0 the scenario does hold stays chosen.
static func unchosen(opcode: int, id: int, targets: RefCounted) -> bool:
	return id == 0 and targets.checked(opcode) and targets.kind_for(opcode) != "extra-action-point" and targets.existence(opcode, 0) != 1


static func argument_issue(name: String) -> String:
	return "%s needs a value" % _capital(name)


static func _capital(text: String) -> String:
	return text.left(1).to_upper() + text.substr(1)


## "an Extra Action Point", "a message".
static func with_article(noun: String) -> String:
	return ("an " if noun.left(1).to_lower() in ["a", "e", "i", "o", "u"] else "a ") + noun


static func argument_supplied(argument: Variant) -> bool:
	if not argument is Dictionary or (argument as Dictionary).is_empty(): return false
	if str(argument.get("kind", "")) != "literal": return true
	var literal: Variant = argument.get("value", {})
	return literal is Dictionary and (literal as Dictionary).get("value") != null


# Cards take colours from the TimelineCard theme type so high contrast can
# restyle them: the category accent marks only the left strip; selection is
# blue and an issue is danger red.
# `unchosen` keeps the target text ("No message chosen") as the subtitle while
# the card is still marked as an issue.
static func build_card(index: int, step: Dictionary, selected: bool, name: String, problem: String, target_text: String, palette: Control, on_select: Callable, unchosen := false) -> PanelContainer:
	var is_call := str(step.get("kind", "")) == "call-scenario-action"
	var color := func(name: String) -> Color: return palette.get_theme_color(name, "TimelineCard")
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = color.call("surface_selected" if selected else "surface")
	style.border_color = color.call("issue" if not problem.is_empty() else ("selected" if selected else "border"))
	style.set_border_width_all(2 if selected or not problem.is_empty() else 1)
	style.border_width_left = 4
	style.border_blend = false
	style.set_corner_radius_all(4)
	style.set_content_margin_all(4)
	card.add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 1)
	card.add_child(column)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	column.add_child(top)
	var strip := ColorRect.new()
	strip.custom_minimum_size = Vector2(3, 0)
	strip.color = color.call("call" if is_call else "classic")
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(strip)
	var title := Button.new()
	title.flat = true
	title.alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.text = "%d  %s" % [index + 1, name]
	title.add_theme_color_override("font_color", color.call("text"))
	title.add_theme_font_size_override("font_size", 12)
	# The card border shows selection; a focus ring on an unselected card would
	# read as a second selection.
	title.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	title.pressed.connect(on_select.bind(index))
	top.add_child(title)
	if is_call: top.add_child(_tag("SCENARIO ACTION", color.call("call")))
	else: top.add_child(_tag("Code %d" % int((step.get("action", {}) as Dictionary).get("rawOpcode", (step.get("action", {}) as Dictionary).get("code", 0))), color.call("detail")))
	if index >= 8: top.add_child(_tag("PAST 8", color.call("detail")))
	var detail := Label.new()
	detail.clip_text = true
	detail.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	detail.add_theme_font_size_override("font_size", 11)
	detail.add_theme_color_override("font_color", color.call("issue" if not problem.is_empty() else "detail"))
	if not problem.is_empty() and not unchosen: detail.text = problem
	elif is_call: detail.text = summarize_args(step.get("arguments", {}) as Dictionary)
	else: detail.text = target_text
	# Lines the detail up with the title's text inside its flat button.
	var indent := MarginContainer.new()
	indent.add_theme_constant_override("margin_left", 17)
	indent.add_child(detail)
	column.add_child(indent)
	return card


## A Classic step's target as the author knows it: "Message 3 · The gate opens".
static func target_text(act: Dictionary, targets: RefCounted) -> String:
	var opcode := int(act.get("rawOpcode", act.get("code", 0)))
	var id := int(act.get("targetNativeId", 0))
	if targets.is_parameter_row(opcode): return "Settings row %d (edit in Classic step editor)" % id
	if targets.kind_for(opcode).is_empty(): return PLAIN_DETAILS.get(absi(opcode), "Value %d" % id)
	if unchosen(opcode, id, targets): return "No %s chosen" % targets.noun(opcode)
	var named := "%s %d" % [_capital(targets.noun(opcode)), id]
	var label: String = targets.label(opcode, id)
	return "%s · %s" % [named, label] if not label.is_empty() else named


static func _tag(text: String, color: Color) -> Label:
	var tag := Label.new()
	tag.text = text
	tag.add_theme_color_override("font_color", color)
	tag.add_theme_font_size_override("font_size", 10)
	return tag


## A new call step supplies no arguments: a seeded 0 or "" would apply as a
## choice the author never made ("pay 0 gold"), so each parameter starts
## unset, marked Required, and blocks Apply until the author gives it a value.
static func default_args_for(_meta: Dictionary) -> Dictionary:
	return {}


static func summarize_args(args: Dictionary) -> String:
	if args.is_empty(): return "No arguments"
	var parts: Array[String] = []
	for key in args:
		var literal: Dictionary = (args[key] as Dictionary).get("value", {}) as Dictionary
		var value: Variant = literal.get("value", "")
		var text := str(int(value)) if str(literal.get("kind", "")) == "int" else str({"lead": "Lead character", "picked": "Picked character", "party": "Whole party"}.get(str(value), str(value)))
		parts.append("%s: %s" % [str(key), text])
	return " · ".join(parts)
