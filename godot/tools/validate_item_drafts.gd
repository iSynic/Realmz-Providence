extends SceneTree

var _pending := Callable()
var _failed := false
var _view: ProvidenceItemEditor
var _items: Array = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.gui_embed_subwindows = true
	_view = load("res://src/item_editor.tscn").instantiate(); root.add_child(_view)
	_items = [_item(800, "First item"), _item(801, "Second item")]
	_view.set_items(_items, 1)
	_view.navigation_requested.connect(func(action: Callable): _pending = action)
	_view.open_handler = func(identity: String):
		for item in _items:
			if item.id == identity: _view.bind_document({"item": item, "revision": 1, "editable": true}); return {"ok": true}
		return {"ok": false}
	var names: LineEdit = _view.form.control_for("name")
	_check(not _view.has_unapplied_changes(), "Binding a retained document cannot create a phantom draft")
	names.text = "Unsaved first item"; names.text_changed.emit(names.text)
	await _view.open_item("classic.item.801")
	_check(_pending.is_valid() and names.text == "Unsaved first item", "Different-record navigation keeps the local draft until resolved")
	_pending = Callable(); await _view.open_item("classic.item.800")
	_check(not _pending.is_valid() and names.text == "Unsaved first item", "Opening the current item is a no-op")
	var list = _view.get_node("%ItemCollection")
	list.select(1); list.item_selected.emit(1)
	_check(_pending.is_valid() and list.get_selected_items() == PackedInt32Array([0]), "Dirty selection restores the originating highlight")
	_pending = Callable()
	var search: LineEdit = _view.get_node("%ItemSearch")
	search.text = "no match"; search.text_changed.emit(search.text)
	await create_timer(0.2).timeout
	_view.show_catalog({"items": [], "total": 0})
	_check(_view.has_unapplied_changes() and names.text == "Unsaved first item" and _view.selected_definition().classicId == 800, "Filtering to no results keeps the open local draft")
	_view.get_node("%ScenarioSource").pressed.emit()
	_view.get_node("Body/Inventory/Margin/Master/Categories/Weapons").pressed.emit()
	_view.find_child("AllItems", true, false).pressed.emit()
	_check(_view.catalog_query().scope == "scenario" and _view.catalog_query().category == "all" and _view.catalog_query().query == "no match", "All Items resets category without changing source, search or draft")
	_check_source_sums()
	_check_retained_source_notice()
	_check_heading_style()
	_view.discard_draft()
	_check(names.text == "First item" and not _view.has_unapplied_changes(), "Discard restores the exact acknowledged document")
	await _view.open_item("classic.item.801")
	_check(_view.selected_definition().classicId == 801, "Clean linked opening selects the exact identity")
	var state := _view.read_navigation_state()
	_view.form.show_section("Equipment")
	_check(await _view.restore_navigation_state(state), "Return restores the originating item location")
	_view.free(); await process_frame
	if not _failed: print("PROVIDENCE_ITEM_DRAFTS_OK dirty-cancel current-no-op highlight filtered-draft source-category-query exact-open return discard")
	quit(1 if _failed else 0)


# Scenario and Stock chips always sum to All, whether empty scenario slots are shown or hidden.
func _check_source_sums() -> void:
	var facets := {"scope": {"all": 806, "scenario": 7, "standard": 799}, "emptyScope": {"all": 193, "scenario": 193},
		"category": {"all": 806}, "emptyCategory": {"all": 193}}
	for shown in [false, true]:
		_view.get_node("%ShowEmptySlots").set_pressed_no_signal(shown)
		_view._show_filter_counts(facets)
		var count := func(chip: String) -> int: return int((_view.get_node("%" + chip) as Button).text.get_slice(" ", 1))
		_check(count.call("ScenarioSource") + count.call("StockSource") == count.call("AllSources") and count.call("AllSources") == (999 if shown else 806),
			"Source chips do not sum to All with empty slots %s" % ("shown" if shown else "hidden"))
	_view.get_node("%ShowEmptySlots").set_pressed_no_signal(false)


# An unreadable retained item file is named once; a readable one adds no notice.
func _check_retained_source_notice() -> void:
	var notice := _view.get_node("%StockNotice") as Label
	_view.show_catalog({"items": [], "total": 0, "retainedSource": "unreadable"})
	_check(notice.visible and notice.text.contains("original item file could not be read"), "An unreadable retained item file was not reported")
	_view.show_catalog({"items": [], "total": 0, "retainedSource": "retained"})
	_check(not notice.visible, "A readable retained item file still showed a notice")


# Every Items section heading shares the one heading colour in each theme mode.
func _check_heading_style() -> void:
	for mode in ["light", "dark", "high-contrast"]:
		_view.apply_theme(mode)
		var heading: Color = _view.theme.get_color("font_color", "ItemHeading")
		for role in ["Equipment", "Damage", "Special", "Restrictions", "Uses"]:
			_check(_view.theme.get_color("font_color", "Item%sHeading" % role) == heading, "%s section heading in %s mode uses its own accent" % [role, mode])
	_view.apply_theme()


func _item(id: int, label: String) -> Dictionary:
	return {"id": "classic.item.%d" % id, "classicId": id, "name": label, "unidentifiedName": "Unknown item", "description": "", "special": [0, 0, 0, 0, 0], "cost": 0}


func _check(condition: bool, message: String) -> void:
	if not condition: _failed = true; push_error("PROVIDENCE_ITEM_DRAFTS_FAILED: " + message)
