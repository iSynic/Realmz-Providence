extends SceneTree

var _operations: ProvidenceEditorOperation


# The rule catalog is the only source of populated/empty slot state; this stand-in fails it.
class FailedCatalog extends ProvidenceEditorOperation:
	func request(method: String, _params: Dictionary = {}) -> Dictionary:
		if method == "rule.catalog": return {"ok": false, "error": "Catalog unavailable."}
		var unnamed := [{"identity": "classic.race.22", "classicId": 22, "authorId": 21, "name": "", "displayName": "Custom Race 21"}]
		return {"ok": true, "result": {"items": unnamed if method == "race-rule.list" else []}}


func _initialize() -> void: call_deferred("_run")


func _run() -> void:
	_operations = ProvidenceEditorOperation.new()
	root.add_child(_operations)
	for section in ["startup", "restrictions", "contact", "security_evidence"]:
		var scene := load("res://src/scenario_%s_editor.tscn" % section) if section != "security_evidence" else load("res://src/scenario_security_evidence.tscn")
		assert(scene != null, section)
		var view: Control = scene.instantiate()
		root.add_child(view)
		view.size = Vector2(1400, 780)
		view.configure_operations(_operations, func(): return null)
		await process_frame
		assert(view.current_selection().is_empty(), section + " fresh state")
		assert(view.find_child("ApplySection", true, false).disabled)
		assert(view.get_combined_minimum_size().x <= 1280, section + " compact minimum width")
		view.set_projection(_projection(section))
		assert(not view.has_unapplied_changes(), section + " clean baseline")
		assert(not view.find_child("ApplySection", true, false).visible or view.find_child("ApplySection", true, false).disabled)
		if section == "restrictions":
			var matrix: GridContainer = view.find_child("RaceChecklist", true, false)
			assert(matrix.get_child_count() == 4 and matrix.get_child(3).button_pressed)
			assert(matrix.get_child(1).text == "Custom Race 20" and matrix.get_child(1).get_meta("identity") == "classic.race.21")
			# A populated unnamed slot always shows; only a slot the catalog reports empty folds away.
			assert(matrix.get_child(1).visible and not matrix.get_child(2).visible)
			var unused: Button = view.find_child("RaceUnusedSlots", true, false)
			assert(unused.visible and unused.text == "Show 1 unused slot")
			unused.button_pressed = true
			assert(matrix.get_child(2).visible)
			unused.button_pressed = false
			_restriction_filter(view, matrix)
			await _restriction_keyboard(view, matrix)
		elif section == "security_evidence":
			assert(not view.text_field("CodeSegment1").editable)
			view.find_child("UnlockEditing", true, false).pressed.emit()
			assert(view.text_field("CodeSegment1").editable)
			view.text_field("CodeSegment1").text = "new draft"
			view.draft_changed()
			view.find_child("UnlockEditing", true, false).pressed.emit()
			assert(not view.text_field("CodeSegment1").editable and view.has_unapplied_changes())
		else:
			if section == "startup": _startup_field_problems(view)
			elif section == "contact": _contact_field_problems(view)
			view.editing_nodes()[0].text += " edited"
			view.draft_changed()
		assert(view.has_unapplied_changes(), section + " local draft")
		view.discard_draft()
		assert(not view.has_unapplied_changes(), section + " discard")
		view.clear_selection()
		assert(view.current_selection().is_empty(), section + " teardown")
		for field in view.editing_nodes(): assert(field.text.is_empty() and not field.editable)
		view.free()
	await _failed_catalog_folds_nothing()
	await process_frame
	print("PROVIDENCE_SCENARIO_AUTHORING_FORMS_OK routes=4 clean-dirty-discard-lock-missing-identity-clear field-problems failed-catalog-fold")
	quit()


func _projection(section: String) -> Dictionary:
	match section:
		"startup": return {"revision": 0, "startup": {"name": "Bywater", "markerFilename": "City of Bywater", "recommendedPartyLevels": 4, "maximumPartyLevels": 12, "creatorUserCheck": ""}, "startLocation": {"map": "land:0", "coordinate": {"x": 2, "y": 3}}, "startMapResolves": true}
		"contact": return {"revision": 0, "contact": {"title": "Bywater", "description": "A scenario.", "fee": "Noncommercial"}}
		"restrictions": return {"revision": 0, "restrictions": {"maxPartySize": 6, "maxLevel": 0, "description": "", "bannedRaces": ["classic.race.30"], "bannedCastes": []}, "raceCatalog": [{"identity": "classic.race.1", "classicId": 1, "authorId": 0, "name": "Human", "displayName": "Human"}, {"identity":"classic.race.21","classicId":21,"authorId":20,"name":"","displayName":"Custom Race 20","recordContent":"populated"}, {"identity":"classic.race.22","classicId":22,"authorId":21,"name":"","displayName":"Custom Race 21","recordContent":"empty"}], "casteCatalog": []}
		_: return {"revision": 0, "segment1": "first", "segment2": "second", "decodingAvailable": true, "runtimeTitle": "Bywater", "recommendedLevel": 4, "maximumLevel": 12}


# A field that breaks a local rule is marked in place by its visible label and blocks Apply.
func _startup_field_problems(view: Control) -> void:
	var apply: Button = view.find_child("ApplySection", true, false)
	view.text_field("ScenarioName").text = ""
	view.text_field("MarkerFile").text = "Global"
	view.text_field("StartupX").text = "120"
	view.text_field("RecommendedLevel").text = "many"
	view.draft_changed()
	assert(_problem(view, "ScenarioName") == "Scenario name can't be empty.")
	assert(_problem(view, "MarkerFile") == "Marker filename can't be a Classic file name such as Scenario or Global.")
	assert(_problem(view, "StartupX") == "Startup X must be a whole number from 0 to 89.")
	assert(_problem(view, "RecommendedLevel") == "Recommended party total must be a whole number, 0 or more.")
	assert(apply.disabled and view.find_child("GoToProblem", true, false).visible)
	# Problems follow the page order, so the summary and Go to first problem start at the name.
	assert(view.find_child("DraftStatus", true, false).text == "● 4 problems · Scenario name can't be empty.")
	assert(view.text_field("ScenarioName").get_parent().get_node("Count").text == "0 / 255 characters")
	view.text_field("ScenarioName").text = "Bywater"
	view.text_field("MarkerFile").text = "City of Bywater"
	view.text_field("StartupX").text = "2"
	view.text_field("RecommendedLevel").text = "4"
	view.draft_changed()
	assert(_problem(view, "ScenarioName").is_empty() and not view.find_child("GoToProblem", true, false).visible)
	# A core answer that names a field lands on that field, worded without encoding terms.
	view.accept_validation(false, "Marker filename would overwrite another retained Classic file.", {"valid": false, "field": "startup.markerFilename", "code": "in-use"})
	assert(_problem(view, "MarkerFile") == "Marker filename is already used by another file in this scenario." and apply.disabled)
	view.accept_validation(false, "Scenario startup: The runtime title must fit 255 MacRoman bytes.", {"valid": false, "field": "startup.name", "code": "unstorable"})
	assert(_problem(view, "ScenarioName") == "Scenario name must be 255 characters or fewer, using characters Classic can show.")
	# An error the editor does not recognise stays in the footer, without encoding terms.
	view.accept_validation(false, "Scenario startup: a future rule needs 9 MacRoman bytes.", {"valid": false})
	var footer: String = view.find_child("DraftStatus", true, false).text
	assert(footer == "● 1 problem · Classic can't store this draft. Details: a future rule needs 9 Classic characters." and apply.disabled, footer)
	# Details keep everything after the first ": ", even when the detail quotes another one.
	view.accept_validation(false, "Scenario startup: odd value 'Act: II' failed", {"valid": false})
	footer = view.find_child("DraftStatus", true, false).text
	assert(footer.ends_with("Details: odd value 'Act: II' failed"), footer)
	var unportable := "Marker filename can't use < > : \" / \\ | ? * or end with a space or period."
	view.accept_validation(false, "Scenario startup: scenario startup name 'Act: II' is not a portable single-file name", {"valid": false, "field": "startup.markerFilename", "code": "unportable"})
	assert(_problem(view, "MarkerFile") == unportable, _problem(view, "MarkerFile"))
	# A C1 control is also a character Classic can't show, which is the message listed first.
	assert(not view._portable_marker("Bar\u0085row"))
	for marker in ["Act: II", "Barrow.", "Barrow ", "A/B"]:
		view.text_field("MarkerFile").text = marker
		view.draft_changed()
		assert(_problem(view, "MarkerFile") == unportable, marker)
	# A focused invalid field keeps its problem border.
	assert(view.text_field("MarkerFile").has_theme_stylebox_override("focus"), "focused invalid field lost its problem border")
	var focus := view.text_field("MarkerFile").get_theme_stylebox("focus") as StyleBoxFlat
	assert(focus != null and focus.border_color == view.get_theme_color("problem", "Workbench"))
	view.text_field("MarkerFile").text = ""
	view.draft_changed()
	assert(_problem(view, "MarkerFile") == "Marker filename can't be empty.", _problem(view, "MarkerFile"))
	view.text_field("MarkerFile").text = "City of Bywater"
	view.draft_changed()
	assert(not view.text_field("MarkerFile").has_theme_stylebox_override("focus"))
	view.accept_validation(false, "Scenario startup: scenario startup name '' is not a portable single-file name", {"valid": false, "field": "startup.markerFilename", "code": "empty"})
	assert(_problem(view, "MarkerFile") == "Marker filename can't be empty.", _problem(view, "MarkerFile"))
	view.discard_draft()


func _contact_field_problems(view: Control) -> void:
	view.text_field("ContactTitle").text = "Bywater → North"
	view.draft_changed()
	assert(_problem(view, "ContactTitle") == "Public title has a character Classic can't show: →")
	assert(view.find_child("ApplySection", true, false).disabled)
	view.discard_draft()


func _problem(view: Control, field: String) -> String:
	var line: Label = view.find_child(field, true, false).get_parent().get_node("Problem")
	return line.text if line.visible else ""


func _failed_catalog_folds_nothing() -> void:
	var view: Control = load("res://src/scenario_restrictions_editor.tscn").instantiate()
	root.add_child(view)
	var operation := FailedCatalog.new()
	root.add_child(operation)
	var response: Dictionary = await view.complete_projection(operation, {"ok": true, "result": {"revision": 0, "restrictions": {"maxPartySize": 6, "maxLevel": 0, "description": "", "bannedRaces": [], "bannedCastes": []}}})
	view.set_projection(response.result)
	var matrix: GridContainer = view.find_child("RaceChecklist", true, false)
	assert(matrix.get_child_count() == 1 and matrix.get_child(0).visible, "an unnamed slot folded without catalog evidence")
	assert(not view.find_child("RaceUnusedSlots", true, false).visible)
	view.free()
	operation.free()


# Names match anywhere, numbers match the author number exactly, and a filter never unfolds
# unused slots unless it names one by number. The count reports the rows actually in view.
func _restriction_filter(view: Control, matrix: GridContainer) -> void:
	var filter: LineEdit = view.text_field("RaceFilter")
	var visible := func() -> Array: return matrix.get_children().filter(func(row: Control): return row.visible).map(func(row: Control): return row.text)
	var count: Label = view.find_child("RaceCount", true, false)
	var unused: Button = view.find_child("RaceUnusedSlots", true, false)
	# [query, rows in view, count, unused slots the toggle would unfold]
	for case in [["a", ["Human", "Custom Race 20", "Race 29 · missing definition"], "1 blocked (1 in view) · 3 shown", 1],
			["20", ["Custom Race 20"], "1 blocked (0 in view) · 1 shown", 0],
			["020", ["Custom Race 20"], "1 blocked (0 in view) · 1 shown", 0],
			["+20", ["Custom Race 20"], "1 blocked (0 in view) · 1 shown", 0],
			["2", [], "1 blocked (0 in view) · 0 shown", 0],
			["21", ["Custom Race 21"], "1 blocked (0 in view) · 1 shown", 0],
			["29", ["Race 29 · missing definition"], "1 blocked (1 in view) · 1 shown", 0],
			["   ", ["Human", "Custom Race 20", "Race 29 · missing definition"], "1 blocked · 3 shown", 1]]:
		filter.text = case[0]
		filter.text_changed.emit(case[0])
		assert(visible.call() == case[1], "filter %s showed %s" % [case[0], visible.call()])
		assert(count.text == case[2], count.text)
		assert(unused.visible == (case[3] > 0) and (case[3] == 0 or unused.text == "Show %d unused slot" % case[3]), unused.text)
	filter.text = ""
	filter.text_changed.emit("")
	assert(not matrix.get_child(2).visible)


func _restriction_keyboard(view: Control, matrix: GridContainer) -> void:
	var check: CheckBox = matrix.get_child(0)
	assert(check.get_theme_icon("unchecked") == load("res://theme/policy_unchecked.svg"))
	assert(check.get_theme_icon("checked_disabled") == load("res://theme/policy_checked.svg"))
	check.grab_focus()
	await _key(KEY_SPACE)
	assert(check.button_pressed and view.draft_params().restrictions.bannedRaces.has("classic.race.1"))
	await _key(KEY_SPACE)
	assert(not check.button_pressed and not view.draft_params().restrictions.bannedRaces.has("classic.race.1"))
	matrix.set_enabled(false)
	await _key(KEY_SPACE)
	assert(not check.button_pressed)
	matrix.set_enabled(true)
	check.grab_focus()
	await _key(KEY_SPACE)
	assert(check.button_pressed)


func _key(code: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code; event.pressed = down
		root.push_input(event)
		await process_frame
