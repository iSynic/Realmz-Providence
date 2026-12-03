class_name ProvidenceComplexPhysicalActions
extends RefCounted
## The eight physical action labels of a Complex Encounter. Success needs exactly
## the checked actions. Rows after the last labelled or checked action stay hidden
## behind one add row; hidden rows keep their stored (empty) values.
## Each row is {row, required, text, count, stored}; `stored` is the exact
## stored label; its field-width padding is neither shown nor counted, and it is
## written back unchanged unless the author edits the label.

signal changed

const LIMIT := 39

var rows: Array = []
var _add: Button
var _shown := 0


func _init(parent: VBoxContainer, add: Button) -> void:
	_add = add
	for slot in 8:
		var row := HBoxContainer.new()
		var required := CheckBox.new()
		var field := LineEdit.new()
		var count := Label.new()
		required.text = str(slot + 1)
		required.tooltip_text = "Success requires exactly the checked physical actions."
		field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		field.placeholder_text = "Physical action label"
		ProvidenceEncounterChrome.bordered(field)
		count.custom_minimum_size.x = 42
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		for control in [required, field, count]: row.add_child(control)
		parent.add_child(row)
		rows.append({"row": row, "required": required, "text": field, "count": count, "stored": ""})
		field.text_changed.connect(func(_text): _update_count(slot); changed.emit())
		required.toggled.connect(func(_value): changed.emit())
	_add.pressed.connect(func(): _shown = mini(_shown + 1, rows.size()); _layout(); (rows[_shown - 1].text as LineEdit).grab_focus())


func populate(texts: Array, groups: Array) -> void:
	_shown = 0
	for slot in rows.size():
		var row := rows[slot] as Dictionary
		row.stored = str(texts[slot]) if slot < texts.size() else ""
		(row.text as LineEdit).text = ProvidenceEncounterChrome.visible_text(row.stored)
		(row.required as CheckBox).button_pressed = slot < groups.size() and int(groups[slot]) != 0
		_update_count(slot)
		if not (row.text as LineEdit).text.is_empty() or (row.required as CheckBox).button_pressed: _shown = slot + 1
	_layout()


func texts() -> Array: return rows.map(func(row): return ProvidenceEncounterChrome.stored_text(row.stored, (row.text as LineEdit).text))
func groups() -> Array: return rows.map(func(row): return 1 if (row.required as CheckBox).button_pressed else 0)


func _update_count(slot: int) -> void:
	var row := rows[slot] as Dictionary
	var count := (row.text as LineEdit).text.length()
	(row.count as Label).text = "%d/%d" % [count, LIMIT]
	(row.count as Label).add_theme_color_override("font_color", ProvidenceEncounterChrome.PROBLEM if count > LIMIT else Color("8fa5b9"))


func _layout() -> void:
	var used := 0
	for slot in rows.size():
		((rows[slot] as Dictionary).row as Control).visible = slot < _shown
		if not ((rows[slot] as Dictionary).text as LineEdit).text.is_empty(): used += 1
	_add.visible = _shown < rows.size()
	_add.text = "+ Add physical action  (%d of %d used)" % [used, rows.size()]
