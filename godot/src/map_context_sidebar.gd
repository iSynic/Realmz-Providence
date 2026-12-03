class_name ProvidenceMapContextSidebar
extends VBoxContainer

# The Maps tool context panel: an always-visible map list above the tools for
# the open canvas. The list and tool areas share a remembered vertical split.

signal map_selected(identity: String)
# In chooser mode a list click picks a Land map for the open tool instead of opening it.
signal map_chosen(identity: String)
signal create_map_requested(level_type: String)
signal duplicate_map_requested(identity: String)
signal action_points_requested
signal special_tiles_requested
signal tool_selected(mode: String)
signal authoring_tool_requested(tool: String)

@onready var map_count: Label = %MapCount
@onready var search: LineEdit = %MapSearch
@onready var collection: ItemList = %MapCollection
@onready var empty_state: Label = %MapEmptyState
@onready var current_map: Label = %CurrentMap
@onready var current_map_meta: Label = %CurrentMapMeta
@onready var new_land: Button = %NewLand
@onready var new_dungeon: Button = %NewDungeon
@onready var duplicate: Button = %DuplicateMap
@onready var all_filter: Button = %AllMaps
@onready var land_filter: Button = %LandMaps
@onready var dungeon_filter: Button = %DungeonMaps
@onready var select_tool: Button = %SelectTool
@onready var paint_tool: Button = %PaintTool

var _maps: Array = []
var _selected_identity := ""
var _level_filter := "all"
var _editable := false
var _tool_mode := "select"
var _canvas_active := false
var _paint_available := false
var _brush_controls := false
var _chooser := ""
var _chooser_complete := false
const CHOOSER_NOTES := {"layout": "Choose a Land map in the list, then select a layout cell to place it.",
	"special": "Choose the Land map that special tiles are painted on."}
const OPEN_NOTE := "Choose a map in the list to open it in the Land or Dungeon Editor."
const AUTHORING_TOOLS := {"ActionPointsTool":"action-point", "BucketTool":"fill", "WandTool":"wand", "StampTool":"stamp", "PanTool":"pan", "SampleTool":"sample", "EraseTool":"erase", "PaintOptions":"shapes", "SmartTool":"smart", "MagicTool":"magic", "GenerateTool":"generate"}
# Land-only painting tools have no Dungeon meaning, so a Dungeon hides them.
const LAND_ONLY := ["fill", "erase", "shapes", "smart", "magic", "generate"]


func _ready() -> void:
	for node: String in AUTHORING_TOOLS:
		get_node("%" + node).set_meta("available_help", get_node("%" + node).tooltip_text)
		get_node("%" + node).pressed.connect(func(): authoring_tool_requested.emit(AUTHORING_TOOLS[node]))
	_set_level_filter("all")
	_refresh_controls()


func set_maps(maps: Array, selected_identity: String) -> void:
	_maps = maps.duplicate(true)
	if _chooser.is_empty(): _selected_identity = selected_identity
	_apply_filter()
	_refresh_controls()


func set_selected_map(identity: String) -> void:
	if not _chooser.is_empty(): return
	_selected_identity = identity
	_apply_filter()
	_refresh_controls()


func set_editable(editable: bool) -> void:
	_editable = editable
	_refresh_controls()


func present_land_paint(_active: bool, available: bool) -> void:
	_paint_available = available
	_refresh_controls()


func present_world_context(canvas_active: bool) -> void:
	_canvas_active = canvas_active
	%MapToolset.visible = canvas_active
	%MapToolsetHeading.visible = canvas_active
	%CurrentMapPanel.visible = canvas_active and not _brush_controls
	_present_note()
	_refresh_controls()


# Special Land Tiles drops its "choose a map" hint once a Land map is chosen, Land Layout once
# a map and a cell are chosen.
func _present_note() -> void:
	%ContextNote.text = CHOOSER_NOTES.get(_chooser, OPEN_NOTE)
	var done := not _selected_identity.is_empty() and (_chooser == "special" or _chooser == "layout" and _chooser_complete)
	%ContextNote.visible = not _canvas_active and not _brush_controls and not done
	# With nothing below the map list, the split offers no grip to drag.
	var below: bool = $MapSplit/ContextScroll/ContextContent.get_children().any(func(child: Control): return child.visible)
	$MapSplit.dragger_visibility = SplitContainer.DRAGGER_VISIBLE if below else SplitContainer.DRAGGER_HIDDEN


# Layout and Special Land Tiles list only Land maps and highlight their own choice,
# never the map open in the Land or Dungeon Editor.
func present_chooser(purpose: String, chosen_identity: String, complete := false) -> void:
	var changed := purpose != _chooser
	if not changed and complete != _chooser_complete: _chooser_complete = complete; _present_note()
	if not changed and (purpose.is_empty() or chosen_identity == _selected_identity): return
	_chooser_complete = complete
	_chooser = purpose
	_selected_identity = chosen_identity
	_present_note()
	if changed: _set_level_filter("all" if purpose.is_empty() else "land")
	else: _apply_filter()
	_refresh_controls()


func mount_brush_controls(view: Control) -> void:
	view.reparent(%BrushControlsHost)


func show_brush_controls(enabled: bool) -> void:
	_brush_controls = enabled
	%BrushControlsHost.visible = enabled
	$MapBrowserHeader.visible = not enabled
	$MapSplit/MapBrowser.visible = not enabled
	%CurrentMapPanel.visible = _canvas_active and not enabled
	_present_note()


# The list is always visible; "choosing a map" focuses its search.
func open_map_picker() -> void:
	search.grab_focus()
	search.select_all()


func visible_map_count() -> int:
	return collection.item_count


func set_tool_mode(mode: String) -> void:
	_tool_mode = mode
	select_tool.set_pressed_no_signal(_tool_mode == "select")
	paint_tool.set_pressed_no_signal(_tool_mode == "paint")
	for node: String in AUTHORING_TOOLS:
		get_node("%" + node).set_pressed_no_signal(AUTHORING_TOOLS[node] == mode)


func _apply_filter() -> void:
	collection.clear()
	var query := search.text.strip_edges().to_lower()
	var selected_index := -1
	for value in _maps:
		var map := value as Dictionary
		var level_type := str(map.get("levelType", "land"))
		if _level_filter != "all" and level_type != _level_filter:
			continue
		var searchable := "%s %s %s" % [str(map.get("identity", "")), str(map.get("name", "")), str(map.get("nativeIndex", 0))]
		if not query.is_empty() and not searchable.to_lower().contains(query):
			continue
		var index := collection.add_item(_map_label(map))
		collection.set_item_metadata(index, str(map.get("identity", "")))
		collection.set_item_tooltip(index, _map_summary(map))
		if str(map.get("identity", "")) == _selected_identity:
			selected_index = index
	if selected_index >= 0:
		collection.select(selected_index)
		collection.ensure_current_is_visible()
	map_count.text = _count_text(query.is_empty())
	empty_state.visible = collection.item_count == 0
	empty_state.text = "No maps yet. Create a Land or Dungeon map below." if _maps.is_empty() else "No maps match this search."
	_present_filter_counts()


# The header counts the maps this list can show; "n of N" appears only while a search narrows it.
func _count_text(unsearched: bool) -> String:
	var pool := _maps.size() if _level_filter == "all" else _maps.filter(func(map): return str(map.get("levelType", "land")) == _level_filter).size()
	var noun := "map" if _level_filter == "all" else "Land map" if _level_filter == "land" else "Dungeon"
	if unsearched: return "%d %s%s" % [pool, noun, "" if pool == 1 else "s"]
	return "%d of %d" % [collection.item_count, pool]


# Chip counts partition the catalog; a kind with no maps hides its chip.
func _present_filter_counts() -> void:
	var land := _maps.filter(func(map): return str(map.get("levelType", "land")) == "land").size()
	all_filter.text = "All %d" % _maps.size()
	land_filter.text = "Land maps %d" % land
	dungeon_filter.text = "Dungeons %d" % (_maps.size() - land)
	land_filter.visible = land > 0 or _level_filter == "land"
	dungeon_filter.visible = _maps.size() - land > 0 or _level_filter == "dungeon"
	$MapSplit/MapBrowser/MapTypeFilters.visible = _maps.size() > 0 and _chooser.is_empty()


func _map_label(map: Dictionary) -> String:
	return "%s %d · %s" % [str(map.get("levelType", "land")).capitalize(), int(map.get("nativeIndex", 0)), str(map.get("name", "Unnamed Map"))]


func _map_summary(map: Dictionary) -> String:
	var uses := " · %d uses" % int(map.get("usedBy", 0)) if map.get("referencesChecked", true) else ""
	return "%d Action Points" % int(map.get("actionPoints", 0)) + uses + _problem_count(map)


func _refresh_controls() -> void:
	new_land.disabled = not _editable
	new_dungeon.disabled = not _editable
	# A chooser lists Land maps only, so it offers no Dungeon creation and sizes the list to its rows.
	new_dungeon.visible = _chooser.is_empty()
	duplicate.visible = _chooser.is_empty()
	collection.auto_height = not _chooser.is_empty()
	collection.custom_minimum_size.y = 64 if _chooser.is_empty() else 0
	collection.size_flags_vertical = Control.SIZE_EXPAND_FILL if _chooser.is_empty() else Control.SIZE_FILL
	$MapSplit/MapBrowser.custom_minimum_size.y = 156 if _chooser.is_empty() else 0
	duplicate.disabled = not _editable or _selected_identity.is_empty()
	%LevelSetup.disabled = not _editable or _selected_identity.is_empty()
	%RandomAreaTool.disabled = not _editable or _selected_identity.is_empty()
	var selected := _selected_map()
	var dungeon := str(selected.get("levelType", "land")) == "dungeon"
	var ready := _editable and _canvas_active and not selected.is_empty()
	%TerrainMapping.disabled = not ready or dungeon
	%GenerateGroup.visible = not dungeon
	paint_tool.text = "Draw" if dungeon else "Paint"
	paint_tool.disabled = not ready or not dungeon and not _paint_available
	select_tool.disabled = not ready
	for node: String in AUTHORING_TOOLS:
		var tool: String = AUTHORING_TOOLS[node]
		var button: Button = get_node("%" + node)
		button.visible = not dungeon or tool not in LAND_ONLY
		button.disabled = not ready or dungeon and tool in LAND_ONLY or not dungeon and not _paint_available and tool in ["fill", "erase", "sample", "stamp", "shapes", "magic", "generate"]
		button.tooltip_text = "This tool requires an open editable map." if not ready else "Tile artwork is unavailable. Open Assets to inspect it." if button.disabled else str(button.get_meta("available_help", ""))
	%ActionPointsTool.disabled = not ready
	if selected.is_empty():
		current_map.text = "No map open"
		current_map_meta.text = "Choose a map in the list to open it."
		return
	current_map.text = _map_label(selected)
	current_map_meta.text = "90 × 90 cells · %d Action Points" % int(selected.get("actionPoints", 0)) + _problem_count(selected)


func _problem_count(map: Dictionary) -> String:
	if not map.get("diagnosticsChecked", true): return ""
	var problems := int(map.get("problems", 0))
	return " · no problems" if problems == 0 else " · %d problems" % problems


func _selected_map() -> Dictionary:
	for value in _maps:
		var map := value as Dictionary
		if str(map.get("identity", "")) == _selected_identity:
			return map
	return {}


func _on_search_changed(_query: String) -> void:
	_apply_filter()


func _on_collection_selected(index: int) -> void:
	var identity := str(collection.get_item_metadata(index))
	if not _chooser.is_empty():
		_selected_identity = identity
		map_chosen.emit(identity); return
	if identity.is_empty() or identity == _selected_identity and _canvas_active:
		return
	_selected_identity = identity
	_refresh_controls()
	map_selected.emit(identity)


func _set_level_filter(level_filter: String) -> void:
	_level_filter = level_filter
	all_filter.button_pressed = level_filter == "all"
	land_filter.button_pressed = level_filter == "land"
	dungeon_filter.button_pressed = level_filter == "dungeon"
	_apply_filter()


func _on_new_land_pressed() -> void:
	create_map_requested.emit("land")


func _on_new_dungeon_pressed() -> void:
	create_map_requested.emit("dungeon")


func _on_duplicate_pressed() -> void:
	if not _selected_identity.is_empty():
		duplicate_map_requested.emit(_selected_identity)


func _on_action_points_pressed() -> void:
	action_points_requested.emit()


func _on_select_tool_pressed() -> void:
	set_tool_mode("select")
	authoring_tool_requested.emit("select")


func _on_paint_tool_pressed() -> void:
	if paint_tool.disabled:
		return
	set_tool_mode("paint")
	authoring_tool_requested.emit("paint")
