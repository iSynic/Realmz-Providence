class_name ProvidenceLandEditor
extends VBoxContainer
@onready var _overlays: Node = %OverlayController

signal cell_selected(x: int, y: int, tile: int, action_point: Dictionary)
signal action_point_placement_requested(cell: Vector2i, action_point: Dictionary)
signal placement_canceled
signal action_point_activated(identity: String)
signal paint_stroke_started
signal paint_stroke_changed(count: int)
signal paint_stroke_requested(cells: Array)
signal paint_stroke_cancelled
signal atlas_changed(projection: Dictionary)
signal paint_tool_requested(tool: String)
signal cell_details_requested
signal terrain_sample_requested(cell: Vector2i)
signal selection_restored(cells: Array, tool: String)

@onready var _title: Label = %MapTitle
@onready var _zoom_label: Label = %MapZoom
@onready var _canvas: ProvidenceMapCanvas = %LandMapCanvas

var atlas_projection: Dictionary = {}
var document_identity := ""
# The map inspector sits beside this view; its focused control is restored with the map location.
var focus_companion: Control
var _paint_tools: Dictionary = {}
var _fitted := true
# The footer offers Cell details only while the cell inspector, which has Cell behavior, is out of view.
var inspector_hidden := false:
	set(value):
		inspector_hidden = value
		$PaintSelectionContext/CellDetails.visible = value and not $PaintSelectionContext/CellDetails.disabled


func _ready() -> void:
	%ExportMapImage.pressed.connect(func(): %MapImageExport.open(_canvas, document_identity.replace(":", "-")))
	_canvas.action_point_placement_requested.connect(action_point_placement_requested.emit)
	_canvas.placement_canceled.connect(placement_canceled.emit)
	_overlays.initialize(_canvas, %MapViewFilters, %RandomRegionOverlay, %MapViewOverlay)
	_canvas.paint_stroke_started.connect(func(): paint_stroke_started.emit())
	_canvas.paint_stroke_changed.connect(func(count: int): paint_stroke_changed.emit(count))
	_canvas.paint_stroke_requested.connect(func(cells: Array): paint_stroke_requested.emit(cells))
	_canvas.paint_stroke_cancelled.connect(func(): paint_stroke_cancelled.emit())
	_canvas.tile_sample_requested.connect(func(cell: Vector2i): terrain_sample_requested.emit(cell))
	$PaintSelectionContext/CellDetails.pressed.connect(func(): cell_details_requested.emit())
	var names := {"paint": "Brush", "select": "Select", "fill": "Fill", "sample": "Sample",
		"stamp": "Stamp", "erase": "Erase", "pan": "Pan", "shapes": "Shapes"}
	for mode in names:
		var button: Button = $PaintTools.get_node(names[mode])
		_paint_tools[mode] = button
		button.pressed.connect(func(): paint_tool_requested.emit(mode))


func _unhandled_key_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.ctrl_pressed or event.meta_pressed or event.alt_pressed:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit or focus is SpinBox:
		return
	var tools := {KEY_B: "paint", KEY_M: "select", KEY_I: "sample", KEY_H: "pan", KEY_G: "fill", KEY_E: "erase", KEY_S: "stamp"}
	if tools.has(event.keycode):
		var tool: String = tools[event.keycode]
		if not _paint_tools[tool].disabled: paint_tool_requested.emit(tool)
		get_viewport().set_input_as_handled()


func present_paint_tool(tool: String) -> void:
	for candidate in _paint_tools:
		_paint_tools[candidate].set_pressed_no_signal(candidate == tool)
	_canvas.set_interaction_mode(tool)


func set_paint_available(available: bool) -> void:
	for mode in ["paint", "sample", "fill", "erase", "shapes", "stamp"]:
		_paint_tools[mode].disabled = not available
		_paint_tools[mode].tooltip_text = "" if available else "Tile artwork is unavailable. Open Assets to inspect the source."


func set_authoring_context(has_map: bool, has_cell: bool) -> void:
	$EmptyLandHint.visible = not has_map
	for path in ["MapToolbar/MapViewFilters/MapOverlayButton", "PaintTools/SmartTerrain", "PaintTools/Select", "PaintTools/Pan", "MapToolbar/ZoomOut", "MapToolbar/ZoomIn", "MapToolbar/ZoomFit", "MapToolbar/ExportMapImage"]:
		var button: BaseButton = get_node(path)
		button.disabled = not has_map
		button.tooltip_text = "" if has_map else "Create or open a Land map first."
	$MapToolbar/ZoomFit.disabled = not has_map or _fitted
	$PaintSelectionContext/CellDetails.disabled = not has_map or not has_cell
	$PaintSelectionContext/CellDetails.visible = has_map and has_cell and inspector_hidden
	$PaintSelectionContext/CellDetails.tooltip_text = "Select a cell to open Cell Details." if has_map else "Create or open a Land map first."


func paint_positions() -> Array:
	return _canvas.paint_positions()


func preview_terrain(plan: Dictionary) -> Dictionary:
	return _canvas.preview_terrain(plan)


func terrain_tile_at(cell: Vector2i) -> Variant:
	return _canvas.terrain_tile_at(cell)


func cell_artwork(cell: Vector2i) -> Dictionary:
	return _canvas.cell_artwork(cell)


func apply_terrain_delta(projection: Dictionary) -> void:
	_canvas.apply_terrain_delta(projection.get("terrainCells", []))


# Patches the Secrets, Combat Clearing and line-of-sight overlays from the adapter's per-cell flags.
func apply_display_hints(cells: Array) -> void:
	%MapEditorPreview.apply_blocker_delta(cells)
	%MapViewOverlay.apply_cell_delta(cells)


func apply_painted_terrain(painted: Array, planned: Array) -> void:
	var values := {}
	for cell: Dictionary in planned:
		values[Vector2i(int(cell.x), int(cell.y))] = cell.tile
	var terrain: Array = []
	for cell: Dictionary in painted:
		var coordinate := Vector2i(int(cell.x), int(cell.y))
		update_cell(coordinate.x, coordinate.y, int(cell.tile))
		terrain.append({"x": cell.x, "y": cell.y, "tile": values[coordinate]})
	_canvas.apply_terrain_delta(terrain)


func cancel_paint_stroke() -> void:
	_canvas.cancel_paint_stroke()


func set_paint_preview_tile(tile: int) -> void:
	_canvas.set_paint_preview_tile(tile)


func paint_touches_special_land(cells: Array) -> bool:
	return _canvas.paint_touches_special_land(cells)


func set_map_title(value: String) -> void:
	_title.text = value


func set_document(tiles: Array, action_points: Array, terrain_tiles: Array = []) -> void:
	_canvas.set_document(tiles, action_points)
	_canvas.terrain_tiles = terrain_tiles.duplicate()


func refresh_document(tiles: Array, action_points: Array, terrain_tiles: Array = []) -> void:
	_canvas.refresh_document(tiles, action_points)
	_canvas.terrain_tiles = terrain_tiles.duplicate()


func set_render_atlas(projection: Dictionary) -> bool:
	atlas_projection = projection.duplicate(true)
	var result := _canvas.set_render_atlas(projection)
	atlas_changed.emit(projection)
	return result


func clear_render_atlas() -> void:
	_canvas.clear_render_atlas()
	atlas_projection.clear()
	atlas_changed.emit({})


func render_overlay_count() -> int:
	return _canvas.render_overlay_count()


func render_atlas_identity() -> String:
	return _canvas.render_atlas_identity()


func requires_atlas_refresh(tiles: Array) -> bool:
	return _canvas.requires_atlas_refresh(tiles)


func canvas_height() -> int:
	return int(_canvas.size.y)


func select_cell(x: int, y: int, reveal := true) -> void:
	_canvas.select_cell(x, y, reveal)

func focus_source(_identity: String, _slot: int, field: String) -> bool:
	return preload("res://src/map_source_navigation.gd").focus(_canvas, field)


func update_cell(x: int, y: int, tile: int) -> void:
	_canvas.update_cell(x, y, tile)


func retain_special_artwork(previews: Array) -> void:
	_canvas.retain_special_artwork(previews)


func set_view_projection(result: Dictionary) -> void:
	_overlays.set_projection(result)


func read_navigation_state() -> Dictionary:
	var focus := get_viewport().gui_get_focus_owner()
	var tool := "select"
	for key in _paint_tools:
		if _paint_tools[key].button_pressed: tool = key
	return {"identity":document_identity,"canvas":_canvas.read_navigation_state(),"overlays":%MapViewFilters.state.read_navigation_state(),"cells":get_node("%LandAreaOverlay").selected.duplicate(true),
		"tool":tool,"focus":_focus_path(focus)}


func _focus_path(focus: Control) -> String:
	if not is_instance_valid(focus): return ""
	if is_ancestor_of(focus): return str(get_path_to(focus))
	return str(focus.get_path()) if is_instance_valid(focus_companion) and focus_companion.is_ancestor_of(focus) else ""


func restore_navigation_state(state: Dictionary) -> bool:
	if str(state.get("identity",""))!=document_identity: return false
	_canvas.restore_navigation_state(state.get("canvas",{}),true)
	%MapViewFilters.state.restore_navigation_state(state.get("overlays",{}))
	selection_restored.emit(state.get("cells",[]),str(state.get("tool","select")))
	await get_tree().process_frame
	var focus := get_node_or_null(str(state.get("focus",""))) as Control
	if is_instance_valid(focus) and focus.is_visible_in_tree(): focus.grab_focus()
	else: _canvas.grab_focus()
	return true


func set_interaction_mode(mode: String) -> void:
	_canvas.set_interaction_mode(mode)


func fit_canvas() -> void:
	_canvas.zoom_fit()


func toggle_action_points() -> bool:
	var enabled := not bool(%MapViewFilters.state.flags.actionPoints)
	%MapViewFilters.state.set_flag("actionPoints",enabled)
	return enabled


func _on_zoom_out_pressed() -> void:
	_canvas.zoom_out()


func _on_zoom_in_pressed() -> void:
	_canvas.zoom_in()


func _on_zoom_fit_pressed() -> void:
	_canvas.zoom_fit()


func _on_action_points_filter_toggled(visible: bool) -> void:
	_canvas.set_action_points_visible(visible)


func _on_canvas_cell_selected(x: int, y: int, tile: int, action_point: Dictionary) -> void:
	cell_selected.emit(x, y, tile, action_point)


func _on_canvas_action_point_activated(identity: String) -> void:
	action_point_activated.emit(identity)


# The readout always names the zoom; Fit stays in place and is disabled while the map fits.
func _on_canvas_zoom_changed(percent: int) -> void:
	_zoom_label.text = "%d%%" % percent
	_fitted = percent == 100
	$MapToolbar/ZoomFit.disabled = _fitted or $EmptyLandHint.visible


func set_special_paint_artwork(resource_id: int, texture: Texture2D) -> void:
	_canvas.set_special_paint_artwork(resource_id,texture)


func placement_focus_control() -> Control:
	return _canvas


# The inspector or placement review owns Apply on this route.
func owns_apply_action() -> bool:
	return true
