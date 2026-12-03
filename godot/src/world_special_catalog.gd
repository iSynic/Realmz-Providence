extends VBoxContainer

signal query_requested(offset: int)
signal preview_requested(choice: Dictionary)
signal placement_requested(choice: Dictionary)
signal reference_requested(choice: Dictionary)
signal uses_requested(offset: int)
signal use_open_requested(use: Dictionary)
signal import_requested
signal recovery_requested
signal destination_change_requested
signal destination_use_requested(identity: String)

var _rows: Array = []
var _selected: Dictionary = {}
var _uses_offset := 0
var _uses_next := -1
var _destination_available := false
var _verified := false
var _restore: Dictionary = {}
var _suggested: Dictionary = {}


func _ready() -> void:
	for label in ["All sources", "Scenario", "Stock"]: %SpecialSource.add_item(label)
	%SpecialSearch.text_changed.connect(func(_text): query_requested.emit(0))
	%SpecialSource.item_selected.connect(func(_index): query_requested.emit(0))
	%SpecialUnavailable.toggled.connect(func(_value): query_requested.emit(0))
	%SpecialGallery.item_selected.connect(_select)
	%SpecialGallery.item_activated.connect(_activate)
	%SpecialPlace.pressed.connect(func(): placement_requested.emit(selected_choice()))
	%SpecialOpen.pressed.connect(func(): reference_requested.emit(selected_choice()))
	%SpecialImport.pressed.connect(import_requested.emit)
	%SpecialUses.item_activated.connect(func(index): use_open_requested.emit(%SpecialUses.get_item_metadata(index)))
	%SpecialUsesPrevious.pressed.connect(func(): uses_requested.emit(maxi(0, _uses_offset-128)))
	%SpecialUsesNext.pressed.connect(func(): uses_requested.emit(_uses_next))
	%SpecialRecover.pressed.connect(recovery_requested.emit)
	%SpecialChangeDestination.pressed.connect(func():
		if _suggested.is_empty(): destination_change_requested.emit()
		else: destination_use_requested.emit(str(_suggested.identity)))
	%SpecialGallery.resized.connect(_reflow_columns)
	visibility_changed.connect(func(): if is_visible_in_tree(): %SpecialSearch.grab_focus.call_deferred())
	clear_preview()


func selected_choice() -> Dictionary:
	return _selected.duplicate(true)


func query(offset: int) -> Dictionary:
	return {"field":"specialLand", "currentValue":int(_selected.get("value",0)),
		"search":_search_text(), "ownership":["all","scenario","stock"][%SpecialSource.selected],
		"showUnavailable":%SpecialUnavailable.button_pressed, "offset":offset, "seekCurrent":false, "limit":128}


# Authors see positive tile numbers, while the native value is negative, so 223 and -223 both find -223.
func _search_text() -> String:
	var text: String = %SpecialSearch.text.strip_edges()
	return "-" + text if text.is_valid_int() and not text.begins_with("-") and int(text) > 0 else text


# Names a tile as authors read it: its positive number, then its artwork name when it has one.
static func tile_caption(row: Dictionary) -> String:
	var caption := "Special tile %d" % absi(int(row.get("value", 0)))
	var label := str(row.get("label", ""))
	# A label that only restates the resource number, such as "cicn -223", adds nothing for authors.
	var generic := RegEx.create_from_string("(?i)^(cicn|special land|current id)\\s*-?\\d+$")
	return caption if label.is_empty() or generic.search(label) != null else "%s · %s" % [caption, label]


# open_dungeon names a dungeon open in the Dungeon Editor; suggested is the one Land map, if any.
func set_destination(label: String, enabled: bool, open_dungeon := "", suggested := {}) -> void:
	_destination_available = enabled
	_suggested = {} if enabled else suggested.duplicate()
	if enabled: %SpecialDestination.text = "Painting on: %s" % label
	elif not open_dungeon.is_empty(): %SpecialDestination.text = "%s is open; special tiles paint on Land maps." % open_dungeon
	else: %SpecialDestination.text = "Painting needs a Land map. Choose one in the Maps list."
	%SpecialChangeDestination.text = "Change…" if enabled else "Use %s" % _suggested.label if not _suggested.is_empty() else "Choose a Land map…"
	%SpecialChangeDestination.disabled = false
	%SpecialPlace.disabled = not enabled or not _verified
	# With a Land map to paint on, painting is this page's primary action.
	%SpecialPlace.theme_type_variation = &"WorldPrimary" if enabled else &""
	%SpecialPlace.tooltip_text = "" if enabled else "Choose a Land map to paint on first."


func set_destination_pending(message: String) -> void:
	%SpecialDestination.text = message
	%SpecialChangeDestination.disabled = true


func set_loading() -> void:
	%SpecialCount.text = "Loading artwork…"
	%SpecialPlace.disabled = true
	%SpecialOpen.disabled = true


func present_page(result: Dictionary) -> void:
	var identity: String = str(_selected.get("identity",""))
	_rows = result.page.items
	clear_preview()
	%SpecialGallery.clear()
	var thumbnails: Dictionary = {}
	for row: Dictionary in result.get("specialThumbnails",[]): thumbnails[int(row.value)] = row.response
	var current := -1
	for index in _rows.size():
		var row: Dictionary = _rows[index]
		var texture: Texture2D = preload("res://src/item_artwork_lookup.gd").decode_texture(thumbnails.get(int(row.value),{}))
		# Stock is the common case, so only scenario and unavailable tiles name their source.
		var source := "" if row.available and str(row.ownership).to_lower() == "stock" else "\n" + (str(row.ownership).capitalize() if row.available else "Unavailable")
		%SpecialGallery.add_item(tile_caption(row) + source, texture)
		%SpecialGallery.set_item_tooltip(index, "%s · %s" % [row.ownership,row.label] if row.available else row.reason)
		if row.identity == identity: current = index
	var total := int(result.page.total)
	%SpecialCount.text = "Showing %d of %d special tiles" % [_rows.size(), total] if _rows.size() < total else "%d special tiles" % total
	if current>=0:
		%SpecialGallery.select(current)
		_select(current)
	elif _rows.is_empty(): %SpecialDetails.text = "No artwork matches this search. Change the source or search."
	if not _restore.is_empty():
		%SpecialGallery.get_v_scroll_bar().set_deferred("value", float(_restore.get("scroll",0)))
		%SpecialSearch.grab_focus()
		_restore.clear()


# Columns widen to share the gallery width instead of leaving a band after the last one.
func _reflow_columns() -> void:
	var gallery: ItemList = %SpecialGallery
	var gap := gallery.get_theme_constant("h_separation")
	var usable := gallery.size.x - 24
	var columns := maxi(1, int((usable + gap) / (112 + gap)))
	gallery.fixed_column_width = int((usable + gap) / columns) - gap


func _select(index: int) -> void:
	clear_preview()
	_selected = _rows[index].duplicate(true)
	%SpecialGallery.ensure_current_is_visible()
	%SpecialName.text = tile_caption(_selected)
	_present_selection(true)
	%SpecialDetails.text = str(_selected.detail) if _selected.available else str(_selected.reason)
	if _selected.available: preview_requested.emit(selected_choice())


func _activate(index: int) -> void:
	if _rows[index].get("identity") != _selected.get("identity"): _select(index)
	elif not %SpecialPlace.disabled: placement_requested.emit(selected_choice())


func clear_preview() -> void:
	_selected.clear()
	_verified = false
	%SpecialArtwork.texture = null
	%SpecialUses.clear()
	%SpecialName.text = "Choose a tile"
	%SpecialDetails.text = "Select a tile to preview it, see which Land maps use it, and paint with it."
	_present_selection(false)
	%SpecialPlace.disabled = true
	%SpecialOpen.disabled = true
	%SpecialUsesCount.text = "No artwork selected"
	%SpecialUsesPrevious.disabled = true
	%SpecialUsesNext.disabled = true


func present_preview(choice: Dictionary, response: Dictionary, uses: Dictionary) -> void:
	if _selected.get("identity") != choice.identity: return
	%SpecialArtwork.texture = preload("res://src/item_artwork_lookup.gd").decode_texture(response)
	_verified = %SpecialArtwork.texture!=null and bool(choice.available)
	%SpecialPlace.disabled = not _destination_available or not _verified
	%SpecialOpen.disabled = choice.get("targetIdentity")==null or not _verified
	%SpecialDetails.text = "%s artwork · 32 × 32 · draws over the base terrain" % str(choice.ownership).capitalize() if response.get("ok",false) else str(response.get("error",choice.reason))
	if response.get("ok",false):
		var artwork: Dictionary = response.result
		%SpecialDetails.text += "\n" + _ground_text(artwork.get("landlook"), artwork.get("baseTile"))
	present_uses(uses)


# Says in plain words what lies under the tile; a missing value follows the map being painted.
static func _ground_text(landlook: Variant, base_tile: Variant) -> String:
	var look := "Uses the map's own landlook" if landlook == null else "Landlook %d" % int(landlook)
	var base := "the map's tile underneath" if base_tile == null else "base tile %d underneath" % int(base_tile)
	return "%s, with %s." % [look, base]


func present_uses(result: Dictionary) -> void:
	%SpecialUses.clear()
	for row: Dictionary in result.get("items",[]):
		var index: int = %SpecialUses.add_item("%s · %d placements · %d,%d" % [row.name,int(row.cells),int(row.first.x),int(row.first.y)])
		%SpecialUses.set_item_metadata(index,row)
	_uses_offset = int(result.get("offset",0))
	var total := int(result.get("total",0))
	_uses_next = _uses_offset+%SpecialUses.item_count if _uses_offset+%SpecialUses.item_count<total else -1
	%SpecialUsesCount.text = "%d maps" % total if total>0 else "Not placed on any Land map yet"
	%SpecialUsesPrevious.disabled = _uses_offset==0
	%SpecialUsesNext.disabled = _uses_next<0
	# An unused tile says so in one line instead of an empty list with idle arrows.
	%SpecialUses.visible = total > 0
	%SpecialUsesPrevious.visible = _uses_offset > 0 or _uses_next >= 0
	%SpecialUsesNext.visible = %SpecialUsesPrevious.visible


func present_failure(message: String, uncertain: bool) -> void:
	%SpecialCount.text = message
	%SpecialRecover.visible = uncertain
	%SpecialPlace.disabled = true
	%SpecialOpen.disabled = true
	_verified = false


func read_navigation_state() -> Dictionary:
	return {"query":%SpecialSearch.text, "source":%SpecialSource.selected, "unavailable":%SpecialUnavailable.button_pressed,
		"choice":selected_choice(), "scroll":%SpecialGallery.get_v_scroll_bar().value}


func restore_navigation_state(state: Dictionary) -> bool:
	%SpecialSearch.text = state.get("query","")
	%SpecialSource.select(int(state.get("source",0)))
	%SpecialUnavailable.set_pressed_no_signal(bool(state.get("unavailable",false)))
	_selected = state.get("choice",{}).duplicate(true)
	_restore = state.duplicate(true)
	query_requested.emit(0)
	return true


# Before a choice the panel holds only guidance, not empty preview and use areas.
func _present_selection(chosen: bool) -> void:
	for name in ["SpecialArtwork", "SpecialPlace", "SpecialOpen", "UsedByHeading", "SpecialUses", "UsePages"]:
		get_node("%" + name).visible = chosen
