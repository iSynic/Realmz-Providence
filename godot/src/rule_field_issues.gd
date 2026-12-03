extends RefCounted

# Presents draft validation where the author fixes it: the field gets a warm
# border and one line beneath its row, and the footer counts the issues and
# focuses the first. Fields keep their marks while their page is hidden;
# `reveal` shows that page before focus. Issues the caller cannot place on a
# field are returned so the workbench can keep showing them in its notice.

const NOTE := &"rule_field_issue"

var _marked: Array[Control] = []
var _notes: Array[Label] = []
var _first: Control
var _reveal := Callable()


func show(issues: Dictionary, control_for: Callable, count_label: Control, first_button: Button, reveal := Callable()) -> Array:
	clear(count_label, first_button)
	_reveal = reveal
	var unplaced: Array = []
	for field in issues:
		var control: Control = control_for.call(field)
		if control == null:
			unplaced.append_array(issues[field])
			continue
		_mark(control, " ".join(issues[field]))
	var total := 0
	for field in issues: total += (issues[field] as Array).size()
	count_label.set("text", "%d issue%s" % [total, "" if total == 1 else "s"])
	count_label.visible = total > 0
	first_button.visible = _first != null
	return unplaced


func focus_first() -> void:
	if not is_instance_valid(_first): return
	if _reveal.is_valid(): _reveal.call(_first)
	var target: Control = _first.get_line_edit() if _first is SpinBox else _first
	var scroll := _first.get_parent()
	while scroll != null and not scroll is ScrollContainer: scroll = scroll.get_parent()
	if scroll != null: (scroll as ScrollContainer).ensure_control_visible(_first)
	target.grab_focus()


func clear(count_label: Control, first_button: Button) -> void:
	for control in _marked:
		if is_instance_valid(control): _target(control).theme_type_variation = &""
	for note in _notes:
		if is_instance_valid(note): note.queue_free()
	_marked.clear(); _notes.clear(); _first = null
	count_label.visible = false
	first_button.visible = false


# The other half of a pair takes the border only; its partner carries the note.
func mark_border(control: Control) -> void:
	_target(control).theme_type_variation = &"RuleInvalid"
	_marked.append(control)


func _mark(control: Control, message: String) -> void:
	_target(control).theme_type_variation = &"RuleInvalid"
	_marked.append(control)
	if _first == null: _first = control
	# A field row (label plus value) receives the note beneath the whole row; a
	# grid cell's note follows the grid so the columns stay aligned.
	var row: Control = control.get_parent() if control.get_parent() is HBoxContainer else control
	while row.get_parent() is GridContainer or row.get_parent() is FlowContainer: row = row.get_parent()
	var note := Label.new()
	note.theme_type_variation = &"RuleFieldError"
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.text = message
	note.set_meta(NOTE, true)
	row.add_sibling(note)
	_notes.append(note)


static func _target(control: Control) -> Control:
	return control.get_line_edit() if control is SpinBox else control


# Groups a core check result by draft field path. `fieldIssues` carry the path of
# the value to fix; any message in `issues` that no field owns is keyed by "".
static func group(result: Dictionary) -> Dictionary:
	var grouped := {}
	var keyed: Array = []
	for issue in result.get("fieldIssues", []):
		# JSON numbers arrive as floats; indexes compare against int metadata paths.
		var field: Array = issue.get("field", []).map(func(step): return int(step) if step is float else step)
		if not grouped.has(field): grouped[field] = []
		grouped[field].append(str(issue.get("message", "")))
		keyed.append(str(issue.get("message", "")))
	for message in result.get("issues", []):
		if str(message) in keyed: continue
		if not grouped.has(""): grouped[""] = []
		grouped[""].append(str(message))
	return grouped
