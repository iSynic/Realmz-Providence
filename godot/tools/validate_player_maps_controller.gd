extends SceneTree

class Bridge extends "res://src/native_bridge.gd":
	var calls: Array = []
	var revision := 0
	var failure := ""
	var unknown := false
	var fail_refresh := false
	var record := {"identity": "player-map:0", "nativeId": 0, "note": "Applied note", "show": -201, "authored": true,
		"startX": 0, "startY": 0, "level": 0, "pictureId": 0, "iconSize": 16, "isDungeon": false,
		"pictureRect": {"top": 0, "left": 0, "bottom": 0, "right": 0}, "markers": []}
	var names := {"availableName": "North", "unavailableName": "Unknown North"}
	func _request(method: String, params: Dictionary) -> Dictionary:
		OS.delay_msec(20)
		calls.append(method)
		if method == failure or method == "player-map.open" and fail_refresh: return {"ok": false, "outcomeUnknown": unknown, "error": "Controlled Player Map failure"}
		match method:
			"player-map.list": return {"ok": true, "result": {"records": [{"identity": record.identity}], "total": 1, "canCreate": false}}
			"player-map.open": return JSON.parse_string(JSON.stringify({"ok": true, "result": {"revision": revision, "playerMap": record, "names": names}}))
			"reference.used-by": return {"ok": true, "result": {"items": [], "total": 0}}
			"player-map.validate": return {"ok": true, "result": {"valid": true, "noteBytes": 12, "availableNameBytes": 5, "unavailableNameBytes": 13}}
			"player-map.preview": return {"ok": true, "result": {"mode": "scrolling-text", "resource": {"text": "Exact signed TEXT preview"}}}
			"text-resource.resolve-exact": return {"ok": true, "result": {"ownership": "scenario", "resource": {"resourceType": "TEXT", "resourceId": -201, "identity": "resource:text"}}}
			"player-map.apply-draft":
				assert(params.playerMap.nativeId is int and params.playerMap.show is int)
				assert(params.expectedRevision == revision)
				record = params.playerMap.duplicate(true); names = params.names.duplicate(true)
				revision += 1
				return {"ok": true, "result": {"revision": revision}}
			_: return {"ok": false, "error": "Unexpected method " + method}

var _bridge := Bridge.new()
var _operations := ProvidenceEditorOperation.new()
var _controller := preload("res://src/player_maps_controller.gd").new()
var _preview := ProvidenceRebuiltPreviewSelection.new()
var _view: ProvidencePlayerMapsEditor
var _applied := 0
var _responses: Array = []


func _initialize() -> void: call_deferred("_run")


func _run() -> void:
	create_timer(30).timeout.connect(func(): push_error("Player Map controller check timed out"); quit(1))
	for _index in 10: _bridge.record.markers.append({"iconId": 0, "x": 0, "y": 0})
	root.gui_embed_subwindows = true
	root.add_child(_operations)
	_view = load("res://src/player_maps_editor.tscn").instantiate(); root.add_child(_view)
	_view.size = Vector2(1400, 780)
	_controller.initialize(_view, _preview, _operations, func(): return {"revision": _bridge.revision}, _accept, _accept)
	_controller.projection_applied.connect(func(_projection): _applied += 1)
	_controller.attach_session(_bridge)
	if not check((await _controller.reload()).ok, "initial paged read"): return
	if not check(not _view.has_unapplied_changes(), "clean typed record"): return
	if not await _check_responsive_layout(): return
	if not await _check_source_kinds(): return
	if not await _check_caller_failure(): return
	_view.get_node("%PlayerMapNote").text = "Edited note"; _view.draft_changed()
	_view.get_node("%AvailableName").text = "Edited North"; _view.draft_changed()
	await _controller.validate_and_preview()
	await _view.commit_selected()
	if not check(_applied == 1 and _bridge.revision == 1 and not _view.has_unapplied_changes(), "one atomic body/names acknowledgement"): return
	if not check(_bridge.calls.count("player-map.apply-draft") == 1 and not _bridge.calls.has("player-map.names.update"), "no split mutation"): return
	_view._select_marker(9); _view.get_node("%MarkerIcon").value = -91
	_view.get_node("%MarkerX").value = 3; _view.get_node("%MarkerY").value = 4
	if not check(_view.draft_record().markers[9] == {"iconId": -91, "x": 3, "y": 4}, "tenth slot signed identity and coordinates"): return
	if not await _check_picker_lifetime(): return
	var token := _view.draft_token()
	_view._select_marker(0)
	_view._selectors._accept_resource({"value": 137, "available": true}, {"field": "marker", "currentValue": 0, "token": token})
	if not check(_view.draft_record().markers[0].iconId == 0, "stale marker destination rejected"): return
	_view._select_marker(9); _view._clear_marker()
	if not check(_view.draft_record().markers[9] == {"iconId": 0, "x": 0, "y": 0}, "clear only exact slot"): return
	_view.discard_draft()
	_view.get_node("%PlayerMapNote").text = "Rejected draft"; _view.draft_changed()
	await _controller.validate_and_preview()
	_bridge.failure = "player-map.apply-draft"
	await _view.commit_selected()
	if not check(_bridge.revision == 1 and _view.has_unapplied_changes() and _view.can_edit(), "known failure preserves both local payloads"): return
	_bridge.failure = ""
	_bridge.fail_refresh = true
	await _view.commit_selected()
	if not check(_bridge.revision == 2 and _responses.back().has("viewRefreshError") and not _view.can_edit(), "acknowledged write and failed refresh lock stale presentation"): return
	var writes := _bridge.calls.count("player-map.apply-draft")
	_view.discard_draft(); await _view.commit_selected()
	if not check(_bridge.calls.count("player-map.apply-draft") == writes, "saved failure cannot repeat mutation"): return
	_bridge.fail_refresh = false
	_controller.attach_session(_bridge); await _controller.reload()
	_view.get_node("%PlayerMapNote").text = "Unknown draft"; _view.draft_changed(); await _controller.validate_and_preview()
	_bridge.failure = "player-map.apply-draft"; _bridge.unknown = true
	await _view.commit_selected()
	if not check(_operations.requires_reopen and _view.has_unapplied_changes() and not _view.can_edit(), "uncertain outcome retains and locks draft"): return
	writes = _bridge.calls.count("player-map.apply-draft"); await _view.commit_selected()
	if not check(_bridge.calls.count("player-map.apply-draft") == writes, "uncertain mutation is never automatically retried"): return
	_controller.teardown()
	if not check(_view.current_player_map().is_empty(), "session teardown clears picker destination"): return
	_controller.dispose(); _bridge.stop(); _view.free(); _operations.free()
	print("PROVIDENCE_PLAYER_MAPS_CONTROLLER_OK atomic-body-names ten-slots signed-identity stale-slot known-failure saved-refresh-lock unknown-no-retry teardown")
	quit()


func _accept(response: Dictionary) -> bool:
	_responses.append(response); return response.get("ok", false)


func _accept_target(identity: String) -> void:
	var picker: Window = _view.get_node("TargetPicker")
	var context: Dictionary = picker.context.duplicate(true)
	picker.cancel(false)
	picker.accepted.emit(identity, context)


func check(condition: bool, label: String) -> bool:
	if condition: return true
	push_error(label); quit(1); return false


func _check_picker_lifetime() -> bool:
	var before := _view.draft_record()
	_view.draft_changed()
	_view._place_marker(Vector2i(7, 8))
	if not check(_view.draft_record() == before, "stale terrain preview cannot place markers"): return false
	var picker: Window = load("res://src/player_map_resource_picker.tscn").instantiate()
	_view.add_child(picker)
	picker.accepted.connect(_view._selectors._accept_resource)
	var focus: Control = _view.get_node("%ChooseMarker")
	var destination := {"field": "marker", "currentValue": -91, "allowNone": true,
		"token": _view.draft_token(), "destination": "Player Map 0 · Marker slot 10"}
	picker.begin(destination, focus)
	picker.cancel()
	await process_frame
	if not check(_view.draft_record() == before and root.gui_get_focus_owner() == focus, "Cancel restores draft and origin focus"): return false
	picker.begin(destination, focus)
	picker.get_node("%None").pressed.emit()
	await process_frame
	if not check(not picker.visible and int(_view.draft_record().markers[9].iconId) == 0 and root.gui_get_focus_owner() == focus, "None accepts into exact slot and restores focus once"): return false
	picker.free()
	_view.get_node("%MarkerIcon").value = -91
	_controller.validate_and_preview()
	await process_frame
	_view._select_marker(8)
	await _operations.wait_until_idle()
	for _frame in 45: await process_frame
	if not check(_view.get_node("DraftDelay").is_stopped() or _operations.busy, "slot navigation schedules replacement validation"): return false
	_view._select_marker(9)
	return true


func _check_caller_failure() -> bool:
	_bridge.failure = "reference.used-by"
	if not check((await _controller.reload()).ok, "caller failure preserves editable record"): return false
	var links: RichTextLabel = _view.get_node("%Links")
	if not check(links.get_parsed_text().contains("Used By unavailable") and not links.get_parsed_text().contains("No script step shows this map") and links.get_parsed_text().contains("Retry caller lookup"), "failed caller lookup cannot claim zero callers"): return false
	_bridge.failure = ""
	links.meta_clicked.emit("retry-uses")
	await _operations.wait_until_idle()
	await process_frame
	return check(links.get_parsed_text().contains("No script step shows this map") and not links.get_parsed_text().contains("unavailable"), "explicit caller retry restores canonical empty result")


# Player Maps document widths at 2536, 1920 and 1600 windows, in that resize order. The form
# flows into two columns only where they fit beside the preview; at every size Apply stays in
# the view and nothing forces the page wider than its window.
func _check_responsive_layout() -> bool:
	# The bridge previews scrolling text; these checks measure the map preview in its place.
	_view.get_node("%PreviewGutter").visible = true
	var apply: Button = _view.get_node("%ApplyPlayerMap")
	for step: Array in [[Vector2(2490, 1290), true], [Vector2(1875, 1000), false], [Vector2(1555, 820), false], [Vector2(2490, 1290), true]]:
		_resize(_view, step[0])
		for _frame in 8: await process_frame
		var label := "Player Maps at %d px" % int(step[0].x)
		if not check(_view.get_combined_minimum_size().x <= _view.size.x, label + " is wider than its window"): return false
		if not check(Rect2(Vector2.ZERO, _view.size).encloses(apply.get_global_rect()), label + " pushes Apply out of view"): return false
		if not check(_view.get_node("%Columns").vertical != step[1], label + " has the wrong column arrangement"): return false
		if not check(_form_fits(_view), label + " clips its form"): return false
		if not check(step[1] or _view.get_node("%UsedByPanel").size.x <= 700.5, label + " stretches Used by across one column"): return false
	if not await _check_used_by(): return false
	if not await _check_dragged_divider(): return false
	if not await _check_shrink_after_drag(): return false
	_view.get_node("%PreviewGutter").visible = false
	_resize(_view, Vector2(1400, 780))
	for _frame in 8: await process_frame
	return true


# In two columns at 2490 px, an empty Used by keeps its content's height; a caller list fills
# the rest of its column.
func _check_used_by() -> bool:
	var panel: Control = _view.get_node("%UsedByPanel")
	var links: RichTextLabel = _view.get_node("%Links")
	if not check(panel.size.y <= links.get_content_height() + 24.0, "an empty Used by reserves space"): return false
	_view.set_uses({"items": [{"source": "Action Point 3", "field": "Show Player Map"}], "total": 1})
	for _frame in 4: await process_frame
	var filled := panel.size.y > links.get_content_height() + 200.0
	_view.set_uses({"items": [], "total": 0})
	for _frame in 4: await process_frame
	if not check(filled, "a caller list does not fill its column"): return false
	return check(panel.size.y <= links.get_content_height() + 24.0, "Used by keeps the space after its callers are gone")


# At 1875 px the automatic preview is bound by the height. Dragging the divider right gives the
# preview the column the author chose: it fills that width and scrolls vertically, while the
# form keeps one column. A double-click on the divider hands it back to automatic layout.
func _check_dragged_divider() -> bool:
	_resize(_view, Vector2(1875, 1000))
	for _frame in 8: await process_frame
	var panes: HSplitContainer = _view.get_node("%PlayerMapWorkbench/Detail/Panes")
	var auto_offset := panes.split_offset
	var zoom_before: float = _view.get_node("%PlayerMapPreview").zoom
	panes.split_offset = 1300; panes.dragged.emit(1300)
	for _frame in 8: await process_frame
	if not check(_view.get_node("%Columns").vertical and _form_fits(_view), "a dragged divider clips the form"): return false
	if not check(_view.get_node("%PlayerMapDetailScroll").size.x >= 619.0, "the form keeps one column of width"): return false
	if not check(_view.get_node("%PlayerMapPreview").zoom > zoom_before and _preview_fills(_view), "the preview fills the dragged column"): return false
	var scroll: ScrollContainer = _view.get_node("%PlayerMapPreview").get_parent()
	if not check(_view.get_node("%PreviewColumn").size.x - scroll.size.x >= 8.0 and not scroll.get_h_scroll_bar().visible, "the preview scrollbar crowds the divider"): return false
	if not await _check_zoom_steps(panes): return false
	panes.split_offset = 700; panes.dragged.emit(700)
	for _frame in 8: await process_frame
	if not check(_preview_fills(_view) and _form_fits(_view), "a narrower preview fills the dragged width"): return false
	panes.get_drag_area_control().gui_input.emit(_double_click())
	for _frame in 8: await process_frame
	if not check(not _view._layout.author_sized() and panes.split_offset == auto_offset and is_equal_approx(_view.get_node("%PlayerMapPreview").zoom, zoom_before), "a double-click returns the divider to automatic layout"): return false
	return await _check_remembered_divider()


# A divider position remembered from an earlier session restores into the same fill, and a
# reset makes split memory forget it.
func _check_remembered_divider() -> bool:
	const KEY := "player_maps_editor/PageMargin/Page/PlayerMapWorkbench/Detail/Panes"
	var path := "user://player-maps-splits-check.cfg"
	var config := ConfigFile.new()
	config.set_value("splits", KEY, 1300)
	config.save(path)
	# The view under test keeps its own divider; only the reopened scene restores.
	_view.get_node("%PlayerMapWorkbench/Detail/Panes").set_meta(&"split_memory", true)
	var memory := preload("res://src/split_layout_memory.gd").new()
	memory.attach(root, path)
	var restored: Control = load("res://src/player_maps_editor.tscn").instantiate()
	root.add_child(restored); _resize(restored, Vector2(2490, 1290))
	for _frame in 8: await process_frame
	var panes: HSplitContainer = restored.get_node("%PlayerMapWorkbench/Detail/Panes")
	var fits: bool = panes.split_offset > 1200 and restored._layout.author_sized() and restored.get_node("%Columns").vertical and _form_fits(restored) and _preview_fills(restored)
	panes.get_drag_area_control().gui_input.emit(_double_click())
	for _frame in 4: await process_frame
	config = ConfigFile.new(); config.load(path)
	var forgotten := not config.has_section_key("splits", KEY)
	restored.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	if not check(fits, "a restored divider offset does not fill its preview or clips the form"): return false
	return check(forgotten, "resetting the divider leaves its position remembered")


# Zoom buttons snap to quarters from a fitted zoom, and a divider reset also ends manual zoom.
func _check_zoom_steps(panes: HSplitContainer) -> bool:
	var preview: Control = _view.get_node("%PlayerMapPreview")
	var fitted: float = preview.zoom
	_view.get_node("%ZoomIn").pressed.emit()
	var up: float = preview.zoom
	_view.get_node("%ZoomOut").pressed.emit(); _view.get_node("%ZoomOut").pressed.emit()
	var down: float = preview.zoom
	if not check(is_equal_approx(up, ceilf(fitted * 4.0 + 0.001) / 4.0) and is_equal_approx(down, up - 0.5), "zoom buttons step off the quarter grid"): return false
	panes.get_drag_area_control().gui_input.emit(_double_click())
	for _frame in 8: await process_frame
	var reset_zoom: float = preview.zoom
	panes.split_offset = 1300; panes.dragged.emit(1300)
	for _frame in 8: await process_frame
	return check(is_equal_approx(preview.zoom, fitted) and reset_zoom < fitted, "a divider reset keeps a manual zoom")


# A divider dragged wide at 2490 px follows the window down: the page never becomes wider than
# a 1600 or 1400 px window, Apply stays in view and the form fits.
func _check_shrink_after_drag() -> bool:
	var panes: HSplitContainer = _view.get_node("%PlayerMapWorkbench/Detail/Panes")
	_resize(_view, Vector2(2490, 1290))
	for _frame in 8: await process_frame
	panes.split_offset = 1300; panes.dragged.emit(1300)
	for _frame in 8: await process_frame
	if not check(_view.get_node("%ZoomLabel").text.begins_with("Fit "), "a zoom fitted to the author's column is not labelled Fit"): return false
	for size: Vector2 in [Vector2(1555, 820), Vector2(1355, 740)]:
		_resize(_view, size)
		for _frame in 8: await process_frame
		var label := "a wide divider at %d px" % int(size.x)
		if not check(_view.get_combined_minimum_size().x <= _view.size.x, label + " widens the page"): return false
		if not check(_form_fits(_view), label + " clips the form or pushes Apply out of view"): return false
	panes.get_drag_area_control().gui_input.emit(_double_click())
	for _frame in 8: await process_frame
	return check(not _view.get_node("%ZoomLabel").text.begins_with("Fit "), "an automatic zoom is labelled Fit")


# The window is sized with the view, as in the shell, so the preview height has a real bound.
func _resize(view: Control, size: Vector2) -> void:
	root.size = Vector2i(size)
	view.size = size


func _preview_fills(view: Control) -> bool:
	return view.get_node("%PreviewColumn").size.x - view.get_node("%PlayerMapPreview").size.x <= 20.0


func _double_click() -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT; event.pressed = true; event.double_click = true
	return event


func _form_fits(view: Control) -> bool:
	var scroll: ScrollContainer = view.get_node("%PlayerMapDetailScroll")
	return scroll.get_child(0).get_combined_minimum_size().x <= scroll.size.x + 0.5 and Rect2(Vector2.ZERO, view.size).encloses(view.get_node("%ApplyPlayerMap").get_global_rect())


# Source names the crop kind; choosing Dungeon crop confirms, sets the raw flag it mirrors and asks for a dungeon.
func _check_source_kinds() -> bool:
	var mode: OptionButton = _view.get_node("%DisplayMode")
	if not check(mode.item_count == 4 and mode.get_item_text(1) == "Dungeon crop" and mode.selected == 3, "source kinds"): return false
	var dungeon: CheckBox = _view.get_node("%PlayerMapDungeon")
	var show: SpinBox = _view.get_node("%PlayerMapShow")
	var text_show := int(show.value)
	var confirm: ConfirmationDialog = _view.get_node("ModeConfirmation")
	var picker: Window = _view.get_node("TargetPicker")
	mode.item_selected.emit(1)
	if not check(confirm.visible and mode.selected == 1, "a kind change shows the requested kind and confirms first"): return false
	confirm.hide(); confirm.confirmed.emit()
	var ok := check(picker.visible and picker.context.get("levelType") == "dungeon" and mode.selected == 1
		and not dungeon.button_pressed and int(show.value) == text_show, "Dungeon crop asks for a dungeon before changing the draft")
	picker.cancel()
	ok = ok and check(mode.selected == 3 and not dungeon.button_pressed and int(show.value) == text_show, "a cancelled crop picker restores Source and the draft")
	mode.item_selected.emit(0)
	confirm.hide(); confirm.confirmed.emit()
	_accept_target("land:0")
	ok = ok and check(mode.selected == 0 and not dungeon.button_pressed and int(show.value) == 1
		and int(_view.get_node("%PlayerMapPictureId").value) == 0, "accepting a Land map makes a Land crop")
	# Land → Dungeon switches crop kind directly through the dungeon picker.
	mode.item_selected.emit(1)
	ok = ok and check(not confirm.visible and picker.visible and picker.context.get("levelType") == "dungeon" and mode.selected == 1
		and not dungeon.button_pressed, "Land to Dungeon opens the dungeon picker without a confirmation")
	picker.cancel()
	ok = ok and check(mode.selected == 0 and not dungeon.button_pressed and _view.target_identity() == "land:0", "a cancelled dungeon picker keeps the Land crop")
	mode.item_selected.emit(1)
	_accept_target("dungeon:0")
	ok = ok and check(mode.selected == 1 and dungeon.button_pressed and _view.target_identity() == "dungeon:0", "accepting a dungeon makes a Dungeon crop")
	_view.discard_draft()
	for _frame in 45: await process_frame
	await _operations.wait_until_idle()
	return ok and mode.selected == 3 and not _view.get_node("%PlayerMapDungeon").button_pressed
