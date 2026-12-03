class_name ProvidencePlayerMapsEditor
extends VBoxContainer

signal record_open_requested(identity: String)
signal record_update_requested(player_map: Dictionary, names: Dictionary)
signal map_open_requested(identity: String)
signal text_open_requested(resource_id: int)
signal picture_preview_requested(native_id: int)
signal source_open_requested(reference: Dictionary)
signal resource_open_requested(identity: String, scope: String, kind: String)
signal uses_page_requested(offset: int)

var controller: RefCounted
var commit_handler: Callable
var _document: Dictionary = {}
var _names: Dictionary = {}
var _summaries: Array = []
var _markers: Array = []
var _revision := 0
var _binding := false
var _locked := false
var _recovery := false
var _valid := false
var _preview_current := false
var _preview_geometry: Dictionary = {}
var _selected_slot := 0
var _pending_mode := -1
var _new_available := false
var _document_generation := 0
var _selectors := preload("res://src/player_map_selectors.gd").new()
var _layout: RefCounted
# Names the preview resolved for the current source; empty until the first preview arrives.
var _source_name := ""
var _source_key := ""

const NUMBER_FIELDS := {"startX": "StartX", "startY": "StartY", "level": "PlayerMapLevel", "pictureId": "PlayerMapPictureId", "iconSize": "PlayerMapIconSize", "show": "PlayerMapShow"}
const RECT_FIELDS := {"top": "RectTop", "left": "RectLeft", "bottom": "RectBottom", "right": "RectRight"}


func _ready() -> void:
	for label in ["Land map crop", "Dungeon crop", "Picture", "Scrolling text"]: %DisplayMode.add_item(label)
	for index in 10: %MarkerSlot.add_item("Slot %d" % (index + 1))
	for name in NUMBER_FIELDS.values() + RECT_FIELDS.values(): get_node("%" + name).value_changed.connect(func(_value: float): draft_changed())
	for field in [%AvailableName, %UnavailableName]: field.text_changed.connect(func(_text: String): draft_changed())
	%PlayerMapNote.text_changed.connect(draft_changed)
	%PlayerMapDungeon.toggled.connect(func(_value: bool): draft_changed())
	%PlayerMapSearch.text_changed.connect(func(_query: String): _render_list())
	%PlayerMapRecordList.item_selected.connect(func(index: int): record_open_requested.emit(str(%PlayerMapRecordList.get_item_metadata(index))))
	%NewPlayerMap.pressed.connect(func(): if controller != null: await controller.create_record())
	%EmptyNew.pressed.connect(%NewPlayerMap.pressed.emit)
	%ApplyPlayerMap.pressed.connect(commit_selected)
	%DiscardPlayerMap.pressed.connect(discard_draft)
	%ResolvePlayerMap.pressed.connect(func(): if controller != null: await controller.resolve_original_result())
	%CopyPlayerMapDraft.pressed.connect(func(): DisplayServer.clipboard_set(preload("res://src/native_json.gd").stringify(draft_params())))
	%MarkerSlot.item_selected.connect(_select_marker)
	for field in [%MarkerIcon, %MarkerX, %MarkerY]: field.value_changed.connect(_change_marker)
	%ClearMarker.pressed.connect(_clear_marker)
	%PlaceMarker.toggled.connect(func(_value: bool): _refresh_marker_paint())
	%PlayerMapPreview.marker_placed.connect(_place_marker)
	%PlayerMapPreview.painting_stopped.connect(stop_marker_paint)
	%DisplayMode.item_selected.connect(_request_mode)
	$ModeConfirmation.confirmed.connect(_accept_mode)
	$ModeConfirmation.canceled.connect(_cancel_mode)
	%RefreshPreview.pressed.connect(func(): if controller != null: await controller.refresh_preview())
	%ZoomIn.pressed.connect(func(): _zoom(0.25)); %ZoomOut.pressed.connect(func(): _zoom(-0.25))
	%DeveloperToggle.toggled.connect(func(shown: bool):
		%DeveloperDetails.visible = shown; %DeveloperToggle.text = "Developer details  " + ("▾" if shown else "▸"))
	_layout = preload("res://src/player_maps_layout.gd").new(self)
	$DraftDelay.timeout.connect(func(): if controller != null: await controller.validate_and_preview())
	%OpenPlayerMapTarget.pressed.connect(func(): map_open_requested.emit(target_identity()))
	%OpenPlayerMapText.pressed.connect(func(): if int(_document.get("show", 0)) < 0: text_open_requested.emit(int(_document.show)))
	%PreviewPlayerMapPicture.pressed.connect(func(): picture_preview_requested.emit(int(%PlayerMapPictureId.value)))
	%Links.meta_clicked.connect(func(index: Variant):
		if str(index) == "retry-uses" and controller != null: await controller.load_uses(0)
		elif int(index) >= 0 and int(index) < _references.size(): source_open_requested.emit(_references[int(index)].duplicate(true)))
	%UsesPrevious.pressed.connect(func(): uses_page_requested.emit(maxi(0, _uses_offset - 64)))
	%UsesNext.pressed.connect(func(): uses_page_requested.emit(_uses_offset + 64))
	_selectors.initialize(self, $ResourcePicker, $TargetPicker)
	for picker in [$ResourcePicker, $TargetPicker]: picker.visibility_changed.connect(_picker_closed.bind(picker))
	visibility_changed.connect(func(): if not is_visible_in_tree(): _selectors.cancel(); $ModeConfirmation.hide(); stop_marker_paint())


func set_catalog(result: Dictionary) -> void:
	_summaries = result.get("records", []).duplicate(true)
	_new_available = result.get("canCreate", false)
	%PlayerMapCount.text = "%d of 20 slots used" % int(result.get("total", 0)) if _new_available else "%d records · every slot is used" % int(result.get("total", 0))
	%NewPlayerMap.tooltip_text = "Create the lowest free runtime slot." if _new_available else "All slots 0–19 are occupied. Imported empty rows also own their slots."
	_render_list(); _refresh_actions(); _present_empty()


func set_document(result: Dictionary) -> void:
	_document_generation += 1
	stop_marker_paint(); _preview_geometry.clear()
	_selectors.cancel()
	_binding = true
	_document = _typed_record(result.get("playerMap", {}))
	_names = result.get("names", {}).duplicate(true)
	_revision = int(result.get("revision", _revision))
	_recovery = false; _valid = not _document.is_empty()
	_markers = _document.get("markers", []).duplicate(true)
	%PlayerMapIdentity.text = "Player Map %d · %s" % [int(_document.get("nativeId", 0)), str(_names.get("effectiveName", "Unnamed"))] if not _document.is_empty() else "No Player Map selected"
	%AvailableName.text = str(_names.get("availableName", "")); %UnavailableName.text = str(_names.get("unavailableName", ""))
	for field in NUMBER_FIELDS: get_node("%" + NUMBER_FIELDS[field]).value = int(_document.get(field, 0))
	for field in RECT_FIELDS: get_node("%" + RECT_FIELDS[field]).value = int(_document.get("pictureRect", {}).get(field, 0))
	%PlayerMapDungeon.set_pressed_no_signal(_document.get("isDungeon", false))
	%PlayerMapNote.text = str(_document.get("note", ""))
	%DisplayMode.select(_display_index())
	_selected_slot = 0; %MarkerSlot.select(0); _bind_marker()
	_binding = false
	%PlayerMapPreview.clear(); %TextPreview.text = ""; %PreviewReason.text = ""; %PreviewReason.hide(); _source_name = ""
	for count in [%NoteCount, %AvailableNameCount, %UnavailableNameCount]: count.text = ""
	_preview_current = false; %TextByteCounts.text = "Checking current text…"
	%PlayerMapIdentity.tooltip_text = %PlayerMapIdentity.text
	_set_status("" if _valid else "No Player Map.")
	_render_links(result); restore_catalog_selection(); set_interaction(false); _present_empty()


func _typed_record(source: Dictionary) -> Dictionary:
	var record := source.duplicate(true)
	for field in ["nativeId"] + NUMBER_FIELDS.keys():
		if record.has(field): record[field] = int(record[field])
	for marker: Dictionary in record.get("markers", []):
		for field in ["iconId", "x", "y"]: marker[field] = int(marker.get(field, 0))
	for field in record.get("pictureRect", {}): record.pictureRect[field] = int(record.pictureRect[field])
	return record


func draft_record() -> Dictionary:
	if _document.is_empty(): return {}
	var record := _document.duplicate(true)
	for field in NUMBER_FIELDS: record[field] = int(get_node("%" + NUMBER_FIELDS[field]).value)
	record["isDungeon"] = %PlayerMapDungeon.button_pressed
	record["note"] = %PlayerMapNote.text
	record["markers"] = _markers.duplicate(true)
	var rect := {}
	for field in RECT_FIELDS: rect[field] = int(get_node("%" + RECT_FIELDS[field]).value)
	record["pictureRect"] = rect
	return record


func draft_names() -> Dictionary:
	return {"availableName": %AvailableName.text, "unavailableName": %UnavailableName.text}


func draft_params() -> Dictionary:
	var params := {"expectedRevision": _revision, "playerMap": draft_record()}
	if int(_document.get("nativeId", 20)) < 20: params["names"] = draft_names()
	return params


func draft_token() -> Dictionary:
	return {"generation": _document_generation, "identity": _document.get("identity", ""), "slot": _selected_slot, "revision": _revision, "record": draft_record(), "names": draft_names()}


func has_unapplied_changes() -> bool:
	if _document.is_empty(): return false
	var equal = preload("res://src/document_value_equality.gd")
	return not equal.equal(draft_record(), _document) or (int(_document.nativeId) < 20 and not equal.equal(draft_names(), {"availableName": _names.get("availableName", ""), "unavailableName": _names.get("unavailableName", "")}))


func draft_changed() -> void:
	if _binding or _locked or _document.is_empty(): return
	_valid = false
	_preview_current = false
	_set_status("Draft · checking fields…")
	%DisplayMode.select(_display_index())
	_selectors.cancel(); %PreviewReason.text = "Draft preview refreshing…"; %PreviewReason.show()
	$DraftDelay.start(); _refresh_actions()


func accept_validation(result: Dictionary) -> void:
	_valid = result.get("valid", false)
	_set_status(str(result.get("error", "")) if not _valid else "")
	var counts: Array = []
	for key in ["noteBytes", "availableNameBytes", "unavailableNameBytes"]:
		var value: Variant = result.get(key)
		counts.append("Has characters Realmz cannot store" if value == null else "%d of 255 characters" % int(value))
	%TextByteCounts.text = "Length · note %s · names %s and %s" % counts
	%NoteCount.text = counts[0]; %AvailableNameCount.text = counts[1]; %UnavailableNameCount.text = counts[2]
	_refresh_actions()


func accept_preview(response: Dictionary) -> void:
	_preview_current = response.get("ok", false)
	_preview_geometry = _marker_geometry() if _preview_current else {}
	%PreviewReason.text = %PlayerMapPreview.receive(response)
	%PreviewReason.visible = not %PreviewReason.text.is_empty()
	var is_text: bool = response.get("ok", false) and response.result.get("mode") == "scrolling-text"
	%TextPreview.visible = is_text
	%TextPreview.text = str(response.result.resource.get("text", "")) if is_text else ""
	%PreviewGutter.visible = not is_text
	_source_name = _preview_source_name(response); _source_key = _source_identity()
	_present_marker_icon()
	_refresh_actions()


func _preview_source_name(response: Dictionary) -> String:
	if not response.get("ok", false): return ""
	if response.result.has("mapIdentity"): return controller.map_name(str(response.result.mapIdentity)) if controller != null and controller.has_method("map_name") else ""
	var resource: Variant = response.result.get("resource")
	return str(resource.get("choice", {}).get("label", "")) if resource is Dictionary else ""


func set_interaction(locked: bool) -> void:
	_locked = locked
	for name in NUMBER_FIELDS.values() + RECT_FIELDS.values() + ["MarkerIcon", "MarkerX", "MarkerY"]: get_node("%" + name).editable = not locked and not _recovery and not _document.is_empty()
	for field in [%AvailableName, %UnavailableName]: field.editable = not locked and not _recovery and int(_document.get("nativeId", 20)) < 20
	%PlayerMapNote.editable = not locked and not _recovery and not _document.is_empty()
	%PlayerMapDungeon.disabled = locked or _recovery or _document.is_empty()
	_refresh_actions()


func _refresh_actions() -> void:
	if not is_node_ready(): return
	var disabled := _locked or _recovery or _document.is_empty()
	%NewPlayerMap.disabled = _locked or _recovery or has_unapplied_changes() or not _new_available
	for field in [%DisplayMode, %MarkerSlot, %ChooseMarker, %ChooseTarget, %ChooseDungeonTarget, %ChoosePicture, %ChooseText, %ClearMarker, %RefreshPreview]: field.disabled = disabled
	%ApplyPlayerMap.disabled = disabled or not _valid or not has_unapplied_changes()
	%DiscardPlayerMap.disabled = disabled or not has_unapplied_changes()
	%ResolvePlayerMap.visible = _recovery; %ResolvePlayerMap.disabled = _locked
	_refresh_marker_paint()
	%OpenPlayerMapTarget.disabled = disabled or _mode() == 2
	%OpenPlayerMapText.disabled = disabled or has_unapplied_changes() or int(_document.get("show", 0)) >= 0
	%PreviewPlayerMapPicture.disabled = disabled or int(%PlayerMapPictureId.value) == 0
	%PlayerMapDirty.text = "● Unapplied changes" if has_unapplied_changes() else "No unapplied changes"
	_present_source()
	for field in [%AvailableName, %UnavailableName]: field.tooltip_text = "Menu names are unavailable for imported extra rows outside slots 0–19." if int(_document.get("nativeId", 20)) >= 20 else "255 MacRoman bytes maximum."


func show_result(response: Dictionary) -> void:
	if response.get("outcomeUnknown", false) or response.has("viewRefreshError"):
		_recovery = true
		set_interaction(false)
	_set_status(str(response.get("viewRefreshError", response.get("error", "Player Map saved."))))


func acknowledge_saved(record: Dictionary, names: Dictionary, revision: int) -> void:
	_document = _typed_record(record); _document["authored"] = true
	_names.merge(names, true); _revision = revision


func unlock_recovery() -> void:
	_recovery = false; set_interaction(false)


func restore_draft_token(token: Dictionary) -> void:
	var saved := _document.duplicate(true); var names := _names.duplicate(true)
	set_document({"playerMap": token.record, "names": token.names, "revision": _revision})
	_document = saved; _names = names
	draft_changed()


func commit_selected() -> void:
	if not %ApplyPlayerMap.disabled and commit_handler.is_valid(): await commit_handler.call(draft_record(), draft_names())


func discard_draft() -> void:
	if _locked or _recovery: return
	set_document({"playerMap": _document, "names": _names, "revision": _revision})
	$DraftDelay.start()


func current_player_map() -> Dictionary: return _document.duplicate(true)
func record_count() -> int: return _summaries.size()
func applied_scrolling_text_resource_id() -> int: return int(_document.get("show", 0)) if int(_document.get("show", 0)) < 0 else 0
func read_state() -> Dictionary: return {"identity": _document.get("identity", ""), "query": %PlayerMapSearch.text}
func applied_revision() -> int: return _revision
func can_edit() -> bool: return not _locked and not _recovery and not _document.is_empty()
func target_identity() -> String: return ("dungeon:" if %PlayerMapDungeon.button_pressed else "land:") + str(int(%PlayerMapLevel.value))
func _mode() -> int: return 2 if int(%PlayerMapShow.value) < 0 else 1 if int(%PlayerMapPictureId.value) != 0 else 0
func _display_index() -> int: return (1 if %PlayerMapDungeon.button_pressed else 0) if _mode() == 0 else _mode() + 1
func _source_identity() -> String: return "%d %s %d %d" % [_mode(), target_identity(), int(%PlayerMapPictureId.value), int(%PlayerMapShow.value)]


# The status line reports drafts and errors only; a saved record needs no banner.
func _set_status(text: String) -> void:
	%PlayerMapStatus.text = text
	%PlayerMapStatus.visible = not text.is_empty() and not _document.is_empty()


func _select_marker(slot: int) -> void:
	_selected_slot = slot; _selectors.cancel(); _bind_marker()
	%PlayerMapPreview.cancel_pointer(); _refresh_marker_paint()
	if can_edit(): $DraftDelay.start()


func _bind_marker() -> void:
	var marker: Dictionary = _markers[_selected_slot] if _selected_slot < _markers.size() else {}
	_binding = true
	%MarkerIcon.value = int(marker.get("iconId", 0)); %MarkerX.value = int(marker.get("x", 0)); %MarkerY.value = int(marker.get("y", 0))
	_binding = false
	_present_marker_icon()


# The marker reads as its icon and name; the raw ID stays under Developer details.
func _present_marker_icon() -> void:
	var icon := int(%MarkerIcon.value)
	var shown: Dictionary = %PlayerMapPreview.marker_icon(icon)
	%MarkerIconSwatch.texture = shown.get("texture")
	%MarkerIconName.text = "No icon" if icon == 0 else str(shown.get("label", "")) if not str(shown.get("label", "")).is_empty() else "Chosen icon · preview pending"
	# The name hugs its text so Choose icon… follows it; long names clip at 180.
	var font: Font = %MarkerIconName.get_theme_font("font")
	%MarkerIconName.custom_minimum_size.x = minf(180.0, font.get_string_size(%MarkerIconName.text, HORIZONTAL_ALIGNMENT_LEFT, -1, %MarkerIconName.get_theme_font_size("font_size")).x + 2.0)


func _change_marker(_value: float) -> void:
	if _binding or not can_edit() or _selected_slot >= _markers.size(): return
	_markers[_selected_slot] = {"iconId": int(%MarkerIcon.value), "x": int(%MarkerX.value), "y": int(%MarkerY.value)}
	_present_marker_icon()
	draft_changed()


func _clear_marker() -> void:
	if not can_edit() or _selected_slot >= _markers.size(): return
	stop_marker_paint()
	_markers[_selected_slot] = {"iconId": 0, "x": 0, "y": 0}; _bind_marker(); draft_changed()


func _place_marker(cell: Vector2i) -> void:
	if not %PlayerMapPreview.placing or _selected_slot >= _markers.size(): return
	if int(_markers[_selected_slot].x) == cell.x and int(_markers[_selected_slot].y) == cell.y: return
	_markers[_selected_slot]["x"] = cell.x; _markers[_selected_slot]["y"] = cell.y
	%PlayerMapPreview.move_marker(_selected_slot, cell)
	_bind_marker(); draft_changed()


func arm_marker_paint() -> void:
	if not can_edit() or _mode() != 0 or int(%MarkerIcon.value) == 0: return
	%PlaceMarker.set_pressed_no_signal(true)
	_refresh_marker_paint()


func stop_marker_paint() -> void:
	%PlaceMarker.set_pressed_no_signal(false)
	%PlayerMapPreview.placing = false
	%PlayerMapPreview.cancel_pointer()


func _marker_geometry() -> Dictionary:
	var record := draft_record()
	var geometry := {"generation": _document_generation, "revision": _revision}
	for key in ["startX", "startY", "level", "isDungeon", "iconSize", "pictureId", "show"]: geometry[key] = record.get(key)
	return geometry


func _refresh_marker_paint() -> void:
	var available := can_edit() and _mode() == 0 and int(%MarkerIcon.value) != 0
	if not available: stop_marker_paint()
	var current: bool = not _preview_geometry.is_empty() and _preview_geometry == _marker_geometry() and not %PlayerMapPreview.projection.is_empty()
	%PlaceMarker.disabled = not available or not current
	%PlayerMapPreview.placing = available and current and %PlaceMarker.button_pressed
	if not %PlayerMapPreview.placing: %PlayerMapPreview.cancel_pointer()
	%PlaceMarker.tooltip_text = "Choose an icon first" if int(%MarkerIcon.value) == 0 else "Painting is available on a current terrain crop."


# Source choices name the crop kind; the raw dungeon flag stays under Developer details.
# Source shows the requested kind while its picker or confirmation is open; the draft
# changes only when a choice is accepted, and Source reverts when it is cancelled.
func _request_mode(index: int) -> void:
	if not can_edit() or index == _display_index():
		%DisplayMode.select(_display_index())
		return
	if index < 2 and _mode() == 0:
		_selectors.choose_map("dungeon" if index == 1 else "land")
		return
	_pending_mode = index
	%DisplayMode.select(index)
	$ModeConfirmation.dialog_text = ["Land map crop sets Picture ID to 0 and Show to 1, then asks for the Land map.", "Dungeon crop sets Picture ID to 0 and Show to 1, then asks for the dungeon.", "Picture sets Show to 1. Choose an exact nonzero PICT before applying.", "Scrolling TEXT requires an exact negative TEXT ID. Choose it after confirmation."][index] + " Other crop, marker and note values remain retained."
	$ModeConfirmation.popup_centered()


func _accept_mode() -> void:
	if not can_edit(): return
	if _pending_mode < 2: _selectors.choose_map("dungeon" if _pending_mode == 1 else "land", true)
	elif _pending_mode == 2: _selectors.choose_resource("picture", %ChoosePicture, true)
	else: _selectors.choose_resource("scrollingText", %ChooseText)
	%DisplayMode.select(_pending_mode)
	_pending_mode = -1


func _cancel_mode() -> void:
	_pending_mode = -1; %DisplayMode.select(_display_index()); %DisplayMode.grab_focus()


func _picker_closed(picker: Window) -> void:
	if not picker.visible and not _document.is_empty(): %DisplayMode.select(_display_index())


func _zoom(delta: float) -> void:
	_layout.zoom_by(delta)


# The display mode decides which source picker and route action apply.
func _present_source() -> void:
	var mode := _mode()
	var dungeon: bool = %PlayerMapDungeon.button_pressed
	%ChooseTarget.visible = mode == 0 and not dungeon
	%ChooseDungeonTarget.visible = mode == 0 and dungeon
	%ChoosePicture.visible = mode == 1
	%ChooseText.visible = mode == 2
	%OpenPlayerMapTarget.visible = mode == 0
	%PreviewPlayerMapPicture.visible = mode == 1
	%OpenPlayerMapText.visible = mode == 2
	var source: String = ["%s %d" % ["Dungeon" if dungeon else "Land", int(%PlayerMapLevel.value)], "Picture", "Scrolling text"][mode]
	if _source_identity() != _source_key: _source_name = ""
	if not _source_name.is_empty(): source += " · " + _source_name
	%SourceSummary.text = ["Shows %s, cropped from the top-left cell below.", "Shows %s.", "Shows %s."][mode] % source


func catalog_identity(records: Array, preferred := "") -> String:
	var selected := preferred if not preferred.is_empty() else str(_document.get("identity", ""))
	if records.any(func(record): return str(record.identity) == selected): return selected
	return str(records[0].identity) if not records.is_empty() else ""


func restore_catalog_selection() -> void:
	for index in %PlayerMapRecordList.item_count:
		if str(%PlayerMapRecordList.get_item_metadata(index)) == str(_document.get("identity", "")): %PlayerMapRecordList.select(index); return


func _render_list() -> void:
	var scroll: float = %PlayerMapRecordList.get_v_scroll_bar().value
	%PlayerMapRecordList.clear()
	var needle: String = %PlayerMapSearch.text.strip_edges().to_lower()
	for row: Dictionary in _summaries:
		var search := "%s %s %s %s %s %s" % [row.get("nativeId", 0), row.get("name", ""), row.get("unavailableName", ""), row.get("note", ""), row.get("mode", ""), row.get("target", "")]
		if not needle.is_empty() and not search.to_lower().contains(needle): continue
		%PlayerMapRecordList.add_item("%d · %s" % [int(row.get("nativeId", 0)), str(row.get("name", "Unnamed"))])
		var index: int = %PlayerMapRecordList.item_count - 1
		%PlayerMapRecordList.set_item_metadata(index, str(row.identity)); %PlayerMapRecordList.set_item_tooltip(index, search)
	restore_catalog_selection(); %PlayerMapRecordList.get_v_scroll_bar().set_deferred("value", scroll)


var _references: Array = []
var _uses_offset := 0

func _render_links(result: Dictionary) -> void:
	set_uses(result.get("usedBy", {}))


func set_uses(page: Dictionary) -> void:
	_references = page.get("items", []).duplicate(true)
	_uses_offset = int(page.get("offset", 0))
	%UsesPrevious.disabled = _uses_offset == 0
	%UsesNext.disabled = not page.get("truncated", false)
	%UsesNext.get_parent().visible = _uses_offset > 0 or page.get("truncated", false)
	%Links.clear()
	if page.has("unavailableReason"):
		%UsesPrevious.disabled = true; %UsesNext.disabled = true
		%Links.append_text("Used By unavailable · " + str(page.unavailableReason) + "\n[url=retry-uses]Retry caller lookup[/url]\n")
		_layout.set_callers(false)
		return
	%Links.append_text("Used by %d script steps\n" % int(page.get("total", 0)) if int(page.get("total", 0)) > 0 else "No script step shows this map yet. A Show Player Map step gives it to the party.\n")
	for index in _references.size():
		var row: Dictionary = _references[index]
		%Links.append_text("[url=%d]%s · %s[/url]\n" % [index, row.get("source", "Caller"), row.get("field", "")])
	_layout.set_callers(not _references.is_empty())


func focus_media_field(field: String) -> void:
	var target: Control = %ChoosePicture if field == "picture" else %ChooseText if field == "scrollingText" else %ChooseMarker
	target.grab_focus()


func focus_source(_identity: String, _slot: int, field: String) -> bool:
	if field.begins_with("markers["):
		_select_marker(clampi(int(field.get_slice("[", 1).get_slice("]", 0)), 0, 9)); %MarkerSlot.select(_selected_slot)
		focus_media_field(field); return true
	if field == "level": %ChooseTarget.grab_focus(); return true
	if field in ["picture", "scrollingText"]: focus_media_field(field); return true
	return false


func read_navigation_state() -> Dictionary:
	var focus := get_viewport().gui_get_focus_owner()
	return {"identity": _document.get("identity", ""), "query": %PlayerMapSearch.text, "slot": _selected_slot,
		"listScroll": %PlayerMapRecordList.get_v_scroll_bar().value, "scroll": %PlayerMapDetailScroll.scroll_vertical,
		"focus": str(get_path_to(focus)) if focus != null and is_ancestor_of(focus) else ""}


func restore_navigation_state(state: Dictionary) -> bool:
	if str(state.get("identity", "")) != str(_document.get("identity", "")) and controller != null:
		var response: Dictionary = await controller.open_record(str(state.identity))
		if not response.get("ok", false): return false
	%PlayerMapSearch.text = str(state.get("query", "")); _select_marker(int(state.get("slot", 0))); %MarkerSlot.select(_selected_slot)
	%PlayerMapRecordList.get_v_scroll_bar().set_deferred("value", float(state.get("listScroll", 0)))
	%PlayerMapDetailScroll.set_deferred("scroll_vertical", int(state.get("scroll", 0)))
	var focus := get_node_or_null(str(state.get("focus", ""))) as Control
	if focus != null and focus.is_visible_in_tree(): focus.call_deferred("grab_focus")
	return true


# With no record open the detail column explains Player Maps instead of an empty form.
func _present_empty() -> void:
	var empty := _document.is_empty()
	%PlayerMapEmpty.visible = empty
	# With no records the empty state owns the only New; the browser has nothing to list.
	%PlayerMapWorkbench/Browser.visible = not _summaries.is_empty()
	%EmptyNew.visible = _summaries.is_empty()
	for name in ["Panes", "Footer"]: %PlayerMapWorkbench/Detail.get_node(name).visible = not empty
	%PlayerMapIdentity.visible = not empty
	%PlayerMapStatus.visible = not empty and not %PlayerMapStatus.text.is_empty()
	%EmptyNew.disabled = %NewPlayerMap.disabled
	%PlayerMapWorkbench/Detail/PlayerMapEmpty/Body/EmptyTitle.text = "No Player Maps yet" if _summaries.is_empty() else "Choose a Player Map"
