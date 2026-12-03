class_name ProvidenceReferenceStrings
extends VBoxContainer

signal scrolling_text_selection_changed(resource_id: int)
signal route_requested(tab_index: int)

@onready var _search: LineEdit = %ReferenceSearch
@onready var _list: ItemList = %ReferenceGroupList
@onready var _status: Label = %ReferenceGroupStatus
@onready var _identity: Label = %ReferenceIdentity
@onready var _entries: Tree = %EntryTable
@onready var _text: TextEdit = %EditableText
@onready var _source: Label = %SourceProvenance
@onready var _style: Label = %StyleEvidence
@onready var _reason: Label = %DisabledReason

const CATEGORIES := ["Characters", "Items", "Spells", "Scrolling text", "Other"]
const OWNERS := {"reference-library": "Realmz application text", "project-string-list": "This scenario's list",
	"project-text": "This scenario's scrolling text", "compatibility-preserved-style": "Style of a scrolling text"}
const PURPOSES := {
	"Characters": "Default names the game shows for each entry. Rename a scenario's races and castes in Characters & Magic.",
	"Items": "Item names and descriptions, by item number. Edit a scenario's items in Economy → Items.",
	"Spells": "Spell names for one spell level, by position. Edit a scenario's spells in Characters & Magic → Spells.",
	"Scrolling text": "Text that scrolls on screen during play, such as an opening story.",
	"Other": "Text the game reads by position.",
}

var _summaries: Array = []
var _selected_identity := ""
var _type_filter := ""
var _bridge
var open_handler: Callable


func owns_apply_action() -> bool: return true


func route_identity() -> String:
	return "text.text-resources"


func reload(bridge, preferred_identity := "") -> Dictionary:
	_bridge = bridge
	var response := _bridge.request("reference-string.list", {"offset": 0, "limit": 128}) as Dictionary
	if not bool(response.get("ok", false)):
		clear()
		_reason.text = str(response.get("error", "Reference strings could not be listed."))
		return response
	set_catalog(response.get("result", {}) as Dictionary)
	var identity := preferred_identity if not preferred_identity.is_empty() else first_identity()
	if identity.is_empty():
		set_document({})
		return response
	return open_group(identity)


func open_group(identity: String) -> Dictionary:
	if _bridge == null or identity.is_empty():
		return {"ok": false, "error": "Select a source-backed reference group."}
	var response := _bridge.request("reference-string.open", {
		"identity": identity,
		"entryOffset": 0,
		"entryLimit": 128,
	}) as Dictionary
	if bool(response.get("ok", false)):
		set_document(response.get("result", {}) as Dictionary)
	else:
		_clear_document()
		_reason.text = str(response.get("error", "The reference group could not be opened."))
	return response


func clear() -> void:
	_bridge = null
	set_catalog({"items": [], "total": 0})
	set_document({})


func _ready() -> void:
	%DeveloperDisclosure.toggled.connect(func(open: bool) -> void:
		%DeveloperDetails.visible = open
		%DeveloperDisclosure.text = ("Hide" if open else "Show") + %DeveloperDisclosure.text.substr(4))
	%EntryFind.text_changed.connect(_find_entry)
	%EntryFind.text_submitted.connect(_find_entry)
	_entries.set_column_title(0, "Entry")
	_entries.set_column_title(1, "Text")
	_entries.set_column_title_alignment(1, HORIZONTAL_ALIGNMENT_LEFT)
	# The table stops at about 900 px on wide screens; the spacer takes the rest without a minimum.
	%EntryRow.resized.connect(func(): %EntrySpacer.size_flags_stretch_ratio = maxf(0.001, (%EntryRow.size.x - 900.0) / 900.0); _fit_table.call_deferred())
	%OpenOwnerEditor.pressed.connect(func(): route_requested.emit(ProvidenceRouteCatalog.tab_for_route(str(%OpenOwnerEditor.get_meta("route", "")))))
	_entries.set_column_expand(0, false)
	_entries.set_column_custom_minimum_width(0, 72)


func set_catalog(result: Dictionary) -> void:
	_summaries = (result.get("items", []) as Array).duplicate(true)
	_status.text = "%d lists" % int(result.get("total", _summaries.size()))
	_render_list()


func set_document(result: Dictionary) -> void:
	var group := result.get("group", {}) as Dictionary
	if group.is_empty():
		_clear_document()
		return
	var same_group := _selected_identity == str(group.get("identity", ""))
	_selected_identity = str(group.get("identity", ""))
	_identity.text = _plain_name(group)
	var rows := result.get("entries", []) as Array
	_render_entries(rows, same_group)
	var total := int(result.get("entryTotal", rows.size()))
	%EntrySummary.text = "%d %s · %s" % [total, "entry" if total == 1 else "entries", OWNERS.get(str(group.get("ownership", "")), "Reference text")]
	var text := str((rows[0] as Dictionary).get("text", "")) if not rows.is_empty() else ""
	if _text.text != text: _text.text = text
	_text.editable = false
	_text.visible = str(group.get("resourceType", "")) == "TEXT"
	_entries.visible = not _text.visible or rows.size() > 1
	%EntryRow.visible = _entries.visible
	_source.text = "SOURCE  ·  %s  ·  exact %s:%d  ·  %s" % [
		str(group.get("source", "unknown")),
		str(group.get("resourceType", "resource")),
		int(group.get("resourceId", 0)),
		str(group.get("ownership", "unknown ownership")),
	]
	_style.text = (
		"STYLE EVIDENCE  ·  same-ID styl remains compatibility-preserved"
		if str(group.get("resourceType", "")) == "TEXT"
		else "STYLE EVIDENCE  ·  not applicable to this reference group"
	)
	_reason.text = PURPOSES[_category(group)] + (" It can be shown in a Rebuilt preview." if _is_project_text(group) else "")
	_render_owner_link(group)
	_select_visible_identity()
	scrolling_text_selection_changed.emit(int(group.get("resourceId", 0)) if _is_project_text(group) else 0)


func first_identity() -> String:
	return str((_summaries[0] as Dictionary).get("identity", "")) if not _summaries.is_empty() else ""


func read_state() -> Dictionary:
	return {"identity": _selected_identity, "search": _search.text, "type": _type_filter}


func read_navigation_state() -> Dictionary:
	var state := read_state()
	state["listScroll"] = _list.get_v_scroll_bar().value
	state["textScroll"] = _text.scroll_vertical
	return state


func prime_navigation_state(state: Dictionary) -> void:
	_search.text = str(state.get("search", ""))
	_type_filter = str(state.get("type", ""))
	_render_list()


func restore_navigation_state(state: Dictionary) -> bool:
	if str(state.get("identity", "")) != _selected_identity: return false
	prime_navigation_state(state)
	_list.get_v_scroll_bar().value = float(state.get("listScroll", 0.0))
	_text.scroll_vertical = int(state.get("textScroll", 0))
	return true


func catalog_identity(items: Array) -> String:
	for item: Dictionary in items:
		if str(item.get("identity", "")) == _selected_identity: return _selected_identity
	return str(items[0].get("identity", "")) if not items.is_empty() else ""


func restore_selection() -> void:
	_list.deselect_all()
	_select_visible_identity()


func show_failure(response: Dictionary) -> void:
	if not response.get("busy", false): _reason.text = str(response.get("error", "The reference group could not be opened."))


func capture_view_state() -> Dictionary:
	return {"identity": _selected_identity, "listScroll": _list.get_v_scroll_bar().value,
		"textScroll": _text.scroll_vertical,
		"focus": get_viewport().gui_get_focus_owner()}


func restore_view_state(state: Dictionary) -> void:
	if state.identity != _selected_identity: return
	_list.get_v_scroll_bar().value = state.listScroll
	_text.scroll_vertical = state.textScroll
	var focus: Control = state.focus
	if is_instance_valid(focus) and focus.is_visible_in_tree() and is_ancestor_of(focus): focus.grab_focus()


func project_text_id(group: Dictionary) -> int:
	return int(group.resourceId) if _is_project_text(group) else 0


func _render_entries(rows: Array, same_group: bool) -> void:
	# Update an existing group's rows in place to retain Tree selection and
	# scroll position; rebuilding the Tree discards both interaction states.
	if not same_group: _entries.clear()
	var root := _entries.get_root()
	if root == null: root = _entries.create_item()
	var shown := _collapse_unused(rows)
	while root.get_child_count() > shown.size(): root.get_child(root.get_child_count() - 1).free()
	for index in range(shown.size()):
		var row := root.get_child(index) if index < root.get_child_count() else _entries.create_item(root)
		row.set_text(0, str(shown[index][0]))
		row.set_text(1, str(shown[index][1]))
		if shown[index][2]: row.set_custom_color(1, get_theme_color("font_placeholder_color", "LineEdit"))
		else: row.clear_custom_color(1)
	_fit_table.call_deferred()


# The table ends at its last row: a filler below it takes whatever height the rows don't need.
# Stretch ratios rather than minimum sizes keep the page free to shrink.
func _fit_table() -> void:
	var root := _entries.get_root()
	var available: float = _entries.size.y + %TableFill.size.y
	if root == null or root.get_child_count() == 0 or available <= 0.0: %TableFill.size_flags_stretch_ratio = 0.001; return
	# The tree's own frame sits below its last row; leave room for it so content that fits never scrolls.
	var frame := _entries.get_theme_stylebox("panel").get_minimum_size().y
	var content := _entries.get_item_area_rect(root.get_child(root.get_child_count() - 1)).end.y + _entries.get_scroll().y + frame + 6.0
	%TableFill.size_flags_stretch_ratio = maxf(0.001, (available - content) / maxf(content, 1.0))


## Folds each run of empty entries into one "Unused slots a–b" row so a list of 30 names with
## ten blanks reads as 20 names, not a page of placeholders. Rows: [entry label, text, unused].
func _collapse_unused(rows: Array) -> Array:
	var shown: Array = []
	var index := 0
	while index < rows.size():
		var start := index
		while index < rows.size() and str(rows[index].get("text", "")).strip_edges().is_empty(): index += 1
		if index - start == 1: shown.append([str(int(rows[start].get("index", 0))), "(unused slot)", true])
		elif index > start:
			var first := int(rows[start].get("index", 0)); var last := int(rows[index - 1].get("index", 0))
			shown.append(["%d–%d" % [first, last], "Unused slots %d–%d" % [first, last], true])
		if index < rows.size():
			shown.append([str(int(rows[index].get("index", 0))), str(rows[index].get("text", "")), false])
			index += 1
	return shown


func _render_owner_link(group: Dictionary) -> void:
	var name := _plain_name(group)
	var target: Array = {"Characters": ["Open Caste Editor", "rules.castes"] if name.begins_with("Caste") else ["Open Race Editor", "rules.races"],
		"Items": ["Open Items", "economy.items"], "Spells": ["Open Spell Editor", "rules.spells"]}.get(_category(group), [])
	%OpenOwnerEditor.visible = not target.is_empty()
	if target.is_empty(): return
	%OpenOwnerEditor.text = target[0]
	%OpenOwnerEditor.set_meta("route", target[1])


func _render_list() -> void:
	_list.clear()
	var query := _search.text.strip_edges().to_lower()
	var groups := {}
	for value in _summaries:
		var summary := value as Dictionary
		var category := _category(summary)
		var haystack := "%s %s %s %s" % [
			str(summary.get("resourceType", "")),
			str(summary.get("resourceId", "")),
			str(summary.get("label", "")),
			str(summary.get("preview", "")),
		]
		if (not _type_filter.is_empty() and category != _type_filter) or (not query.is_empty() and not haystack.to_lower().contains(query)):
			continue
		if not groups.has(category): groups[category] = []
		groups[category].append(summary)
	for category in groups: groups[category].sort_custom(_in_range_order)
	for category in CATEGORIES:
		if not groups.has(category): continue
		var heading := _list.add_item("%s (%d)" % [category.to_upper(), groups[category].size()], null, false)
		_list.set_item_custom_fg_color(heading, get_theme_color("accent", "Workbench"))
		_list.set_item_metadata(heading, "")
		for summary: Dictionary in groups[category]:
			var row := _list.add_item("%s  ·  %d" % [_plain_name(summary), int(summary.get("entryCount", 0))])
			_list.set_item_metadata(row, str(summary.get("identity", "")))
			_list.set_item_tooltip(row, "%s %d" % [str(summary.get("resourceType", "")), int(summary.get("resourceId", 0))])
	_render_filter_counts()
	_select_visible_identity()


func _render_filter_counts() -> void:
	var counts := {"": _summaries.size()}
	for summary: Dictionary in _summaries:
		var category := _category(summary)
		counts[category] = int(counts.get(category, 0)) + 1
	for button: Button in %ResourceTypeFilter.get_children():
		var category := "" if button.name == "All" else ("Scrolling text" if button.name == "ScrollingText" else str(button.name))
		var label := "All" if category.is_empty() else category
		button.text = "%s %d" % [label, int(counts.get(category, 0))]
		button.visible = int(counts.get(category, 0)) > 0 or category.is_empty()
		button.set_pressed_no_signal(category == _type_filter)


func _category(summary: Dictionary) -> String:
	var resource_type := str(summary.get("resourceType", ""))
	var label := str(summary.get("label", "")).to_lower()
	if resource_type == "TEXT": return "Scrolling text"
	if resource_type == "styl": return "Other"
	if label.contains("race") or label.contains("caste"): return "Characters"
	if label.contains("item"): return "Items"
	if label.contains("spell"): return "Spells"
	return "Other"


func _in_range_order(a: Dictionary, b: Dictionary) -> bool:
	var a_family := _family(a)
	var b_family := _family(b)
	if _category(a) == "Items" and _range_start(a) != _range_start(b): return _range_start(a) < _range_start(b)
	return a_family < b_family if a_family != b_family else _range_start(a) < _range_start(b)


func _family(summary: Dictionary) -> String:
	var label := _plain_name(summary)
	return label.trim_suffix(" " + label.get_slice(" ", label.get_slice_count(" ") - 1))


func _range_start(summary: Dictionary) -> int:
	var tail := str(summary.get("label", "")).get_slice(" ", str(summary.get("label", "")).get_slice_count(" ") - 1)
	return int(tail) if tail.is_valid_int() else 0


func _plain_name(summary: Dictionary) -> String:
	var label := str(summary.get("label", "")).strip_edges()
	var tail := label.get_slice(" ", label.get_slice_count(" ") - 1)
	if _category(summary) == "Items" and tail.is_valid_int() and int(summary.get("entryCount", 0)) > 0:
		return "%s %d–%d" % [label.trim_suffix(" " + tail), int(tail), int(tail) + int(summary.get("entryCount", 0)) - 1]
	# Standard spell lists repeat per spell class; the resource ID's thousands digit is the class.
	if label.begins_with("Standard Spell Names Level"):
		return "Standard Spells · Class %d · Level %s" % [floori(int(summary.get("resourceId", 0)) / 1000.0), tail]
	if not label.is_empty(): return label
	return {"TEXT": "Scrolling text", "styl": "Text style"}.get(str(summary.get("resourceType", "")), "List") + " %d" % int(summary.get("resourceId", 0))


func _find_entry(value: String) -> void:
	var query := value.strip_edges().to_lower()
	var root := _entries.get_root()
	if query.is_empty() or root == null: return
	for row in root.get_children():
		if row.get_text(1).to_lower().contains(query) or row.get_text(0) == query:
			row.select(1)
			_entries.scroll_to_item(row)
			return


func _select_visible_identity() -> void:
	for index in range(_list.item_count):
		if str(_list.get_item_metadata(index)) == _selected_identity:
			_list.select(index)
			return


func _on_group_selected(index: int) -> void:
	if index >= 0:
		var identity := str(_list.get_item_metadata(index))
		if open_handler.is_valid(): await open_handler.call(identity)
		else: open_group(identity)


func _on_search_changed(_value: String) -> void:
	_render_list()


func _on_type_filter_pressed(resource_type: String) -> void:
	_type_filter = "" if _type_filter == resource_type else resource_type
	_render_list()


func _is_project_text(group: Dictionary) -> bool:
	return (
		str(group.get("resourceType", "")) == "TEXT"
		and str(group.get("ownership", "")) == "project-text"
		and (group.get("resourceId") is int or group.get("resourceId") is float)
		and group.get("resourceId") == int(group.get("resourceId", 0))
		and int(group.get("resourceId", 0)) != 0
	)


func _clear_document() -> void:
	_selected_identity = ""
	_identity.text = "Select a list"
	%EntrySummary.text = ""
	_entries.clear()
	_text.text = ""
	_source.text = "SOURCE  ·  exact type and signed resource ID"
	_style.text = "STYLE EVIDENCE  ·  select a TEXT or styl resource"
	_reason.text = "Choose a list on the left to read its entries."
	scrolling_text_selection_changed.emit(0)
