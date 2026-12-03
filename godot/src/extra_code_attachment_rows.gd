extends RefCounted

# Opcode 92 Extra Code rows attached to an Extra Action Point: a primary Data
# EDCD row and its required companion, each editable and applied on its own.


static func render(panel: VBoxContainer, attachments: Array, apply: Callable) -> void:
	for child in panel.get_children():
		child.queue_free()
	var heading := Label.new()
	heading.text = "OPCODE 92 ATTACHMENTS  ·  DATA EDCD PRIMARY + REQUIRED ROW + 1"
	heading.add_theme_color_override("font_color", Color("d6b875"))
	panel.add_child(heading)
	if attachments.is_empty():
		var empty := Label.new()
		empty.text = "No opcode 92 slot in this record."
		empty.add_theme_color_override("font_color", Color("8fa0ad"))
		panel.add_child(empty)
		return
	for value in attachments:
		var attachment := value as Dictionary
		var group := VBoxContainer.new()
		group.name = "Opcode92Slot%d" % int(attachment.get("slot", 0))
		var label := Label.new()
		label.text = "Slot %d · random-region shape mutation" % int(attachment.get("slot", 0))
		group.add_child(label)
		group.add_child(_row_editor("Primary", attachment.get("primary", {}) as Dictionary, apply))
		group.add_child(_row_editor("Companion", attachment.get("secondary", {}) as Dictionary, apply))
		panel.add_child(group)


static func _row_editor(label_text: String, row: Dictionary, apply: Callable) -> Control:
	var line := HBoxContainer.new()
	var label := Label.new()
	label.text = "%s row" % label_text
	label.custom_minimum_size.x = 112
	line.add_child(label)
	if row.is_empty():
		var missing := Label.new()
		missing.text = "Missing — required for opcode 92"
		missing.add_theme_color_override("font_color", Color("f09a82"))
		line.add_child(missing)
		return line
	var fields: Array[SpinBox] = []
	for value in row.get("values", []) as Array:
		var field := SpinBox.new()
		field.min_value = -32768
		field.max_value = 32767
		field.value = int(value)
		field.custom_minimum_size.x = 92
		fields.append(field)
		line.add_child(field)
	var save := Button.new()
	save.text = "Apply EDCD %d" % int(row.get("nativeId", 0))
	save.pressed.connect(func() -> void:
		var values: Array = []
		for field in fields:
			values.append(int(field.value))
		apply.call({"nativeId": int(row.get("nativeId", 0)), "values": values})
	)
	line.add_child(save)
	return line
