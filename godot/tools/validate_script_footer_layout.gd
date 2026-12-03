extends SceneTree
## Story Scripts record workbenches at the compact 1600x900 viewport, in the
## real shell against the native adapter: with twelve Enhanced steps the draft
## footer stays on screen (the detail scrolls above it), and after a steps-only
## Apply the list rows count the steps the open record shows.

const STEPS := 12
var _shell: Control


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for key in ["providence/application_library_root", "providence/reference_catalog_root"]:
		var val := str(ProjectSettings.get_setting(key, ""))
		if not val.is_empty() and not DirAccess.dir_exists_absolute(val):
			ProjectSettings.set_setting(key, "")
	root.size = Vector2i(1600, 900)
	_shell = preload("res://src/editor_shell.tscn").instantiate()
	root.add_child(_shell)
	await _shell.startup_completed
	await _settle()
	var started: Dictionary = _shell._bridge.start_demo()
	assert(bool(started.get("ok", false)), "Adapter start failed: " + str(started))
	await _shell._activate_session(started)
	await _settle()
	var rev := int(_shell._session_view.context().revision)
	var switched: Dictionary = _shell._bridge.request("authoring-target.set", {"expectedRevision": rev, "target": "rebuilt-enhanced"})
	assert(bool(switched.get("ok", false)), str(switched))
	await _shell._activate_session(_shell._bridge.request("session.describe"))
	await _settle()

	var ap_counts := await _check_route("scripts.action-points", "%ApplyActionPoint")
	var eap_counts := await _check_route("scripts.macros", "%ApplyExtraActionPoint")
	_shell._bridge.stop()
	_shell.free()
	await process_frame
	print("PROVIDENCE_SCRIPT_FOOTER_LAYOUT_OK footer=pinned-1600x900 rows=%s,%s" % [ap_counts, eap_counts])
	quit(0)


# Returns the row text that names the applied step count.
func _check_route(route: String, apply_path: String) -> String:
	await _shell._navigation.select_route(route)
	await _settle()
	var view: Control = _shell._documents.view(route)
	var owner_id: String = view.selected_identity()
	assert(not owner_id.is_empty(), "%s opens a record" % route)
	var panel: ProvidenceEnhancedTimelinePanel = view.get_node("%EnhancedTimelinePanel")
	assert(panel.visible and panel.owner_identity() == owner_id, "%s shows Enhanced steps" % route)
	while panel.step_count() > 0:
		panel._select_step(0)
		panel._remove_selected()
	for _i in STEPS:
		panel.get_node("%AddClassicStepButton").pressed.emit()
		panel._set_classic_field("rawOpcode", 24)
	await _settle()
	var footer: Control = view.get_node("%DraftFooter")
	var rect := footer.get_global_rect()
	assert(footer.is_visible_in_tree() and rect.position.y >= 0 and rect.end.y <= 900.5, "%s footer stays in the 1600x900 viewport: %s" % [route, rect])
	var apply: Button = view.get_node(apply_path)
	assert(not apply.disabled, "%s can apply twelve steps: %s" % [route, view.get_node("%DraftState").text])
	apply.pressed.emit()
	await _settle()
	assert(not panel.has_unapplied_changes(), "%s stored its steps" % route)
	var list: ItemList = view._list
	var row := ""
	for index in list.item_count:
		var summary: Dictionary = view._summaries[int(list.get_item_metadata(index))]
		if str(summary.get("identity", "")) == owner_id: row = list.get_item_text(index)
	assert(row.contains("%d steps" % STEPS), "%s row counts the open record's steps: %s" % [route, row])
	return "%d" % STEPS


func _settle() -> void:
	for _i in 6:
		await process_frame
		while _shell._operations.busy or _shell._bridge.operation_busy():
			await process_frame
