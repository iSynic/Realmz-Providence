extends RefCounted

# Owns how the Player Maps detail divides its width between the preview and the form.
# Until the author drags the divider, the preview grows in quarter steps that fit both the
# width the form leaves and the window height. Once the author drags it, or a remembered
# offset is restored, the preview fills the width the author gave it and scrolls vertically
# when that is taller than the window allows; a double-click on the divider hands it back.
# The form flows into two columns only when its actual width holds both, so the form is
# never wider than the scroll that shows it; that scroll never shrinks below one column.

const Preview := preload("res://src/player_map_preview.gd")
const PREVIEW_MIN := 340.0
# The Names label column, a 400 px field and the form margins.
const ONE_COLUMN := 620.0
const WIDE_FORM := 1100.0
# A one-column form widens only this far past the two-column need, so a resize near the
# boundary cannot flip it back and forth; a wide form narrows as soon as it would clip.
const FLOW_HYSTERESIS := 40.0
const FORM_MARGINS := 16.0
const NOTE_WIDTH := Vector2(400, 520)
const NOTE_LABEL := 196.0
# The preview frame plus room for a vertical scrollbar.
const PREVIEW_FRAME := 10.0
# Keeps an author-sized preview's scrollbar clear of the divider grip.
const PREVIEW_GUTTER := 8.0
# A one-column Used by panel holds a sentence or a short caller list.
const USED_BY_WIDTH := 700.0

var _view: Control
var _panes: SplitContainer
var _auto_offset := 0
var _author_split := false
var _zoomed := false
var _refreshing := false
var _has_callers := false


func _init(view: Control) -> void:
	_view = view
	_panes = view.get_node("%PlayerMapWorkbench/Detail/Panes")
	view.get_node("%PlayerMapDetailScroll").custom_minimum_size.x = ONE_COLUMN
	_panes.resized.connect(refresh)
	_panes.dragged.connect(func(_offset: int): _author_split = true; _panes.set_meta(&"split_auto", false); refresh())
	_panes.sort_children.connect(refresh, CONNECT_DEFERRED)
	_panes.get_drag_area_control().gui_input.connect(_divider_input)
	view.resized.connect(refresh)


# Zoom buttons step to the next quarter, so a fitted 279% becomes 300% or 275%.
func zoom_by(delta: float) -> void:
	_zoomed = true
	var quarters: float = _view.get_node("%PlayerMapPreview").zoom * 4.0
	var target := floorf(quarters + 0.001) + 1.0 if delta > 0.0 else ceilf(quarters - 0.001) - 1.0
	_set_zoom(target / 4.0)
	refresh()


# Used by grows to fill a wide form's column only when it lists callers; an empty state keeps
# its own height.
func set_callers(has_rows: bool) -> void:
	_has_callers = has_rows
	_present_used_by(not _view.get_node("%Columns").vertical)


func author_sized() -> bool: return _author_split


# The divider and zoom return to automatic layout. Split memory saves on drag_ended, so the
# reset emits it with the split_auto meta set, which makes memory forget the author's position.
func reset_author_split() -> void:
	_author_split = false
	_zoomed = false
	_auto_offset = -1
	_panes.set_meta(&"split_auto", true)
	refresh()
	_panes.drag_ended.emit()


func _divider_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button != null and button.double_click and button.pressed and button.button_index == MOUSE_BUTTON_LEFT: reset_author_split()


# Writing the offset re-sorts the split, which queues another refresh; the guard keeps a
# refresh from re-entering itself through a synchronous resize.
func refresh() -> void:
	if _refreshing or not is_instance_valid(_panes) or _panes.size.x <= 0.0 or not _panes.is_visible_in_tree(): return
	_refreshing = true
	# The offset is the divider's position from the left. The view only writes the offset it
	# computed; any other value is the author's.
	if _panes.split_offset != _auto_offset and not _panes.get_meta(&"split_auto", false): _author_split = true
	var columns: BoxContainer = _view.get_node("%Columns")
	var gap := float(_panes.get_theme_constant("separation"))
	var need := _two_column_need(columns)
	var preview := _preview_width(gap, need, columns.vertical)
	var form := _panes.size.x - preview - gap
	var wide := form >= (need + FLOW_HYSTERESIS if columns.vertical else need)
	if columns.vertical == wide: _set_wide(columns, wide)
	_present_form(form, wide)
	if not _zoomed: _set_zoom(_fit_zoom(preview))
	_present_preview_height()
	_refreshing = false


# The widest the two columns need, measured with the Note at its narrow width and Markers in
# the left column wherever they sit now, so neither flow can push the form back.
func _two_column_need(columns: BoxContainer) -> float:
	var note_extra: float = maxf(0.0, _view.get_node("%PlayerMapNote").custom_minimum_size.x - NOTE_WIDTH.x)
	var primary: float = maxf(columns.get_node("Primary").get_combined_minimum_size().x, _view.get_node("%MarkerSection").get_combined_minimum_size().x)
	var secondary: float = columns.get_node("Secondary").get_combined_minimum_size().x - note_extra
	return maxf(WIDE_FORM, primary + secondary + 40.0) + FORM_MARGINS


func _preview_width(gap: float, need: float, narrow: bool) -> float:
	var widest := maxf(PREVIEW_MIN, _panes.size.x - gap - ONE_COLUMN)
	if _author_split:
		# A preview cannot grow past its largest zoom, so neither can the author's column.
		var author := clampf(_panes.split_offset, PREVIEW_MIN, minf(widest, 320.0 * Preview.MAX_ZOOM + PREVIEW_FRAME + PREVIEW_GUTTER))
		if _panes.split_offset != int(author): _panes.split_offset = int(author)
		return author
	var preview: float = 320.0 * _view.get_node("%PlayerMapPreview").zoom + 4.0
	if not _zoomed:
		# Decide the form's arrangement from the preview the height allows, then give the
		# preview whatever that arrangement leaves.
		var estimate := maxf(PREVIEW_MIN, 320.0 * _quarter_zoom(_height_room()) + 4.0)
		var fits_two := _panes.size.x - estimate - gap >= (need + FLOW_HYSTERESIS if narrow else need)
		var room := _panes.size.x - (need if fits_two else ONE_COLUMN) - gap
		preview = 320.0 * _quarter_zoom(minf(room - 4.0, _height_room())) + 4.0
	preview = clampf(preview, PREVIEW_MIN, widest)
	_auto_offset = int(preview)
	if _panes.split_offset != _auto_offset: _panes.split_offset = _auto_offset
	return preview


# Automatic layout keeps quarter steps that fit the height; an author's column is filled.
func _fit_zoom(preview: float) -> float:
	if not _author_split: return _quarter_zoom(minf(preview - 4.0, _height_room()))
	return clampf((preview - PREVIEW_GUTTER - PREVIEW_FRAME) / 320.0, 1.0, Preview.MAX_ZOOM)


# The view grows to its minimum height, which includes the preview, so its own height alone
# would let a tall preview keep itself tall after the window shrinks; the window bounds it.
func _height_room() -> float:
	var window := _view.get_viewport_rect().size.y - _view.global_position.y
	return minf(_view.size.y, window) - 380.0


# Wide forms carry Markers under Names, Source and Display window, and a Used by list fills
# the rest of its column, so callers use the space beside a tall preview.
func _set_wide(columns: BoxContainer, wide: bool) -> void:
	columns.vertical = not wide
	columns.add_theme_constant_override("separation", 40 if wide else 8)
	var markers: Control = _view.get_node("%MarkerSection")
	markers.reparent(columns.get_node("Primary") if wide else _view.get_node("%PreviewColumn"), false)
	_present_used_by(wide)


func _present_used_by(wide: bool) -> void:
	var panel: Control = _view.get_node("%UsedByPanel")
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL if wide and _has_callers else Control.SIZE_SHRINK_BEGIN


# The Note fills its column beside the others; alone, it widens up to 520 px, and Used by
# stops at 700 px.
func _present_form(form: float, wide: bool) -> void:
	var note: Control = _view.get_node("%PlayerMapNote")
	note.size_flags_horizontal = Control.SIZE_FILL if wide else Control.SIZE_SHRINK_BEGIN
	note.custom_minimum_size.x = NOTE_WIDTH.x if wide else clampf(form - FORM_MARGINS - NOTE_LABEL, NOTE_WIDTH.x, NOTE_WIDTH.y)
	var used_by: Control = _view.get_node("%UsedByPanel")
	used_by.size_flags_horizontal = Control.SIZE_FILL if wide else Control.SIZE_SHRINK_BEGIN
	used_by.custom_minimum_size.x = 0.0 if wide else minf(USED_BY_WIDTH, form - FORM_MARGINS * 2.0)


# A zoom fitted to the author's column reads "Fit", since it follows the divider.
func _set_zoom(value: float) -> void:
	var preview: Control = _view.get_node("%PlayerMapPreview")
	if not is_equal_approx(preview.zoom, value): preview.set_zoom(value)
	var percent := "%d%%" % roundi(preview.zoom * 100)
	_view.get_node("%ZoomLabel").text = "Fit " + percent if _author_split and not _zoomed else percent


# The scroll hugs the preview's height so Markers follow it directly, up to the height the
# window allows; a taller author-sized preview scrolls inside it, with its scrollbar a gutter
# away from the divider. The scroll has no minimum width, so neither a zoom nor a remembered
# divider can widen the page past its window.
func _present_preview_height() -> void:
	var preview: Control = _view.get_node("%PlayerMapPreview")
	var height: float = 320.0 * preview.zoom + 4.0
	if _author_split: height = minf(height, maxf(324.0, _height_room()))
	_view.get_node("%PreviewGutter").add_theme_constant_override("margin_right", int(PREVIEW_GUTTER) if _author_split else 0)
	if preview.get_parent().custom_minimum_size != Vector2(0.0, height): preview.get_parent().custom_minimum_size = Vector2(0.0, height)


static func _quarter_zoom(room: float) -> float:
	return clampf(floorf(room / 80.0) / 4.0, 1.0, Preview.MAX_ZOOM)
