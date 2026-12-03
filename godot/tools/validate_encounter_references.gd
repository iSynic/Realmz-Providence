extends SceneTree
## Rogue and Timed reference behavior that needs no adapter: Classic's opposite
## wait polarity for messages and sounds, stable Wait slots, Rogue list rows, and
## Timed's New Extra Action Point while busy and after creation.

var _created := 0


func _initialize() -> void: call_deferred("_run")


func _run() -> void:
	await _check_wait_polarity()
	await _check_rogue_rows()
	await _check_timed_new_extra_action_point()
	print("PROVIDENCE_ENCOUNTER_REFERENCES_OK waits=classic-polarity slots=stable rogue-rows=callers new-eap=linked-dirty busy=explained")
	quit(0)


func _check_wait_polarity() -> void:
	var message := _field("message")
	var sound := _field("sound")
	await process_frame
	message.set_value(25); sound.set_value(-7)
	assert(message.waits() and sound.waits())
	message.set_value(-25); sound.set_value(7)
	assert(not message.waits() and not sound.waits())
	var requested: Array = []
	message.value_requested.connect(func(_field, next): requested.append(next))
	sound.value_requested.connect(func(_field, next): requested.append(next))
	(message.get_node("Behavior") as Button).toggled.emit(true)
	(sound.get_node("Behavior") as Button).toggled.emit(true)
	assert(requested == [25, -7])
	message.set_value(0)
	var wait := message.get_node("Behavior") as Button
	assert(wait.visible and wait.disabled and not wait.button_pressed, "an empty reference keeps an unchecked Wait slot so columns do not shift")
	message.queue_free(); sound.queue_free()
	var door := _field("extra-action-point")
	await process_frame
	door.set_value(5)
	var choose := door.get_node("Choose") as Button
	assert(choose.text == "EAP 5 · missing", choose.text)
	# Timed's row is labelled Extra Action Point, so its field gives just the number.
	door.row_names_kind = true
	door.set_value(5)
	assert(choose.text == "5 · missing" and choose.clip_text and door.missing_text() == "Extra Action Point 5 is missing", choose.text)
	door.queue_free()


func _check_rogue_rows() -> void:
	var editor = load("res://src/rogue_encounter_editor.tscn").instantiate()
	root.add_child(editor)
	await process_frame
	editor.set_summaries({"items": [
		{"identity": "rogue-encounter:4", "nativeId": 4, "trapSet": true, "returnedResults": [1, 4], "callers": [3, 12], "callerTotal": 2},
		{"identity": "rogue-encounter:5", "nativeId": 5, "trapSet": false, "returnedResults": [], "callers": [], "callerTotal": 0}]}, 3)
	var list := editor.get_node("%EncounterCollection") as ItemList
	assert(list.get_item_text(0) == "4 · Complex 3, 12 · trapped · returns Results 1, 4")
	assert(list.get_item_text(1) == "5 · no caller · no results set")
	assert(list.get_item_tooltip(0) == list.get_item_text(0) and list.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS)
	assert(editor.find_child("CompileEncounterSlice", true, false) == null)
	editor.queue_free()


func _check_timed_new_extra_action_point() -> void:
	var editor = load("res://src/timed_encounter_editor.tscn").instantiate()
	root.add_child(editor)
	await process_frame
	editor.extra_action_point_create_requested.connect(func(): _created += 1)
	editor.set_document({"revision": 3, "encounter": _timed()})
	var button := editor.get_node("%NewExtraAP") as Button
	var hint := editor.get_node("%NewExtraAPHint") as Label
	assert(editor.find_child("CompileEncounterSlice", true, false) == null)
	assert(not button.disabled and not hint.visible)
	button.pressed.emit()
	assert(_created == 1)
	editor.set_busy(true, "Create Extra Action Point")
	assert(button.disabled and hint.visible and hint.text.begins_with("Wait for the current operation"))
	editor.set_busy(false, "")
	var discarded: Array = []
	editor.extra_action_point_discard_requested.connect(func(id, revision): discarded.append([id, revision]))
	editor.adopt_extra_action_point(16, 4)
	editor.adopt_extra_action_point(17, 5)
	assert(discarded == [[16, 4]], "a second + New gives back the point the first created")
	assert(int(editor.draft.door) == 17 and editor.has_unapplied_changes())
	assert(hint.visible and hint.text.contains("Extra Action Point 17"))
	editor.discard_draft()
	assert(int(editor.draft.door) == 2 and not hint.visible and discarded == [[16, 4], [17, 5]])
	editor.report_reverted_extra_action_point(17, false, "edited")
	assert(hint.text == "Extra Action Point 17 stays in Scripts because it changed after it was created.")
	editor.report_reverted_extra_action_point(17, false, "has-steps")
	assert(hint.visible and hint.text == "Extra Action Point 17 stays in Scripts because it now has steps.")
	editor.report_reverted_extra_action_point(17, true, "")
	assert(hint.text == "Removed Extra Action Point 17; it was still empty.")
	editor.change("percent", 5)
	assert(not hint.visible, "the next edit clears the note about a reverted point")
	editor.discard_draft()
	assert(discarded.size() == 2, "Revert removes only an Extra Action Point this draft created")
	var summary := editor.get_node("%ScheduleSummary") as Label
	assert(summary.text.begins_with("Dormant · 50% chance"), summary.text)
	editor.set_summaries({"items": [{"identity": "timed-encounter:0", "nativeId": 0, "day": 0, "percent": 0, "door": 0},
		{"identity": "timed-encounter:1", "nativeId": 1, "day": -1, "percent": 0, "door": 313},
		{"identity": "timed-encounter:2", "nativeId": 2, "day": -1, "percent": 0, "door": 0}]}, 3)
	var rows := editor.get_node("%EncounterCollection") as ItemList
	assert(rows.get_item_text(0) == "0 · unused" and rows.get_item_text(1) == "1 · EAP 313 · dormant · 0%" and rows.get_item_text(2) == "2 · unused", rows.get_item_text(1))
	assert(editor.find_child("ChooseMap", true, false) == null, "the Map row has one control")
	await process_frame
	assert((editor.get_node("%Day") as SpinBox).get_line_edit().text == "Dormant")
	editor.queue_free()


func _field(kind: String) -> ProvidenceEncounterReferenceField:
	var field := load("res://src/encounter_reference_field.tscn").instantiate() as ProvidenceEncounterReferenceField
	field.target_kind = kind
	root.add_child(field)
	return field


func _timed() -> Dictionary:
	return {"identity": "timed-encounter:1", "nativeId": 1, "day": -1, "increment": 0, "percent": 50,
		"door": 2, "requiredItem": 0, "requiredQuest": -1, "locationKind": "any", "requiredLevel": -1,
		"requiredRandomRect": -1, "requiredX": -1, "requiredY": -1}
