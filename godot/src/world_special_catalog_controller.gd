extends RefCounted

signal failed(message: String)
signal projection_applied(projection: Dictionary)

const MAX_TILES := 1024

var _view: Control
var _workspace
var _operations: ProvidenceEditorOperation
var _bridge: RefCounted
var _navigate: Callable
var _generation := 0
var _query_sequence := 0
var _preview_sequence := 0
var _revision := -1
var _origin := ""
var _pending_read := false


func initialize(view: Control, workspace, operations: ProvidenceEditorOperation, navigate: Callable) -> void:
	_view = view
	_workspace = workspace
	_operations = operations
	_navigate = navigate
	view.query_requested.connect(_query)
	view.preview_requested.connect(_preview)
	view.placement_requested.connect(_place)
	view.reference_requested.connect(_open_reference)
	view.uses_requested.connect(_uses)
	view.use_open_requested.connect(_open_use)
	view.import_requested.connect(_import)
	view.recovery_requested.connect(check_connection)
	view.destination_change_requested.connect(workspace.focus_map_chooser)
	view.destination_use_requested.connect(workspace.choose_tool_map)
	view.visibility_changed.connect(_visibility_changed)
	workspace.document.catalog_changed.connect(_maps_changed)


func attach_session(bridge: RefCounted) -> void:
	_generation += 1
	_query_sequence += 1
	_preview_sequence += 1
	_bridge = bridge
	_revision = -1
	_origin = ""
	_pending_read = false
	if is_instance_valid(_view): _view.clear_preview()


func _visibility_changed() -> void:
	_query_sequence += 1
	_preview_sequence += 1
	# Tab presentation must finish before taking the shared operation lease.
	if _view.is_visible_in_tree(): call_deferred("_query",0)


# The single-Land-map choice needs the map list, which may arrive after the route opens.
func _maps_changed(_maps: Array) -> void:
	if _view.is_visible_in_tree() and _workspace.document.identity.is_empty() and not _only_land_map().is_empty(): _query(0)


func _current(generation: int) -> bool:
	return _bridge!=null and generation==_generation and _view.is_visible_in_tree()


func _query(offset: int) -> void:
	if _pending_read: return
	_view.set_loading()
	_query_sequence += 1
	var sequence := _query_sequence
	var generation := _generation
	while _operations.busy and _current(generation): await _view.get_tree().process_frame
	if not _current(generation) or sequence!=_query_sequence: return
	# With one Land map and no open map there is nothing to choose: open it first so the gallery is read once.
	# An open dungeon stays open; the destination line asks for a Land map instead.
	var only_land := _only_land_map()
	if _workspace.document.identity.is_empty() and not only_land.is_empty():
		await _workspace.document.load_map(only_land)
		while _operations.busy and _current(generation): await _view.get_tree().process_frame
		if not _current(generation) or sequence!=_query_sequence: return
	_origin = _workspace.document.identity
	_revision = int(_workspace.paint_context().revision)
	var map: Dictionary = {}
	for row: Dictionary in _workspace.document.maps:
		if row.identity==_origin: map=row
	_view.set_destination(_map_label(map), _destination_available(), _open_dungeon_label(map), _suggested_land())
	var params := {"expectedRevision":_revision,"query":_view.query(offset)}
	var response := await _operations.run_workflow(_bridge,"Browse world artwork",_request_all_pages.bind(params),null,true)
	if not _current(generation) or sequence!=_query_sequence: return
	if response.get("ok",false):
		_view.get_node("%SpecialRecover").hide()
		_view.present_page(response.result)
		_workspace.status_changed.emit(_loaded_message(map, params.query, (response.result.page.items as Array).size()))
	else: _failure(response)


# The status names an open dungeon first; otherwise it counts the whole gallery or a search.
func _loaded_message(map: Dictionary, query: Dictionary, count: int) -> String:
	if not _open_dungeon_label(map).is_empty(): return "%s is open" % _map_label(map)
	var unfiltered: bool = str(query.search).is_empty() and query.ownership == "all" and int(query.offset) == 0
	return "%d special tiles loaded" % count if unfiltered else "%d matching special tile%s" % [count, "" if count == 1 else "s"]


func _preview(choice: Dictionary) -> void:
	_preview_sequence += 1
	var sequence := _preview_sequence
	var generation := _generation
	while _operations.busy and _current(generation): await _view.get_tree().process_frame
	if not _current(generation) or sequence!=_preview_sequence or _pending_read: return
	var params := {"expectedRevision":_revision,"resourceId":int(choice.value)}
	var response := await _operations.run_workflow(_bridge,"Inspect world artwork",func(operation):
		var preview: Dictionary = await operation.request("special-art.preview",params)
		if not preview.get("ok",false): return preview
		var uses: Dictionary = await operation.request("special-art.uses",params)
		if not uses.get("ok",false): return uses
		preview.uses = uses.result
		return preview,null,true)
	if not _current(generation) or sequence!=_preview_sequence: return
	if not response.get("ok",false): _failure(response); return
	_view.present_preview(choice,response,response.get("uses",{}))
	_workspace.status_changed.emit("Special tile %d selected" % absi(int(choice.value)))


func _uses(offset: int) -> void:
	var choice: Dictionary = _view.selected_choice()
	var generation := _generation
	if choice.is_empty() or _pending_read or _operations.busy: return
	var response := await _operations.run_workflow(_bridge,"Read artwork placements",
		_request.bind("special-art.uses",{"expectedRevision":_revision,"resourceId":int(choice.value),"offset":offset}),null,true)
	if not _current(generation) or _view.selected_choice().get("identity")!=choice.identity: return
	if response.get("ok",false): _view.present_uses(response.result)
	else: _failure(response)


# The gallery is one scrolling list; the catalog serves at most 128 rows a request, so read each page in turn.
func _request_all_pages(operation: ProvidenceEditorOperation, params: Dictionary) -> Dictionary:
	var merged: Dictionary = {}
	while true:
		params.query.offset = merged.result.page.items.size() if not merged.is_empty() else 0
		var response := await operation.request("monster-reference.list", params)
		if not response.get("ok", false): return response
		if merged.is_empty(): merged = response
		else:
			merged.result.page.items.append_array(response.result.page.items)
			merged.result.get_or_add("specialThumbnails", []).append_array(response.result.get("specialThumbnails", []))
		var loaded: int = merged.result.page.items.size()
		if response.result.page.items.is_empty() or loaded >= int(response.result.page.total) or loaded >= MAX_TILES: return merged
	return merged


func _request(operation: ProvidenceEditorOperation, method: String, params: Dictionary) -> Dictionary:
	return await operation.request(method,params)


# With a single Land map there is nothing to choose, so painting goes there.
func _only_land_map() -> String:
	var lands: Array = _workspace.document.maps.filter(func(row): return str(row.get("levelType", "land")) == "land")
	return str(lands[0].identity) if lands.size() == 1 else ""


func _map_label(map: Dictionary) -> String:
	return "" if map.is_empty() else "%s %d · %s" % ["Dungeon" if str(map.get("levelType", "land")) == "dungeon" else "Land", int(map.get("nativeIndex", 0)), str(map.get("name", ""))]


func _open_dungeon_label(map: Dictionary) -> String:
	return "Dungeon %d" % int(map.get("nativeIndex", 0)) if _workspace.document.is_dungeon and not map.is_empty() else ""


# With a dungeon open and one Land map, the destination line offers that map directly.
func _suggested_land() -> Dictionary:
	var only := _only_land_map()
	for row: Dictionary in _workspace.document.maps:
		if row.identity == only: return {"identity": only, "label": _map_label(row)}
	return {}


func _destination_available() -> bool:
	return not _origin.is_empty() and _origin==_workspace.document.identity and not _workspace.document.is_dungeon


func choose_destination(identity: String) -> void:
	if identity == _workspace.document.identity: return
	var generation := _generation
	if _operations.busy: _view.set_destination_pending("Opening the chosen Land map when the current task finishes…")
	while _operations.busy and _current(generation): await _view.get_tree().process_frame
	if not _current(generation) or identity == _workspace.document.identity: return
	var loaded: Dictionary = await _workspace.document.load_map(identity)
	if loaded.get("ok", false) and _view.is_visible_in_tree(): _query(0)


func _place(choice: Dictionary) -> void:
	var generation := _generation
	var origin := _origin
	while _operations.busy and _current(generation): await _view.get_tree().process_frame
	if not _current(generation) or origin!=_origin: return
	if _pending_read or not _destination_available() or _revision!=int(_workspace.paint_context().revision): _query(0); return
	if choice==_view.selected_choice() and choice.get("available",false): await _workspace.use_special_land(choice,_origin)


func _open_reference(choice: Dictionary) -> void:
	var generation := _generation
	while _operations.busy and _current(generation): await _view.get_tree().process_frame
	if not _current(generation): return
	if not _pending_read and choice==_view.selected_choice() and _revision==int(_workspace.paint_context().revision):
		await _workspace.open_special_reference(choice)


func _open_use(use: Dictionary) -> void:
	var generation := _generation
	while _operations.busy and _current(generation): await _view.get_tree().process_frame
	if not _current(generation): return
	if not _pending_read and _revision==int(_workspace.paint_context().revision):
		await _workspace.reveal_coordinate(str(use.identity),int(use.first.x),int(use.first.y))


func _import() -> void:
	await _navigate.call("assets.special-land")


func _failure(response: Dictionary) -> void:
	_pending_read = bool(response.get("outcomeUnknown",false))
	var message := str(response.get("error","Artwork could not load."))
	_view.present_failure(message,_pending_read)
	failed.emit(message)


func check_connection() -> void:
	if not _pending_read or _operations.busy: return
	var generation := _generation
	var response := await _operations.recover_world(_bridge,{})
	if not _current(generation): return
	if not response.get("worldRecoveryConfirmed",false): _failure(response); return
	projection_applied.emit({"revision":response.result.revision,"canUndo":response.result.canUndo,"canRedo":response.result.canRedo,"truncated":true})
	_pending_read = false
	_query(0)


func dispose() -> void:
	attach_session(null)
	_view.visibility_changed.disconnect(_visibility_changed)
	if _workspace.document.catalog_changed.is_connected(_maps_changed): _workspace.document.catalog_changed.disconnect(_maps_changed)
	for source in [_view.query_requested,_view.preview_requested,_view.placement_requested,_view.reference_requested,
			_view.uses_requested,_view.use_open_requested,_view.import_requested,_view.recovery_requested,
			_view.destination_change_requested,_view.destination_use_requested,failed,projection_applied]:
		for connection in source.get_connections(): source.disconnect(connection.callable)
	_workspace = null
	_navigate = Callable()
