extends RefCounted

# The hidden Classic eight-slot tree that Action Point editors keep for slot
# focus, retargeting and byte-range evidence.


static func configure(tree: Tree) -> void:
	for column in range(4): tree.set_column_title(column, ["Slot", "Action", "Target", "State"][column])
	tree.set_column_custom_minimum_width(0, 38)
	tree.set_column_custom_minimum_width(1, 104)
	tree.set_column_expand(2, true)
	tree.set_column_custom_minimum_width(3, 66)


static func normalized_opcode(raw_opcode: int) -> int:
	return -raw_opcode if raw_opcode < 0 and raw_opcode not in [-14, -23] else raw_opcode


# One row per Classic slot; unresolved typed targets are marked in red.
static func render(tree: Tree, root: TreeItem, actions: Array, references: Array, absolute_record: int) -> void:
	var labels = preload("res://src/action_point_legacy_labels.gd")
	for slot in range(8):
		var action := _find(actions, "slot", slot)
		var raw_opcode := int(action.get("rawOpcode", 0))
		var opcode := normalized_opcode(raw_opcode)
		var target := int(action.get("targetNativeId", 0))
		var reference := _find(references, "field", "actions[%d].target" % slot)
		var state := str(reference.get("resolution", "not typed"))
		var target_kind := str(reference.get("targetKind", labels.target_kind(opcode))).replace("-", " ").capitalize()
		var item := tree.create_item(root)
		item.set_text(0, "%02d" % slot)
		item.set_text(1, "—" if action.is_empty() else "%d · %s" % [raw_opcode, labels.opcode_label(opcode)])
		item.set_text(2, "—" if action.is_empty() else "%s %d" % [target_kind, target])
		item.set_text(3, "%s · %d…%d" % ["Unused" if action.is_empty() else state.capitalize(),
			absolute_record * 40 + 24 + slot * 2, absolute_record * 40 + 25 + slot * 2])
		item.set_metadata(0, {"slot": slot, "rawOpcode": raw_opcode, "target": target})
		if state != "resolved" and state != "not typed" and not action.is_empty():
			item.set_custom_color(2, Color("ff9cad"))
			item.set_custom_color(3, Color("ff9cad"))


# Slots are numbers, and the adapter sends numbers as floats, so a slot
# compares as an int; a field path compares as text.
static func _find(rows: Array, key: String, value: Variant) -> Dictionary:
	for row in rows:
		if not row is Dictionary: continue
		var found: Variant = (row as Dictionary).get(key)
		if value is int and (found is int or found is float) and int(found) == value: return row
		if value is String and str(found) == value: return row
	return {}
