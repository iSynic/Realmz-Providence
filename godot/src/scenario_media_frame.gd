extends RefCounted

## The shared page chrome of the scenario media editors (Pictures, Icons, Sounds
## and Special Land Tiles): the count line, the filter chips, the empty catalog,
## the selection-only inspector, the Apply footer and the Used By list. Each
## editor still owns its records, draft and commands; this class only presents
## them and routes the Replace and Used By actions to the opener the Assets
## workspace supplies.

signal filter_changed

const OPENABLE_SOURCES := ["land", "dungeon", "map", "player-map", "monster", "battle", "spell", "action-point",
	"extra-action-point", "simple-encounter", "complex-encounter", "rogue-encounter", "timed-encounter"]

var filter := "all"
var _surface: Control
var _filters: Control
var _catalog: Control
var _apply: Button
var _copy: Dictionary
var _selected: Callable
var _item_opener: Callable
var _source_opener: Callable
var _replace: Callable
var _find_uses: Callable


## copy: singular, plural, record (Apply label noun), emptyTitle, emptyBody, emptyAction.
func bind(surface: Control, filters: Control, catalog: Control, apply: Button, copy: Dictionary, selected_identity: Callable, import_action: Callable) -> void:
	_surface = surface
	_filters = filters
	_catalog = catalog
	_apply = apply
	_copy = copy
	_selected = selected_identity
	_apply.text = "Apply " + str(copy.record)
	_node("%EmptyTitle").text = str(copy.emptyTitle)
	_node("%EmptyBody").text = str(copy.emptyBody)
	_node("%EmptyImport").text = str(copy.emptyAction)
	_node("%EmptyImport").pressed.connect(import_action)
	_node("%Replace").pressed.connect(func(): if _replace.is_valid(): _replace.call(_selected.call()))
	_node("%FindUses").pressed.connect(_show_all_uses)
	for chip in ["All", "Previewable", "NoPreview"]:
		_node("%" + chip).set_meta("caption", _node("%" + chip).text)
		_node("%" + chip).toggled.connect(func(pressed: bool): _choose_filter(chip, pressed))
	_present_links()
	present_draft(false)


## find_uses(identity, anchor) opens the paged uses list Scenario Assets shares;
## without it Find uses moves focus to the inspector's own Used By rows.
func configure_links(item_opener: Callable, source_opener: Callable, replace: Callable, find_uses := Callable()) -> void:
	_item_opener = item_opener
	_source_opener = source_opener
	_replace = replace
	_find_uses = find_uses
	_present_links()


func matches(row: Dictionary) -> bool:
	match filter:
		"previewable": return bool(row.get("hasPreview", true))
		"no-preview": return not bool(row.get("hasPreview", true))
	return true


## Counts partition the whole catalog; a chip with nothing to show is hidden.
func present_catalog(items: Array, shown: int) -> void:
	var previewable := items.filter(func(row): return bool(row.get("hasPreview", true))).size()
	var counts := {"All": items.size(), "Previewable": previewable, "NoPreview": items.size() - previewable}
	for chip: String in counts:
		var button: Button = _node("%" + chip)
		button.text = "%s  %d" % [str(button.get_meta("caption")), counts[chip]]
		button.visible = counts[chip] > 0 and counts[chip] < items.size()
	# A lone "All" chip filters nothing, so it shows only beside another chip.
	_node("%All").visible = _node("%Previewable").visible or _node("%NoPreview").visible
	var noun := str(_copy.singular if items.size() == 1 else _copy.plural)
	_node("%ResourceCount").text = "%d %s" % [items.size(), noun] + ("" if shown == items.size() else " · %d shown" % shown)
	var empty := items.is_empty()
	_node("%CatalogEmpty").visible = empty
	_catalog.visible = not empty
	_filters.visible = not empty


func present_selection(selected: bool) -> void:
	_node("%NoSelection").visible = not selected
	_node("%SelectionBody").visible = selected
	_node("%Footer").visible = selected
	if not selected:
		present_uses([], 0)
		present_draft(false)


func present_draft(dirty: bool) -> void:
	_node("%DraftState").text = "● Unapplied changes" if dirty else "No unapplied changes"
	_node("%DraftState").add_theme_color_override("font_color", Color("e5b567") if dirty else Color("9eb1c2"))
	_apply.disabled = not dirty
	_node("%Revert").disabled = not dirty


func present_uses(rows: Array, total: int) -> void:
	var list: VBoxContainer = _node("%UsedByList")
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	for value: Variant in rows:
		list.add_child(_use_row(value as Dictionary))
	if rows.is_empty():
		var none := Label.new()
		none.text = "Nothing in this scenario uses it yet."
		none.add_theme_color_override("font_color", Color("9eb1c2"))
		list.add_child(none)
	elif total > rows.size():
		var more := Button.new()
		more.name = "AllUses"
		more.text = "Show all %d uses…" % total
		more.flat = true
		more.alignment = HORIZONTAL_ALIGNMENT_LEFT
		more.custom_minimum_size.y = 30
		more.disabled = not _find_uses.is_valid()
		more.pressed.connect(func(): _find_uses.call(_selected.call(), more))
		list.add_child(more)
	_node("%UsedByHeading").text = "Used by (%d)" % total
	# Find uses pages past what Used By lists; when every use is listed it has nothing to add.
	_node("%FindUses").disabled = total <= rows.size()
	_node("%FindUses").tooltip_text = "Nothing uses this yet." if rows.is_empty() else "Every use is listed below." if total <= rows.size() else "Page through all %d uses." % total


func _show_all_uses() -> void:
	if _find_uses.is_valid(): _find_uses.call(_selected.call(), _node("%UsedByList"))
	else: focus_uses()


func focus_uses() -> void:
	var list: VBoxContainer = _node("%UsedByList")
	for child in list.get_children():
		if child is Button:
			child.grab_focus()
			(_node("%InspectorScroll") as ScrollContainer).ensure_control_visible(child)
			return


func _use_row(row: Dictionary) -> Control:
	var text := str(row.get("label", "%s · %s" % [row.get("source", ""), row.get("field", "")]))
	if not _can_open(row):
		var label := Label.new()
		label.text = text
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.custom_minimum_size.y = 30
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		return label
	var button := Button.new()
	button.text = text
	button.flat = true
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.custom_minimum_size.y = 30
	button.tooltip_text = "Open the record that uses this."
	button.pressed.connect(_open_use.bind(row.duplicate(true)))
	return button


func _open_use(row: Dictionary) -> void:
	if str(row.get("sourceKind", "")) == "item": _item_opener.call(str(row.source))
	else: _source_opener.call(row)


func _can_open(row: Dictionary) -> bool:
	if str(row.get("sourceKind", "")) == "item": return _item_opener.is_valid()
	return _source_opener.is_valid() and str(row.get("source", "")).get_slice(":", 0) in OPENABLE_SOURCES


func _present_links() -> void:
	var replace: Button = _node("%Replace")
	replace.disabled = not _replace.is_valid()
	replace.tooltip_text = "Choose a new file for this resource; its uses keep pointing at it." if _replace.is_valid() else "Replace opens in Scenario Assets once a project is open."


func _choose_filter(chip: String, pressed: bool) -> void:
	if not pressed: return
	filter = {"All": "all", "Previewable": "previewable", "NoPreview": "no-preview"}[chip]
	filter_changed.emit()


func _node(path: String) -> Node:
	return _surface.get_node(path)
