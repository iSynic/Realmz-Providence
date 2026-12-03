extends VBoxContainer

## The records a publish check refuses, one 30 px row each, with the action that
## opens the record beside its sentence. Rows without a source reference keep
## only their sentence.

signal record_requested(reference: Dictionary)

## Rows sit at the start of the column, or centred under a centred message.
@export var centered := false
## Issues shows each refused record as a full-width findings row the author
## opens by clicking it, like the rest of its list.
@export var rows_as_findings := false


func present(rows: Array) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	for value: Variant in rows:
		add_child(_row(value as Dictionary))
	visible = not rows.is_empty()


func count() -> int:
	return get_child_count()


func _row(blocker: Dictionary) -> Control:
	if rows_as_findings: return _finding_row(blocker)
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 30
	row.add_theme_constant_override("separation", 12)
	if centered: row.add_child(_spacer())
	var label := Label.new()
	label.text = str(blocker.get("text", ""))
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.clip_text = true
	label.tooltip_text = label.text
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	if not str(blocker.get("source", "")).is_empty():
		var open := Button.new()
		open.name = "OpenRecord"
		open.text = "Open record"
		open.custom_minimum_size.y = 30
		open.pressed.connect(record_requested.emit.bind({"source": blocker.source, "field": blocker.get("field", "")}))
		row.add_child(open)
	row.add_child(_spacer())
	row.resized.connect(_share_room.bind(row, label))
	return row


func _spacer() -> Control:
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return spacer


# Nothing in the row holds a minimum width, so the window can always shrink it. The
# sentence and the spacers split the row's width by stretch ratio: the sentence takes
# its natural width when it fits, so Open record follows it, and trims when it does not.
func _share_room(row: HBoxContainer, sentence: Label) -> void:
	var room := row.size.x
	var spacers: Array = []
	for child: Control in row.get_children():
		if child.size_flags_horizontal & Control.SIZE_EXPAND and child != sentence: spacers.append(child)
		elif child != sentence: room -= child.get_combined_minimum_size().x
	room -= row.get_theme_constant("separation") * (row.get_child_count() - 1)
	var natural := _natural_width(sentence)
	sentence.size_flags_stretch_ratio = maxf(1.0, minf(natural, room))
	for spacer: Control in spacers: spacer.size_flags_stretch_ratio = maxf(0.001, (room - natural) / spacers.size())


func _natural_width(label: Label) -> float:
	return label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x + 2.0


func _finding_row(blocker: Dictionary) -> Button:
	var row := Button.new()
	row.name = "OpenRecord"
	row.theme_type_variation = &"IssuesRow"
	row.custom_minimum_size.y = 36
	# Severity and message read like an Issues finding: the severity in the problem colour.
	var line := HBoxContainer.new()
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 8
	line.offset_right = -8
	line.add_theme_constant_override("separation", 12)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(line)
	var source := str(blocker.get("source", ""))
	var sentence: Label
	for part in [["Error", true], [str(blocker.get("text", "")), false]]:
		var label := Label.new()
		label.text = part[0]
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.size_flags_horizontal = Control.SIZE_FILL
		if part[1]: row.ready.connect(func(): label.add_theme_color_override("font_color", row.get_theme_color("problem", "Issues")))
		else: sentence = label
		line.add_child(label)
	# The sentence trims to the room left beside Open record, so the action stays inline.
	sentence.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sentence.clip_text = true
	line.resized.connect(_fit_sentence.bind(line, sentence))
	# Open record follows the sentence, as on Readiness; the whole row opens the record too.
	if not source.is_empty():
		var action := Button.new()
		action.text = "Open record"
		action.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		action.custom_minimum_size.y = 28
		action.pressed.connect(record_requested.emit.bind({"source": source, "field": blocker.get("field", "")}))
		line.add_child(action)
	row.tooltip_text = sentence.text + "\n\nOpen the record that blocks publishing."
	row.disabled = source.is_empty()
	row.pressed.connect(record_requested.emit.bind({"source": source, "field": blocker.get("field", "")}))
	return row


func _fit_sentence(line: HBoxContainer, sentence: Label) -> void:
	var others := 0.0
	for child: Control in line.get_children():
		if child != sentence: others += child.get_combined_minimum_size().x
	var separation := line.get_theme_constant("separation") * (line.get_child_count() - 1)
	var width := clampf(_natural_width(sentence), 0.0, maxf(0.0, line.size.x - others - separation))
	if not is_equal_approx(sentence.custom_minimum_size.x, width): sentence.custom_minimum_size.x = width
