class_name ProvidenceScenarioActionCatalog
extends RefCounted

# The Scenario Actions record list: name search, kind chips and a list grouped
# by kind. Every script belongs to exactly one kind, so the kind chips
# partition the list and their counts always add up to All. Private is a
# visibility, not a kind, and filters independently.

signal open_requested(identity: String)

const KINDS := [
	["map", "Map scripts"],
	["both", "Map & encounter"],
	["encounter", "Encounter scripts"],
	["spell", "Spell hooks"],
	["item", "Item hooks"],
	["effect", "Effect hooks"],
	["monster-ai", "Monster AI"],
]
const HEADER_COLOR := Color(0.619608, 0.694118, 0.760784)

var _search: LineEdit
var _chips: Container
var _list: ItemList
var _summaries: Array = []
var _visible_rows: Array = []
var _active_kind := "all"
var _private_only := false
var _enabled := true
var _selected := ""


func bind(search: LineEdit, chips: Container, list: ItemList) -> void:
	_search = search
	_chips = chips
	_list = list
	_search.text_changed.connect(func(_text: String): render(_selected))
	_list.item_selected.connect(_on_item_selected)


func set_summaries(items: Array) -> void:
	_summaries = items
	render(_selected)


func set_enabled(enabled: bool) -> void:
	_enabled = enabled
	render(_selected)


static func script_kind(contexts: Array) -> String:
	if contexts.has("action") and contexts.has("encounter"): return "both"
	if contexts == ["encounter"]: return "encounter"
	if contexts == ["spell"]: return "spell"
	if contexts == ["item"]: return "item"
	if contexts == ["monster-ai"]: return "monster-ai"
	if contexts == ["rule-modifier"]: return "effect"
	return "map"


static func kind_label(kind: String) -> String:
	for entry in KINDS:
		if entry[0] == kind: return entry[1]
	return kind.capitalize()


func kind_counts() -> Dictionary:
	var counts := {"all": _summaries.size(), "private": 0}
	for item: Dictionary in _summaries:
		var kind := script_kind(item.get("allowedContexts", []) as Array)
		counts[kind] = int(counts.get(kind, 0)) + 1
		if str(item.get("visibility", "public")) == "private": counts.private += 1
	return counts


func render(selected_identity: String) -> void:
	if _list == null: return
	_selected = selected_identity
	_render_chips(kind_counts())
	_list.clear()
	_visible_rows.clear()
	var grouped := _grouped_matches()
	var show_headers := grouped.size() > 1
	for entry in KINDS:
		var items: Array = grouped.get(entry[0], [])
		if items.is_empty(): continue
		if show_headers: _add_header("%s  (%d)" % [str(entry[1]).to_upper(), items.size()])
		for item: Dictionary in items: _add_row(item, str(entry[1]))
	_list.ensure_current_is_visible()


func _grouped_matches() -> Dictionary:
	var query := _search.text.strip_edges().to_lower()
	var grouped := {}
	for item: Dictionary in _summaries:
		var kind := script_kind(item.get("allowedContexts", []) as Array)
		if not query.is_empty() and not str(item.get("name", "")).to_lower().contains(query): continue
		if _private_only and str(item.get("visibility", "public")) != "private": continue
		if _active_kind != "all" and kind != _active_kind: continue
		if not grouped.has(kind): grouped[kind] = []
		(grouped[kind] as Array).append(item)
	return grouped


# Header rows carry no metadata and cannot be selected.
func _add_header(text: String) -> void:
	var header := _list.add_item(text)
	_list.set_item_selectable(header, false)
	_list.set_item_custom_fg_color(header, HEADER_COLOR)
	_list.set_item_tooltip_enabled(header, false)


func _add_row(item: Dictionary, label: String) -> void:
	_visible_rows.append(item)
	var row := _list.add_item(row_text(item))
	_list.set_item_metadata(row, _visible_rows.size() - 1)
	var steps := int(item.get("stepCount", 0))
	_list.set_item_tooltip(row, "%s · %s · %d step%s" % [str(item.get("name", "")), label, steps, "" if steps == 1 else "s"])
	if str(item.get("id", "")) == _selected and not _selected.is_empty(): _list.select(row)


static func row_text(item: Dictionary) -> String:
	var steps := int(item.get("stepCount", 0))
	var parts := ["%d step%s" % [steps, "" if steps == 1 else "s"]]
	if str(item.get("visibility", "public")) == "private": parts.append("private")
	var problems := int(item.get("problemCount", 0))
	if problems > 0: parts.append("%d problem%s" % [problems, "" if problems == 1 else "s"])
	return "%s  ·  %s" % [str(item.get("name", "")), "  ·  ".join(parts)]


# Zero-count kinds are hidden, and a list with a single kind and no private
# actions shows no chips at all.
func _render_chips(counts: Dictionary) -> void:
	for child in _chips.get_children():
		_chips.remove_child(child)
		child.queue_free()
	var present: Array = KINDS.filter(func(entry): return int(counts.get(entry[0], 0)) > 0)
	if _active_kind != "all" and not present.any(func(entry): return entry[0] == _active_kind): _active_kind = "all"
	if int(counts.private) == 0: _private_only = false
	_chips.visible = _enabled and (present.size() > 1 or int(counts.private) > 0)
	var group := ButtonGroup.new()
	for entry in [["all", "All"]] + present:
		var chip := _add_chip("Filter_" + str(entry[0]).replace("-", "_"), "%s  %d" % [entry[1], int(counts.get(entry[0], 0))], _active_kind == entry[0])
		chip.button_group = group
		chip.pressed.connect(_set_kind.bind(str(entry[0])))
	if int(counts.private) > 0:
		var private_chip := _add_chip("Filter_private", "Private only  %d" % int(counts.private), _private_only)
		private_chip.tooltip_text = "Show only private helper actions, which other scripts call but players never trigger directly."
		private_chip.toggled.connect(_set_private_only)


func _add_chip(node_name: String, text: String, pressed: bool) -> Button:
	var chip := Button.new()
	chip.name = node_name
	chip.text = text
	chip.toggle_mode = true
	chip.set_pressed_no_signal(pressed)
	chip.focus_mode = Control.FOCUS_ALL
	_chips.add_child(chip)
	return chip


func _set_kind(kind: String) -> void:
	_active_kind = kind
	render.call_deferred(_selected)


func _set_private_only(enabled: bool) -> void:
	_private_only = enabled
	render.call_deferred(_selected)


func _on_item_selected(index: int) -> void:
	var position: Variant = _list.get_item_metadata(index)
	if position == null: return
	open_requested.emit(str((_visible_rows[int(position)] as Dictionary).get("id", "")))
