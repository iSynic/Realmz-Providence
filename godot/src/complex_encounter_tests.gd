class_name ProvidenceComplexEncounterTests
extends RefCounted
## One ordered test list of a Complex Encounter: ten spell tests or five item
## tests. Classic checks them in order, and a used first test enables Cast Spell
## or Use Item. Rows after the last used test stay hidden behind one add row,
## so unused slots take no space; their stored values are not changed.
## Each row is {row, mode, choose, result, value, missing}; `value` is the stored
## id and `missing` marks a specific id the project has no record for.

signal changed
signal pick_requested(kind: String, slot: int)
## Asks the host for the name of a specific spell or item this list tests.
signal label_requested(kind: String, id: int)
## A name or missing mark changed; the footer recounts warnings.
signal changed_labels

const FIELD := {"magic": "spellIds", "item": "itemIds"}
const NOUN := {"magic": "spell", "item": "item"}
const ANY := {"magic": 1100, "item": 9999}

var kind := ""
var rows: Array = []
var _add: Button
var _shown := 0


func _init(parent: VBoxContainer, add: Button, test_kind: String, count: int, result_picker: Callable) -> void:
	kind = test_kind
	_add = add
	for slot in count: _build_row(parent, slot, result_picker)
	_add.pressed.connect(func(): _shown = mini(_shown + 1, rows.size()); _layout())


func populate(ids: Array, results: Array, references: Array, result_picker: Callable) -> void:
	_shown = 0
	for slot in rows.size():
		var row := rows[slot] as Dictionary
		row.value = int(ids[slot]) if slot < ids.size() else 0
		_fill_modes(row.mode as OptionButton, int(row.value))
		_present_choice(row, _missing(references, slot))
		result_picker.call(row.result, int(results[slot]) if slot < results.size() else 0)
		if int(row.value) != 0: _shown = slot + 1
	_layout()
	var asked := {}
	for row in rows:
		var id := int(row.value)
		if _is_specific(id) and not asked.has(id) and not _missing(references, rows.find(row)): asked[id] = true; label_requested.emit(kind, id)


## Names every row testing `id`; an empty label means the project has no such
## record. Answers for an id no row still tests are dropped.
func set_label(id: int, label: String) -> void:
	for row in rows:
		if int(row.value) != id or not _is_specific(id): continue
		var choose := row.choose as Button
		row.missing = label.is_empty()
		choose.text = ("%d · %s  ↗" % [id, label]) if not row.missing else _missing_text(id)
		if row.missing: choose.add_theme_color_override("font_color", ProvidenceEncounterChrome.MISSING)
		elif label.begins_with("Unnamed"): choose.add_theme_color_override("font_color", ProvidenceEncounterChrome.MUTED)
		else: choose.remove_theme_color_override("font_color")
	changed_labels.emit()


## The choose button of the first row testing a missing record, or null.
func first_missing() -> Control:
	for row in rows: if row.missing and int(row.value) != 0: return row.choose
	return null


func set_choice(slot: int, id: int, label: String) -> void:
	var row := rows[slot] as Dictionary
	row.value = id
	_fill_modes(row.mode as OptionButton, id)
	((row.choose as Button).get_parent() as Control).visible = true
	row.missing = false
	(row.choose as Button).text = "%d · %s  ↗" % [id, label]
	(row.choose as Button).remove_theme_color_override("font_color")


## Shows the row a navigation target such as `spellIds[3]` names.
func reveal_for_field(field: String) -> void:
	var prefix := FIELD[kind] as String
	if not field.begins_with(prefix) and not field.begins_with(prefix.replace("Ids", "Results")): return
	_shown = maxi(_shown, int(field.get_slice("[", 1).get_slice("]", 0)) + 1)
	_layout()


func used() -> int:
	return rows.filter(func(row): return int(row.value) != 0).size()


func _build_row(parent: VBoxContainer, slot: int, result_picker: Callable) -> void:
	var row := VBoxContainer.new()
	var line := HBoxContainer.new()
	var pick := HBoxContainer.new()
	var index := Label.new()
	var mode := OptionButton.new()
	var choose := Button.new()
	var result := OptionButton.new()
	index.text = str(slot + 1); index.custom_minimum_size.x = 18
	mode.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mode.fit_to_longest_item = false
	mode.custom_minimum_size.x = 120
	choose.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choose.custom_minimum_size.x = 80
	choose.alignment = HORIZONTAL_ALIGNMENT_LEFT
	choose.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	choose.tooltip_text = "Choose a different %s" % NOUN[kind]
	result.custom_minimum_size.x = 92
	result_picker.call(result, 0)
	var indent := Control.new()
	indent.custom_minimum_size.x = 22
	row.add_theme_constant_override("separation", 2)
	for control in [index, mode, result]: line.add_child(control)
	for control in [indent, choose]: pick.add_child(control)
	row.add_child(line); row.add_child(pick)
	parent.add_child(row)
	rows.append({"row": row, "mode": mode, "choose": choose, "result": result, "value": 0, "missing": false})
	choose.pressed.connect(func(): pick_requested.emit(kind, slot))
	mode.item_selected.connect(_mode_changed.bind(slot))
	result.item_selected.connect(func(_i): changed.emit())


func _fill_modes(mode: OptionButton, value: int) -> void:
	mode.clear()
	var choices := [[0, "Not tested"], [ANY[kind], "Enable %s only" % ("Cast Spell" if kind == "magic" else "Use Item")]]
	if kind == "magic":
		for klass in range(1, 7): choices.append([klass, "Spell class %d" % klass])
	choices.append([-1, "Specific %s…" % NOUN[kind]])
	var selected := choices.size() - 1
	for index in choices.size():
		mode.add_item(str(choices[index][1])); mode.set_item_metadata(index, int(choices[index][0]))
		if int(choices[index][0]) == value: selected = index
	mode.select(selected)


## Classic compares the stored id literally (no sentinel), so a test naming
## a record the project lacks can never match: "Missing spell (9999)".
func _missing_text(id: int) -> String:
	return "Missing %s (%d)" % [NOUN[kind], id]


func _present_choice(row: Dictionary, missing: bool) -> void:
	var value := int(row.value)
	var choose := row.choose as Button
	(choose.get_parent() as Control).visible = _is_specific(value)
	row.missing = missing
	choose.text = _missing_text(value) if missing else "%s %d" % [NOUN[kind].capitalize(), value]
	if missing: choose.add_theme_color_override("font_color", ProvidenceEncounterChrome.MISSING)
	else: choose.remove_theme_color_override("font_color")


func _mode_changed(index: int, slot: int) -> void:
	var row := rows[slot] as Dictionary
	var value := int((row.mode as OptionButton).get_item_metadata(index))
	if value == -1: pick_requested.emit(kind, slot); return
	row.value = value
	_present_choice(row, false)
	changed.emit()


func _missing(references: Array, slot: int) -> bool:
	var field := "%s[%d]" % [FIELD[kind], slot]
	for reference in references:
		if str((reference as Dictionary).get("field", "")) == field: return str((reference as Dictionary).get("resolution", "")) == "missing"
	return false


func _is_specific(value: int) -> bool:
	return value != 0 and value != ANY[kind] and not (kind == "magic" and value >= 1 and value <= 6)


func _layout() -> void:
	for slot in rows.size(): ((rows[slot] as Dictionary).row as Control).visible = slot < _shown
	_add.visible = _shown < rows.size()
	_add.text = "+ Add %s test  (%d of %d used)" % [NOUN[kind], used(), rows.size()]
