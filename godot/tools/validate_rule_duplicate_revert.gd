extends SceneTree

# Duplicate on Races and Castes lists the copy as one new row, never as the
# empty slot it fills. Revert rebinds the source record: the copy's issues clear
# and the source's uses, references and row return. The copy's row stays in view
# when the Rules-shown notice shrinks a compact list.


func _initialize() -> void: _run.call_deferred()


func _run() -> void:
	for kind in ["race", "caste"]:
		var view: Control = load("res://src/%s_editor.tscn" % kind).instantiate()
		var frame := Control.new()
		frame.size = Vector2(1600, 640)
		root.add_child(frame)
		frame.add_child(view)
		view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		await process_frame
		var limits: Array = []
		for index in 12: limits.append(5 if index % 2 == 0 else 25)
		var source_id := "classic.%s.1" % kind
		var slot_id := "classic.%s.20" % kind
		view.bind_document({"authorId": 0, "ownership": "stock", "revision": 3, "usedByCount": 31,
			"usedBy": [{"source": "ap:1", "field": kind, "sourceLabel": "AP 1", "fieldLabel": kind}],
			"references": [{"targetId": "classic.item.1", "field": "item", "targetLabel": "Item 1", "fieldLabel": "item"}],
			"draft": {"edit": {"definition": {"id": source_id, "name": "Human", "attributeLimits": limits}}, "expectedFamilyHash": "h"}})
		var rows: Array = [{"identity": source_id, "authorId": 0, "ownership": "stock", "name": "Human"}]
		for number in range(1, 19): rows.append({"identity": "classic.%s.%d" % [kind, number + 1], "authorId": number, "ownership": "stock", "name": "Stock %d" % number})
		rows.append({"identity": slot_id, "authorId": 19, "ownership": "vacant", "name": ""})
		view.show_catalog({"total": rows.size(), "items": rows})
		var references_before := _references_text(view)
		assert(references_before == "References · 31", references_before)

		view.begin_allocation({"edit": {"definition": {"id": slot_id, "name": "Human", "attributeLimits": limits.duplicate()}},
			"expectedFamilyHash": "h", "allocation": true, "copySource": source_id}, 3, 19)
		for _f in 4: await process_frame
		assert(view.get_node("%RecordStatus").text == "20 %ss · 19 stock · 1 new" % kind, view.get_node("%RecordStatus").text)
		var list: ItemList = view.get_node("%RecordList")
		assert(list.get_item_text(list.get_selected_items()[0]) == "19 · Human (copy) · new")
		assert(view.get_node("%RuleSources").get_node("%SourceNotice").visible)
		assert(list.get_v_scroll_bar().max_value > list.size.y, "the compact list scrolls")
		assert(_selected_row_visible(list), "the copy's row stays in view below the notice")
		view.show_validation({"valid": false, "fieldIssues": [{"field": ["definition", "attributeLimits", 2], "message": "Pair 2: minimum is above maximum."}]})
		assert(view.get_node("%IssueCount").visible)

		view.discard_draft()
		await process_frame
		assert(not view.get_node("%IssueCount").visible, "Revert clears the copy's issues")
		assert(not view.get_node("%FirstIssue").visible)
		assert(_references_text(view) == references_before, _references_text(view))
		assert(view.current_selection() == source_id and not view.has_unapplied_changes())
		assert(list.get_item_text(list.get_selected_items()[0]) == "00 · Human")
		frame.free()
	print("PROVIDENCE_RULE_DUPLICATE_REVERT_OK races castes")
	quit()


static func _selected_row_visible(list: ItemList) -> bool:
	var rect := list.get_item_rect(list.get_selected_items()[0])
	var top := rect.position.y - list.get_v_scroll_bar().value
	return top >= 0.0 and top + rect.size.y <= list.size.y


static func _references_text(view: Control) -> String:
	for button in view.get_node("%SectionTabs").get_children():
		if button.get_meta("section", "") == "References": return button.text
	return ""
