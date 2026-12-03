extends ProvidenceScenarioSectionEditor

var _map_identity := ""
var _map_label := ""
var _picker: Window
var _searching := false
var _pending_search: Dictionary = {}
var _map_resolves := false
var _rule_dialog: Window
var _rule_operations: ProvidenceEditorOperation
var _rule_read_bridge: Callable
var _rule_controller := preload("res://src/classic_rule_selection_controller.gd").new()


func _ready() -> void:
	_picker = preload("res://src/scenario_map_picker.tscn").instantiate()
	add_child(_picker)
	_picker.search_requested.connect(_search_maps)
	_picker.accepted.connect(_accept_map)
	find_child("ChooseStartupLand", true, false).pressed.connect(_choose_map)
	find_child("MakeStartupMapCurrent", true, false).pressed.connect(func(): if not _map_identity.is_empty(): map_open_requested.emit(_map_identity))
	_locator().picked.connect(_place_start)
	find_child("Columns", true, false).resized.connect(_fit_locator)
	# Problems that appear or clear change what the form needs without always resizing it.
	find_child("Form", true, false).minimum_size_changed.connect(_fit_locator)
	find_child("Form", true, false).resized.connect(_fit_locator)
	_locator().resized.connect(func(): _locator().custom_minimum_size.y = maxf(288.0, _locator().size.x))
	for name in ["StartupX", "StartupY"]: text_field(name).text_changed.connect(func(_text: String): _refresh_locator())
	_rule_dialog = preload("res://src/classic_rule_selection_dialog.tscn").instantiate()
	add_child(_rule_dialog)
	find_child("ClassicRuleSource", true, false).pressed.connect(_rule_controller.open)
	visibility_changed.connect(func(): if not is_visible_in_tree(): _rule_controller.teardown())
	super._ready()
	if _rule_operations != null: _rule_controller.initialize(self, _rule_dialog, _rule_operations, _rule_read_bridge)


func configure_operations(operations: ProvidenceEditorOperation, read_bridge: Callable) -> void:
	super.configure_operations(operations, read_bridge)
	_rule_operations = operations
	_rule_read_bridge = read_bridge
	if is_instance_valid(_rule_dialog): _rule_controller.initialize(self, _rule_dialog, operations, read_bridge)


func configure_authoring(accept_draft: Callable) -> void:
	super.configure_authoring(accept_draft)
	_rule_controller.configure_authoring(accept_draft)


func draft_changed() -> void:
	super.draft_changed()
	set_extra_interaction(can_edit())

func editing_nodes() -> Array:
	return [text_field("ScenarioName"), text_field("MarkerFile"), text_field("RecommendedLevel"),
		text_field("MaximumLevel"), text_field("CreatorUserCheck"), text_field("StartupX"), text_field("StartupY")]


func render_projection(result: Dictionary) -> void:
	_rule_controller.has_receipt()
	var startup: Dictionary = result.get("startup", {})
	var location: Dictionary = result.get("startLocation", {}) if result.get("startLocation") is Dictionary else {}
	var coordinate: Dictionary = location.get("coordinate", {})
	for pair in [["ScenarioName", "name"], ["MarkerFile", "markerFilename"], ["CreatorUserCheck", "creatorUserCheck"]]:
		text_field(pair[0]).text = str(startup.get(pair[1], ""))
	text_field("RecommendedLevel").text = str(int(startup.get("recommendedPartyLevels", 0)))
	text_field("MaximumLevel").text = str(int(startup.get("maximumPartyLevels", 0)))
	text_field("StartupX").text = str(int(coordinate.get("x", 0)))
	text_field("StartupY").text = str(int(coordinate.get("y", 0)))
	_map_identity = str(location.get("map", ""))
	_map_label = _map_identity.replace("land:", "Land ")
	_map_resolves = bool(result.get("startMapResolves", false))
	_refresh_map()
	_load_map_preview.call_deferred()
	find_child("SourceEvidence", true, false).text = str(result.get("source", "No retained startup source."))


func integer_limits() -> Dictionary:
	return {"RecommendedLevel": [0, 2147483647], "MaximumLevel": [0, 2147483647], "StartupX": [0, 89], "StartupY": [0, 89]}


func text_limits() -> Dictionary:
	return {"ScenarioName": 255, "MarkerFile": 255, "CreatorUserCheck": 255}


# Mirrors providence-core validate_marker_filename: the marker may not take another native file's name.
const RESERVED_MARKERS := ["scenario", "scenario.rsrc", "layout", "global", "text", "custom 1 music", "custom 2 music", "custom 3 music"]


func extra_field_problems() -> Array:
	var problems: Array = []
	if text_field("ScenarioName").text.strip_edges().is_empty():
		problems.append({"field": "ScenarioName", "message": "Scenario name can't be empty."})
	var marker := text_field("MarkerFile").text.to_lower()
	if marker.is_empty():
		problems.append({"field": "MarkerFile", "message": "Marker filename can't be empty."})
	elif marker in RESERVED_MARKERS or marker.begins_with("data "):
		problems.append({"field": "MarkerFile", "message": "Marker filename can't be a Classic file name such as Scenario or Global."})
	elif not _portable_marker(text_field("MarkerFile").text):
		problems.append({"field": "MarkerFile", "message": "Marker filename can't use < > : \" / \\ | ? * or end with a space or period."})
	return problems


# Mirrors providence-core validate_scenario_name: the marker must be one portable file name.
func _portable_marker(marker: String) -> bool:
	if marker in [".", ".."] or marker.ends_with(" ") or marker.ends_with("."): return false
	for character in marker:
		var code := character.unicode_at(0)
		# Control characters, including U+0080-U+009F, which the core also rejects.
		if code < 32 or (code >= 127 and code <= 159) or character in "<>:\"/\\|?*": return false
	return true


func draft_params() -> Dictionary:
	var values := {}
	for pair in [["RecommendedLevel", 2147483647], ["MaximumLevel", 2147483647], ["StartupX", 89], ["StartupY", 89]]:
		var checked := integer_field(pair[0], pair[1])
		if checked.has("localError"): return checked
		values[pair[0]] = checked.value
	if _map_identity.is_empty(): return {"localError": "Choose a startup land map first."}
	return {"startup": {"name": text_field("ScenarioName").text, "markerFilename": text_field("MarkerFile").text,
		"creatorUserCheck": text_field("CreatorUserCheck").text, "recommendedPartyLevels": values.RecommendedLevel,
		"maximumPartyLevels": values.MaximumLevel,
		"startLocation": {"map": _map_identity, "coordinate": {"x": values.StartupX, "y": values.StartupY}}}}


func extra_draft_token() -> Dictionary:
	return {"map": _map_identity}


func clear_extra_state() -> void:
	_rule_controller.teardown()
	_map_identity = ""
	_map_label = ""
	_map_resolves = false
	_pending_search.clear()
	if is_instance_valid(_picker): _picker.cancel(false)
	_refresh_map()


func _refresh_map() -> void:
	find_child("ChooseStartupLand", true, false).text = (_map_label + "  · Change…") if not _map_identity.is_empty() else "Choose land map…"
	find_child("MakeStartupMapCurrent", true, false).disabled = _map_identity.is_empty() or not _map_resolves
	_refresh_locator()


# Reads the startup map's name and thumbnail so the start is chosen on visible terrain.
func _load_map_preview() -> void:
	var identity := _map_identity
	_locator().background = null
	if identity.is_empty() or not _map_resolves or controller == null: return
	var catalog := await _read_when_idle("map.catalog", {"offset": 0, "limit": 64, "levelType": "land", "currentIdentity": identity, "seekCurrent": true})
	if identity != _map_identity: return
	for item: Dictionary in catalog.get("result", {}).get("items", []):
		if str(item.get("identity", "")) == identity and not str(item.get("name", "")).strip_edges().is_empty():
			_map_label = "%s · %s" % [identity.replace("land:", "Land "), str(item.name)]
			_refresh_map()
	var thumbnail := await _read_when_idle("map.thumbnail", {"identity": identity, "expectedRevision": applied_revision()})
	if identity != _map_identity or not thumbnail.get("ok", false) or not thumbnail.result.get("available", false): return
	var image := Image.new()
	if image.load_png_from_buffer(Marshalls.base64_to_raw(str(thumbnail.result.base64))) == OK:
		_locator().background = ImageTexture.create_from_image(image)


func _read_when_idle(method: String, params: Dictionary) -> Dictionary:
	for _attempt in 120:
		var response: Dictionary = await controller.query(method, params)
		if not response.get("busy", false): return response
		await get_tree().process_frame
	return {"ok": false}


func _locator() -> Control:
	return find_child("StartLocator", true, false) as Control


# The start grid takes the free width beside the form and stays square: at most 640 px, and its
# card (grid plus caption, help and link) no taller than the form beside it, so short windows do
# not scroll; never under 320.
func _fit_locator() -> void:
	var columns: Control = find_child("Columns", true, false)
	var form: Control = columns.get_node("Form")
	var card: Control = find_child("LocatorCard", true, false)
	var overhead := card.get_combined_minimum_size().y - _locator().get_combined_minimum_size().y
	# The form stretches to the row (which the card sets), so measure what it needs, not its size.
	var side := clampf(form.get_combined_minimum_size().y - overhead, 320.0, 640.0)
	preload("res://src/width_cap.gd").fit(columns.get_node("ColumnSpacer"), columns.size.x - form.size.x - 12.0, side)


func _refresh_locator() -> void:
	var x := text_field("StartupX").text.strip_edges()
	var y := text_field("StartupY").text.strip_edges()
	var valid := x.is_valid_int() and y.is_valid_int()
	_locator().show_coordinate(int(x) if valid else -1, int(y) if valid else -1)
	var place := _map_label if not _map_identity.is_empty() else "No startup land"
	var caption := "%s · x %s, y %s" % [place, x, y] if valid else place + " · enter X and Y"
	if valid and not (int(x) >= 0 and int(x) <= 89): caption = "x %s is outside the map" % x
	elif valid and not (int(y) >= 0 and int(y) <= 89): caption = "y %s is outside the map" % y
	find_child("LocatorCaption", true, false).text = caption


func _place_start(x: int, y: int) -> void:
	if not can_edit(): return
	text_field("StartupX").text = str(x)
	text_field("StartupY").text = str(y)
	_refresh_locator()
	draft_changed()


func _choose_map() -> void:
	if not can_edit(): return
	_picker.begin({"destination": "Scenario · Startup · Land", "current": _map_identity,
		"revision": applied_revision(), "token": draft_token()}, find_child("ChooseStartupLand", true, false))


func _search_maps(query: Dictionary, generation: int) -> void:
	query["currentIdentity"] = _map_identity
	query["seekCurrent"] = int(query.offset) == 0 and str(query.query).is_empty()
	_pending_search = {"query": query.duplicate(true), "generation": generation}
	if _searching: return
	_searching = true
	while not _pending_search.is_empty() and _picker.visible:
		var pending := _pending_search.duplicate(true)
		_pending_search.clear()
		var response := await controller.query("map.catalog", pending.query)
		if response.get("busy", false):
			if _pending_search.is_empty(): _pending_search = pending
			await get_tree().process_frame
			continue
		_picker.receive_page(response, int(pending.generation))
	_searching = false


func _accept_map(identity: String, context: Dictionary) -> void:
	if applied.is_empty() or context.get("revision") != applied_revision() or context.get("token") != draft_token(): return
	if identity == _map_identity: return
	_map_identity = identity
	_map_label = identity.replace("land:", "Land ")
	_map_resolves = true
	_refresh_map()
	_load_map_preview.call_deferred()
	draft_changed()


func set_extra_interaction(enabled: bool) -> void:
	_locator().editable = enabled
	find_child("ChooseStartupLand", true, false).disabled = not enabled
	find_child("MakeStartupMapCurrent", true, false).disabled = not enabled or _map_identity.is_empty() or not _map_resolves
	var imported := bool(applied.get("startup", {}).get("imported", false))
	var dirty := has_unapplied_changes()
	var receipt: bool = _rule_controller.has_receipt()
	# A fresh scenario uses its authored rules, so the Classic rule source only appears where it can apply.
	find_child("RulesField", true, false).visible = imported or receipt
	find_child("ClassicRuleSource", true, false).disabled = (not enabled and not receipt) or not imported or dirty
	find_child("ClassicRuleReason", true, false).text = "Apply or discard Startup before changing Classic rules." if dirty else (
		"Classic rule source applies to imported scenarios. New scenarios use their authored rules." if not imported else "")


func restore_extra_draft(token: Dictionary) -> void:
	_map_identity = str(token.get("map", _map_identity))
	_map_label = _map_identity.replace("land:", "Land ")
	_refresh_map()
