class_name ProvidenceScenarioSectionEditor
extends VBoxContainer

const SOURCE_FIELDS := {"startLocation.map":"ChooseStartupLand", "startLocation.coordinate.x":"StartupX",
		"startLocation.coordinate.y":"StartupY", "startup.name":"ScenarioName", "startup.markerFilename":"MarkerFile",
		"startup.recommendedPartyLevels":"RecommendedLevel", "startup.maximumPartyLevels":"MaximumLevel",
		"startup.creatorUserCheck":"CreatorUserCheck", "campaign.contact.title":"ContactTitle",
		"campaign.contact.email":"ContactEmail", "campaign.contact.web":"ContactWeb", "campaign.contact.date":"ContactDate",
		"campaign.contact.fee":"ContactFee", "campaign.author":"ContactAuthor", "campaign.version":"ContactVersion",
		"campaign.description":"ContactDescription", "campaign.restrictions.description":"RestrictionMessage",
		"security.segment1":"CodeSegment1", "security.segment2":"CodeSegment2"}

const CLASSIC_TEXT := preload("res://src/classic_text.gd")

signal document_applied(result: Dictionary)
signal route_requested(tab_index: int)
signal map_open_requested(identity: String)
signal projection_applied(projection: Dictionary)

# Sibling scenario sections are reached through the domain route tabs; a section only links
# to the editors its own fields depend on.
const RELATED_EDITORS := {"OpenRaceEditor": "rules.races", "OpenCasteEditor": "rules.castes", "OpenStartupInfo": "scenario.startup", "OpenRestrictions": "scenario.restrictions"}

@export var stable_route_id := "scenario.startup"
@export var projection_method := "scenario-startup.open"
@export var write_method := "scenario-startup.update"
@export var section_title := "Startup"
@export var route_title := "Startup Info"

var controller := preload("res://src/scenario_section_controller.gd").new()
var applied: Dictionary = {}
var _baseline: Dictionary = {}
var _valid := false
var _busy := false
var _unknown := false
var _binding := false
var _refresh_required := false
var _validation_delay: Timer
# The core's answer for the current draft when it names one field; cleared by any edit.
var _core_problem: Dictionary = {}


func _ready() -> void:
	_validation_delay = Timer.new()
	_validation_delay.one_shot = true
	_validation_delay.wait_time = 0.25
	add_child(_validation_delay)
	_validation_delay.timeout.connect(controller.validate)
	controller.projection_applied.connect(projection_applied.emit)
	for name in RELATED_EDITORS:
		var button := find_child(name, true, false) as Button
		if button != null: button.pressed.connect(route_requested.emit.bind(ProvidenceRouteCatalog.tab_for_route(RELATED_EDITORS[name])))
	for field in editing_nodes():
		if field is LineEdit: field.text_changed.connect(func(_value: String): draft_changed())
		elif field is TextEdit: field.text_changed.connect(draft_changed)
	find_child("ApplySection", true, false).pressed.connect(controller.apply)
	find_child("DiscardSection", true, false).pressed.connect(discard_draft)
	find_child("CopyDraft", true, false).pressed.connect(func(): DisplayServer.clipboard_set(preload("res://src/native_json.gd").stringify(draft_token())))
	find_child("ResolveSection", true, false).pressed.connect(controller.resolve_original_result)
	find_child("GoToProblem", true, false).pressed.connect(_focus_first_problem)
	var disclosure := find_child("EvidenceDisclosure", true, false) as Button
	disclosure.toggled.connect(func(expanded: bool):
		find_child("EvidenceDetails", true, false).visible = expanded
		disclosure.text = ("Hide " if expanded else "Show ") + disclosure.text.substr(5))
	clear_projection()


func configure_operations(operations: ProvidenceEditorOperation, read_bridge: Callable) -> void:
	controller.initialize(self, operations, read_bridge)


func configure_authoring(accept_draft: Callable) -> void:
	controller.configure_authoring(accept_draft)


func refresh_workbench(operation: ProvidenceEditorOperation = null) -> Dictionary:
	return await controller.reload(operation)


func reload(_bridge, _preferred = "", borrowed: ProvidenceEditorOperation = null) -> Dictionary:
	return await controller.reload(borrowed)


func teardown_session() -> void:
	controller.teardown()


func clear_selection() -> void:
	controller.teardown()


func clear_projection() -> void:
	applied.clear()
	var evidence := find_child("SourceEvidence", true, false) as Label
	if evidence != null: evidence.text = ""
	_baseline.clear()
	_valid = false
	_unknown = false
	_refresh_required = false
	_binding = true
	for field in editing_nodes(): field.text = ""
	clear_extra_state()
	_binding = false
	set_interaction(false)
	status("Open a project to edit this section.")
	document_applied.emit({})


func set_projection(result: Dictionary) -> void:
	var scroll := find_child("WorkbenchScroll", true, false) as ScrollContainer
	var position := scroll.scroll_vertical
	_binding = true
	applied = result.duplicate(true)
	render_projection(applied)
	_baseline = draft_token()
	_binding = false
	_valid = false
	_unknown = false
	_refresh_required = false
	set_interaction(false)
	scroll.set_deferred("scroll_vertical", position)
	_core_problem = {}
	_render_field_problems()
	status("No unapplied changes")
	document_applied.emit(applied.duplicate(true))


func acknowledge_saved(revision: int) -> void:
	applied["revision"] = revision
	_baseline = draft_token()


func discard_draft() -> void:
	if can_edit(): set_projection(applied)


func has_unapplied_changes() -> bool:
	return not applied.is_empty() and draft_token() != _baseline


func draft_token() -> Dictionary:
	var result := extra_draft_token()
	for field in editing_nodes(): result[str(field.name)] = field.text
	return result


func draft_changed() -> void:
	if _binding: return
	_valid = false
	_core_problem = {}
	_refresh_actions()
	var problems := _render_field_problems()
	if not problems.is_empty(): status(_problem_summary(problems))
	else: status("Checking draft…" if has_unapplied_changes() else "No unapplied changes")
	_validation_delay.start()


func schedule_validation() -> void:
	_validation_delay.start()


## core is the adapter's validation result when the core answered; local checks pass none.
func accept_validation(valid: bool, error: String, core: Dictionary = {}) -> void:
	_valid = valid
	_core_problem = {}
	if not valid and not core.is_empty():
		var problem := _core_problem_for(core, error)
		if editing_nodes().any(func(field: Control): return str(field.name) == problem.field): _core_problem = problem
		else: error = str(problem.message)
	var problems := _render_field_problems()
	if not problems.is_empty(): status(_problem_summary(problems))
	else: status(("● 1 problem · " + error) if not valid else "● Unapplied changes" if has_unapplied_changes() else "No unapplied changes")
	_refresh_actions()


## Local field rules. Each section declares its whole-number ranges and character budgets;
## a field that breaks one is marked in place and blocks Apply before the core is asked.
func integer_limits() -> Dictionary: return {}
func text_limits() -> Dictionary: return {}
func extra_field_problems() -> Array: return []
## Fields whose text Classic stores; each is checked for characters Classic can't show.
func classic_text_fields() -> Array: return text_limits().keys()


# The adapter names the field (as a canonical field path) and a stable code for core errors it
# recognises; anything else is shown as Classic storage detail without encoding terms.
func _core_problem_for(core: Dictionary, error: String) -> Dictionary:
	var field := str(SOURCE_FIELDS.get(str(core.get("field", "")), ""))
	var caption := field_caption(field) if not field.is_empty() and find_child(field, true, false) != null else ""
	var message: String = {"empty": "%s can't be empty.", "reserved": "%s can't be a Classic file name such as Scenario or Global.",
		"in-use": "%s is already used by another file in this scenario.",
		"unportable": "%s can't use < > : \" / \\ | ? * or end with a space or period.",
		"unstorable": "%s must be " + str(text_limits().get(field, 255)) + " characters or fewer, using characters Classic can show."}.get(str(core.get("code", "")), "")
	if str(core.get("code", "")) == "missing-map": return {"field": field, "message": "Choose a land map that exists in this scenario for the start location."}
	if message.is_empty() or caption.is_empty():
		var detail := error.substr(error.find(": ") + 2) if error.contains(": ") else error
		return {"field": field, "message": "Classic can't store this draft. Details: " + detail.replace("Classic MacRoman", "Classic").replace("MacRoman", "Classic").replace(" bytes", " characters")}
	return {"field": field, "message": message % caption}


func field_problems() -> Array:
	if applied.is_empty(): return []
	var problems: Array = []
	var integers := integer_limits()
	for name in integers:
		var value := text_field(name).text.strip_edges()
		var bounds: Array = integers[name]
		if not value.is_valid_int() or int(value) < bounds[0] or int(value) > bounds[1]:
			problems.append({"field": name, "message": _range_message(name, value, bounds)})
	var texts := text_limits()
	for name in texts:
		var length := str(find_child(name, true, false).text).length()
		if length > int(texts[name]):
			problems.append({"field": name, "message": "%s is too long by %d character%s." % [field_caption(name), length - int(texts[name]), "" if length - int(texts[name]) == 1 else "s"]})
	for name in classic_text_fields():
		var character: String = CLASSIC_TEXT.first_unshowable(str(find_child(name, true, false).text))
		if not character.is_empty():
			problems.append({"field": name, "message": "%s has a character Classic can't show: %s" % [field_caption(name), character]})
	problems.append_array(extra_field_problems())
	# Problems read top to bottom, so Go to first problem reaches the first field on the page.
	# sort_custom is not stable, so ties keep the order the checks found them in.
	var order := editing_nodes().map(func(field: Control): return str(field.name))
	for index in problems.size(): problems[index]["found"] = index
	problems.sort_custom(func(a: Dictionary, b: Dictionary):
		var rank_a := order.find(a.field)
		var rank_b := order.find(b.field)
		return rank_a < rank_b or (rank_a == rank_b and int(a.found) < int(b.found)))
	return problems


# Very large upper bounds are storage limits rather than design choices, so they are named only when exceeded.
func _range_message(name: String, value: String, bounds: Array) -> String:
	if int(bounds[1]) < 32767: return "%s must be a whole number from %d to %d." % [field_caption(name), bounds[0], bounds[1]]
	if value.is_valid_int() and int(value) > int(bounds[1]): return "%s can be at most %s." % [field_caption(name), String.num_int64(bounds[1])]
	return "%s must be a whole number, %d or more." % [field_caption(name), bounds[0]]


## Writes "n / limit characters" under each limited field that has a Count line; red past the limit.
func refresh_counts() -> void:
	var limits := text_limits()
	for name in limits:
		var field := find_child(name, true, false) as Control
		var count := field.get_parent().get_node_or_null("Count") as Label
		if count == null: continue
		var length := str(field.text).length()
		count.text = "%d / %d characters" % [length, int(limits[name])]
		if length > int(limits[name]): count.add_theme_color_override("font_color", get_theme_color("problem", "Workbench"))
		else: count.remove_theme_color_override("font_color")


## The field's visible caption in sentence case, so messages name what the author sees.
func field_caption(name: String) -> String:
	var parent := find_child(name, true, false).get_parent()
	for caption in ["Label", "Caption", "Heading"]:
		var label := parent.get_node_or_null(caption) as Label
		if label != null and not label.text.strip_edges().is_empty():
			return label.text if label.text != label.text.to_upper() else _sentence_case(label.text)
	return name.capitalize()


# "STARTUP X" reads "Startup X": single letters name an axis and stay uppercase.
func _sentence_case(text: String) -> String:
	var words := text.to_lower().split(" ")
	for index in words.size():
		if words[index].length() == 1: words[index] = words[index].to_upper()
	words[0] = words[0].substr(0, 1).to_upper() + words[0].substr(1)
	return " ".join(words)


func _shown_problems() -> Array:
	var problems := field_problems()
	if problems.is_empty() and not _core_problem.is_empty(): problems.append(_core_problem)
	return problems


func _render_field_problems() -> Array:
	refresh_counts()
	var problems := _shown_problems()
	for field: Control in editing_nodes():
		var message := ""
		for problem: Dictionary in problems:
			if problem.field == str(field.name) and message.is_empty(): message = str(problem.message)
		_mark_field(field, message)
	find_child("GoToProblem", true, false).visible = not problems.is_empty()
	return problems


func _mark_field(field: Control, message: String) -> void:
	var line := field.get_parent().get_node_or_null("Problem") as Label
	if line != null:
		line.text = message
		line.visible = not message.is_empty()
	# The focused field keeps the problem border too, so the field being fixed still reads as invalid.
	for state in ["normal", "focus"]:
		field.remove_theme_stylebox_override(state)
		if message.is_empty(): continue
		var box := field.get_theme_stylebox(state).duplicate() as StyleBoxFlat
		if box == null: continue
		box.border_color = get_theme_color("problem", "Workbench")
		box.set_border_width_all(maxi(1, box.border_width_left))
		field.add_theme_stylebox_override(state, box)


func _problem_summary(problems: Array) -> String:
	return "● %d problem%s · %s" % [problems.size(), "" if problems.size() == 1 else "s", str(problems[0].message)]


func _focus_first_problem() -> void:
	var problems := _shown_problems()
	if problems.is_empty(): return
	var control := find_child(str(problems[0].field), true, false) as Control
	find_child("WorkbenchScroll", true, false).ensure_control_visible(control)
	control.grab_focus()


func set_interaction(busy: bool) -> void:
	_busy = busy
	for field in editing_nodes(): field.editable = not busy and not applied.is_empty() and not _unknown and not _refresh_required
	set_extra_interaction(can_edit())
	_refresh_actions()
	if not busy and has_unapplied_changes() and not _valid and not _unknown:
		_validation_delay.start()


func can_edit() -> bool:
	return not _busy and not _unknown and not _refresh_required and not applied.is_empty()


func can_commit() -> bool:
	return _valid and has_unapplied_changes() and not _busy and not _unknown and not _refresh_required


func _refresh_actions() -> void:
	find_child("ApplySection", true, false).disabled = not can_commit()
	find_child("DiscardSection", true, false).disabled = not has_unapplied_changes() or _busy or _unknown or _refresh_required
	find_child("CopyDraft", true, false).visible = _unknown
	find_child("ResolveSection", true, false).visible = _unknown or _refresh_required
	find_child("ResolveSection", true, false).text = "Resolve outcome" if _unknown else "Refresh saved section"
	find_child("ResolveSection", true, false).disabled = _busy


func show_result(response: Dictionary) -> void:
	if response.get("outcomeUnknown", false):
		_unknown = true
		set_interaction(false)
		status("Outcome unknown. Use Resolve outcome to check the original durable result. Your draft is retained; Apply is locked.")
	elif response.has("viewRefreshError"):
		_refresh_required = true
		set_interaction(false)
		status(str(response.viewRefreshError) + " Refresh the saved section before further editing.")
	elif not response.get("ok", false): status(str(response.get("error", "The section could not be saved. Your draft is retained.")))


func status(message: String) -> void:
	find_child("DraftStatus", true, false).text = message


func applied_revision() -> int:
	return int(applied.get("revision", 0))


func owns_apply_action() -> bool: return true
func route_identity() -> String: return stable_route_id
func current_selection() -> String: return stable_route_id if not applied.is_empty() else ""
func workbench_title() -> String: return "  SCENARIO  /  " + route_title.to_upper()
func apply_label() -> String: return "Apply " + section_title
func present_selection() -> void: document_applied.emit(applied.duplicate(true))
func commit_selected() -> void: await controller.apply()
func command_state(command_id: String) -> String:
	return "working" if command_id in [projection_method, write_method] else "not-applicable"
func editing_nodes() -> Array: return []
func extra_draft_token() -> Dictionary: return {}
func clear_extra_state() -> void: pass
func set_extra_interaction(_enabled: bool) -> void: pass
func render_projection(_result: Dictionary) -> void: pass
func draft_params() -> Dictionary: return {}
func complete_projection(_operation: ProvidenceEditorOperation, response: Dictionary) -> Dictionary: return response


func text_field(name: String) -> LineEdit:
	return find_child(name, true, false) as LineEdit


func text_editor(name: String) -> TextEdit:
	return find_child(name, true, false) as TextEdit


func integer_field(name: String, maximum: int) -> Dictionary:
	var value := text_field(name).text.strip_edges()
	if not value.is_valid_int() or int(value) < 0 or int(value) > maximum:
		return {"localError": "%s must be a whole number from 0 to %d." % [field_caption(name), maximum], "field": name}
	return {"value": int(value)}


func unlock_recovery() -> void:
	_unknown = false
	_refresh_required = false
	set_interaction(false)


func restore_draft_token(token: Dictionary) -> void:
	_binding = true
	for field in editing_nodes(): field.text = str(token.get(str(field.name), field.text))
	restore_extra_draft(token)
	_binding = false
	draft_changed()


func restore_extra_draft(_token: Dictionary) -> void: pass


func read_navigation_state() -> Dictionary:
	var focus := get_viewport().gui_get_focus_owner()
	return {"scroll": find_child("WorkbenchScroll", true, false).scroll_vertical,
		"focus": str(get_path_to(focus)) if focus != null and is_ancestor_of(focus) else ""}


func restore_navigation_state(state: Dictionary) -> bool:
	find_child("WorkbenchScroll", true, false).set_deferred("scroll_vertical", int(state.get("scroll", 0)))
	var focus := get_node_or_null(str(state.get("focus", ""))) as Control
	if focus != null and focus.is_visible_in_tree(): focus.call_deferred("grab_focus")
	return true


func focus_source(_identity: String, _slot: int, field: String) -> bool:
	var control := find_child(str(SOURCE_FIELDS.get(field, "")), true, false) as Control if SOURCE_FIELDS.has(field) else null
	if control == null: return false
	find_child("WorkbenchScroll", true, false).ensure_control_visible(control)
	control.grab_focus()
	return control.has_focus()

func supports_source_field(field: String) -> bool:
	return SOURCE_FIELDS.has(field)
