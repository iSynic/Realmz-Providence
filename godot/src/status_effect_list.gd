extends VBoxContainer
## The Status Effects sidebar: kind filters with counts, search, one 30 px row per
## effect with its kind chip, and a partitioned count line. It owns only list
## presentation; opening an effect is the editor's decision.

signal effect_selected(effect_id: String)

const KIND_FILTERS := [["all", "All"], ["buff", "Buff"], ["debuff", "Debuff"], ["form", "Form"], ["passive", "Passive"], ["hidden", "Hidden"]]

var summaries: Array = []
var filter_buttons: Dictionary = {}
var _active_filter := "all"
var _current_id := ""
# An unapplied copy: listed, selected and marked new until applied or reverted.
var _pending: Dictionary = {}


func _ready() -> void:
	%FilterInput.text_changed.connect(func(_t): render())
	for pair in KIND_FILTERS:
		var key: String = pair[0]
		var button := Button.new()
		button.text = pair[1]
		button.toggle_mode = true
		button.button_pressed = key == "all"
		button.custom_minimum_size = Vector2(0, 26)
		button.pressed.connect(func():
			_active_filter = key
			for k in filter_buttons: (filter_buttons[k] as Button).set_pressed_no_signal(k == key)
			render())
		%FilterRow.add_child(button)
		filter_buttons[key] = button


func set_summaries(items: Array) -> void:
	summaries = items.duplicate(true)
	var counts := _kind_counts()
	# An emptied kind returns the list to All rather than showing nothing.
	if _active_filter != "all" and int(counts.get(_active_filter, 0)) == 0: filter_buttons["all"].pressed.emit()
	for pair in KIND_FILTERS:
		var button: Button = filter_buttons[pair[0]]
		button.text = "%s %d" % [pair[1], int(counts[pair[0]])]
		button.visible = pair[0] == "all" or int(counts[pair[0]]) > 0
	render()


func set_current(effect_id: String) -> void:
	_current_id = effect_id
	render()


func set_pending(item: Dictionary) -> void:
	_pending = item.duplicate()
	if not _pending.is_empty(): _current_id = str(_pending.get("id", ""))
	render()


func ids() -> Array[String]:
	var result: Array[String] = []
	for item in summaries: result.append(str(item.get("id", "")))
	return result


func render() -> void:
	for child in %EffectsList.get_children():
		%EffectsList.remove_child(child)
		child.queue_free()
	var query: String = (%FilterInput as LineEdit).text.strip_edges().to_lower()
	var shown := 0
	# [item, is_pending]: the pending row may carry an ID an applied effect already uses.
	var rows: Array = summaries.map(func(item): return [item, false])
	if not _pending.is_empty():
		rows.append([_pending, true])
		rows.sort_custom(func(a, b): return str(a[0].get("id", "")) < str(b[0].get("id", "")))
	for entry in rows:
		var item: Dictionary = entry[0]
		var pending: bool = entry[1]
		if _active_filter != "all" and str(item.get("kind", "buff")) != _active_filter and not pending: continue
		var eid := str(item.get("id", ""))
		var haystack := " ".join([str(item.get("name", eid)), eid, " ".join(item.get("tags", []) as Array), " ".join(item.get("impliesConditions", []) as Array)]).to_lower()
		if not query.is_empty() and not haystack.contains(query) and not pending: continue
		shown += 1
		var selected := pending if not _pending.is_empty() else eid == _current_id
		%EffectsList.add_child(_row(item, selected, pending))
	%EffectsCountLabel.text = "STATUS EFFECTS · %d" % summaries.size()
	var counts := _kind_counts()
	var parts: Array[String] = ["%d effect%s" % [summaries.size(), "" if summaries.size() == 1 else "s"]]
	for pair in KIND_FILTERS.slice(1):
		if int(counts[pair[0]]) > 0: parts.append("%d %s" % [counts[pair[0]], str(pair[1]).to_lower()])
	if not _pending.is_empty(): parts.append("1 new")
	%EffectsStatus.text = " · ".join(parts)
	if shown == 0:
		var empty := Label.new()
		empty.text = "No matching status effects."
		empty.theme_type_variation = &"RuleMuted"
		%EffectsList.add_child(empty)


static func kind_label(kind: String) -> String:
	for pair in KIND_FILTERS:
		if pair[0] == kind: return pair[1]
	return kind.capitalize()


func _kind_counts() -> Dictionary:
	var counts := {"all": summaries.size(), "buff": 0, "debuff": 0, "form": 0, "passive": 0, "hidden": 0}
	for item in summaries:
		var kind := str(item.get("kind", "buff"))
		if counts.has(kind): counts[kind] = int(counts[kind]) + 1
	return counts


func _row(item: Dictionary, selected: bool, pending: bool) -> Button:
	var eid := str(item.get("id", ""))
	var row := Button.new()
	row.theme_type_variation = &"ItemRow"
	row.toggle_mode = true
	row.button_pressed = selected
	row.custom_minimum_size = Vector2(0, 30)
	row.tooltip_text = "New, unapplied: Apply adds this effect; Revert discards it." if pending else _row_detail(item)
	# The editor decides whether to switch; until it re-renders, the highlight
	# stays where it was, so a cancelled prompt leaves one selected row.
	row.pressed.connect(func():
		row.set_pressed_no_signal(selected)
		if not selected: effect_selected.emit(eid))
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 8; line.offset_right = -6
	row.add_child(line)
	var title := Label.new()
	var name := str(item.get("name", ""))
	title.text = (name if not name.is_empty() else "Untitled effect" if pending else eid) + (" · new" if pending else "")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.add_child(title)
	var chip := Label.new()
	chip.text = kind_label(str(item.get("kind", "buff")))
	chip.theme_type_variation = &"RuleChip"
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(chip)
	return row


static func _row_detail(item: Dictionary) -> String:
	var unit := str(item.get("durationUnit", "rounds"))
	var parts: Array[String] = ["Permanent" if unit == "permanent" else "%d %s" % [int(item.get("defaultDuration", 0)), unit]]
	for pair in [["traitCount", "trait"], ["hookCount", "hook"]]:
		var count := int(item.get(pair[0], 0))
		if count > 0: parts.append("%d %s%s" % [count, pair[1], "" if count == 1 else "s"])
	if bool(item.get("hasFormOverlay", false)): parts.append("Form overlay")
	return " · ".join(parts)
