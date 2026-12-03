extends VBoxContainer

signal pane_requested(pane: String)
signal width_changed(width: int)
signal recovery_requested

const PANES := ["Map Setup", "Paint Inspector", "Dungeon Draw", "Selection Inspector", "Action Points", "Player Maps", "Land Layout", "Land Tiles", "Random Rectangles", "Action Point Placement", "Generate Terrain"]
# Pane keys stay stable for callers; authors see what each pane is for.
const DISPLAY := {"Paint Inspector": "Painting", "Selection Inspector": "Cell details", "Dungeon Draw": "Dungeon cell", "Random Rectangles": "Random areas"}
var _panels: Dictionary = {}
var _current := ""
var _collapsed := false
var _expanded_width := 0
var _label := "Paint Inspector"


func _ready() -> void:
	for pane: String in PANES: %InspectorChooser.add_item(DISPLAY.get(pane, pane))
	%InspectorChooser.item_selected.connect(func(index):
		var requested: String = PANES[index]
		%InspectorChooser.select(PANES.find(_label))
		pane_requested.emit(requested))
	if get_parent() is SplitContainer:
		get_parent().dragged.connect(func(_offset): _remember_size.call_deferred())
		get_parent().resized.connect(_apply_collapse.call_deferred)
	%CollapseMapInspector.pressed.connect(collapse)
	%ShowMapInspector.pressed.connect(restore)
	%RecoverMapOperation.pressed.connect(recovery_requested.emit)


func set_recovery_available(enabled: bool) -> void:
	%RecoverMapOperation.visible = enabled


func mount(panel: Control, key: String) -> void:
	_panels[key] = panel
	var host: Control = %RecordHost if panel.get_meta("self_scrolling", false) else %InspectorContent
	if panel.get_parent() != host: panel.reparent(host)
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	panel.size_flags_vertical = SIZE_EXPAND_FILL
	panel.visible = key == _current and not _collapsed


func set_context(dungeon: bool, has_map: bool) -> void:
	for index in PANES.size():
		var unavailable: bool = not has_map or PANES[index] == ("Paint Inspector" if dungeon else "Dungeon Draw")
		%InspectorChooser.set_item_disabled(index, unavailable)
		%InspectorChooser.get_popup().set_item_tooltip(index, "Create or open a map first." if not has_map else "This inspector belongs to the other map type." if unavailable else "")


func show_pane(key: String, label: String) -> void:
	_current = key
	_label = label
	var index := PANES.find(label)
	# Cell panes share one titled header with Hide; record panes carry their own titles.
	%InspectorHeading.text = "Cell details" if label in ["Selection Inspector", "Dungeon Draw", "Land Layout"] else ""
	if index >= 0: %InspectorChooser.select(index)
	for panel: Control in _panels.values():
		if panel.get_parent() in [%InspectorContent, %RecordHost]: panel.visible = panel == _panels.get(key) and not _collapsed
	%InspectorEmpty.visible = not _panels.has(key) and not _collapsed
	_apply_collapse()


# Land's column starts beside the route tabs, Dungeon's beside its map toolbar.
# A top margin centres the header on the map toolbar row, so both routes place the
# heading and Hide on the same line.
func align_header_with(toolbar: Control) -> void:
	for source: Control in [toolbar, self, %InspectorHeader]: source.item_rect_changed.connect(_align_header.bind(toolbar))
	toolbar.visibility_changed.connect(_align_header.bind(toolbar))


func _align_header(toolbar: Control) -> void:
	if not is_instance_valid(toolbar) or not toolbar.is_visible_in_tree(): return
	var centre := toolbar.global_position.y + toolbar.size.y / 2.0
	var offset: float = centre - %InspectorHeader.size.y / 2.0 - global_position.y
	%HeaderMargin.add_theme_constant_override("margin_top", maxi(0, roundi(offset)))


func collapse() -> void:
	if get_parent() is SplitContainer: _remember_size()
	_collapsed = true; _apply_collapse()
	%ShowMapInspector.grab_focus()


func restore() -> void:
	_collapsed = false; show_pane(_current, PANES[%InspectorChooser.selected])
	%CollapseMapInspector.grab_focus()


func preferred_width() -> int:
	if _collapsed: return 136
	if _expanded_width > 0: return _expanded_width
	# Until the author drags it, windows wider than 1920 give the inspector a third of the extra width.
	var extra := int(get_viewport_rect().size.x) - 1920 if is_inside_tree() else 0
	return clampi(352 + extra / 3, 352, 560)


func remember_width(width: int) -> void:
	if not _collapsed: _expanded_width = clampi(width, 352, 560)


func _remember_size() -> void:
	remember_width(int(size.x))


func _apply_collapse() -> void:
	%HeaderMargin.visible = not _collapsed
	var panel: Control = _panels.get(_current)
	var record_host: bool = panel != null and panel.get_parent() == %RecordHost
	%InspectorScroll.visible = not _collapsed and not record_host
	%RecordHost.visible = not _collapsed and record_host
	%ShowMapInspector.visible = _collapsed
	custom_minimum_size.x = 136 if _collapsed else 352
	if get_parent() is SplitContainer:
		get_parent().split_offset = int((get_parent().size.x - get_parent().get_theme_constant("separation")) / 2) - preferred_width()
	width_changed.emit(preferred_width())
