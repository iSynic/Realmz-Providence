class_name ProvidenceScenarioActionDrawer
extends PanelContainer
## Collapsible right-hand contextual drawer for Scenario Actions:
## Commands (9 Rebuilt operations with search + insert), Uses (callers & outgoing links),
## and Step (layperson field editor for the selected Outline step).

signal insert_snippet_requested(snippet: String, template_kind: String)
signal caller_open_requested(source_identity: String)
signal step_updated(statement: Dictionary)
signal collapse_requested

const GROUP_ORDER := [
	["core", "Core", "#edf4fb"],
	["world-and-triggers", "World & Triggers", "#a7f3d0"],
	["party-and-quests", "Party, Checks & Services", "#fcd34d"],
	["actors", "Actors", "#9dcfff"],
	["effects-and-forms", "Effects & Forms", "#5eead4"],
	["companions", "Companions", "#9dcfff"],
	["pickers", "Pickers · Interactive", "#ffd37a"],
]

var _operations: Array = []
var _selected_step: Dictionary = {}
var _active_tab := "commands"
var _yield_filter := "all"
var _collapsed_groups := {"core": false}
var _instant_only_context := false

var _tab_commands: Button
var _tab_uses: Button
var _tab_step: Button
var _search: LineEdit
var _filter_bar: HBoxContainer
var _filter_all_btn: Button
var _filter_instant_btn: Button
var _filter_interactive_btn: Button
var _commands_box: VBoxContainer
var _uses_box: VBoxContainer
var _step_box: VBoxContainer
var _commands_scroll: ScrollContainer
var _uses_scroll: ScrollContainer
var _step_scroll: ScrollContainer
var _footer_label: Label


func _ready() -> void:
	custom_minimum_size = Vector2(280, 0)
	clip_contents = true
	_build_ui()
	_select_tab("commands")


func set_host_catalog(operations: Array) -> void:
	_operations = operations.duplicate(true)
	if _tab_commands != null:
		_tab_commands.text = "Commands · %d" % _operations.size()
	_update_yield_filter_counts()
	if _footer_label != null:
		_footer_label.text = "Rebuilt Enhanced · %d built-in commands" % _operations.size()
	_render_commands()


func set_action_context(allowed_contexts: Array) -> void:
	var has_interactive := false
	for c in allowed_contexts:
		if str(c) in ["action", "encounter", "spell", "item"]:
			has_interactive = true
	_instant_only_context = not allowed_contexts.is_empty() and not has_interactive
	_render_commands()


func set_yield_filter(mode: String) -> void:
	_yield_filter = mode
	if _filter_all_btn != null: _filter_all_btn.set_pressed_no_signal(mode == "all")
	if _filter_instant_btn != null: _filter_instant_btn.set_pressed_no_signal(mode == "instant")
	if _filter_interactive_btn != null: _filter_interactive_btn.set_pressed_no_signal(mode == "interactive")
	_render_commands()


func set_group_collapsed(group_key: String, collapsed: bool) -> void:
	_collapsed_groups[group_key] = collapsed
	_render_commands()


func set_uses(used_by: Array, references: Array) -> void:
	if _tab_uses != null:
		_tab_uses.text = "Uses (%d)" % used_by.size()
	_render_uses(used_by, references)


func set_selected_step(statement: Dictionary) -> void:
	_selected_step = statement.duplicate(true)
	_render_step_inspector()


func show_tab(tab_name: String) -> void:
	_select_tab(tab_name)


func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", 7)
	add_child(root)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	root.add_child(tabs)

	_tab_commands = _make_tab_button("Commands", "commands")
	_tab_uses = _make_tab_button("Uses (0)", "uses")
	_tab_step = _make_tab_button("Selected step", "step")
	tabs.add_child(_tab_commands)
	tabs.add_child(_tab_uses)
	tabs.add_child(_tab_step)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_child(spacer)

	var collapse := Button.new()
	collapse.text = "▸"
	collapse.tooltip_text = "Collapse drawer"
	collapse.pressed.connect(func(): collapse_requested.emit())
	tabs.add_child(collapse)

	_search = LineEdit.new()
	_search.placeholder_text = "Search 34 commands..."
	_search.text_changed.connect(func(_t): _render_commands())
	root.add_child(_search)

	_filter_bar = HBoxContainer.new()
	_filter_bar.add_theme_constant_override("separation", 4)
	root.add_child(_filter_bar)
	_filter_all_btn = _make_filter_pill("All", "all", true)
	_filter_instant_btn = _make_filter_pill("Instant", "instant", false)
	_filter_interactive_btn = _make_filter_pill("Interactive", "interactive", false)
	_filter_bar.add_child(_filter_all_btn)
	_filter_bar.add_child(_filter_instant_btn)
	_filter_bar.add_child(_filter_interactive_btn)

	_commands_scroll = _make_scroll()
	_commands_box = _make_vbox()
	_commands_scroll.add_child(_commands_box)
	root.add_child(_commands_scroll)

	_uses_scroll = _make_scroll()
	_uses_box = _make_vbox()
	_uses_scroll.add_child(_uses_box)
	root.add_child(_uses_scroll)

	_step_scroll = _make_scroll()
	_step_box = _make_vbox()
	_step_scroll.add_child(_step_box)
	root.add_child(_step_scroll)

	_footer_label = Label.new()
	_footer_label.text = "Rebuilt Enhanced · 9 built-in commands"
	_footer_label.clip_text = true
	_footer_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_footer_label.add_theme_font_size_override("font_size", 10)
	_footer_label.add_theme_color_override("font_color", Color("#849ab0"))
	root.add_child(_footer_label)


func _make_tab_button(label: String, tab_id: String) -> Button:
	var btn := Button.new()
	btn.text = label
	btn.toggle_mode = true
	btn.add_theme_font_size_override("font_size", 12)
	btn.pressed.connect(func(): _select_tab(tab_id))
	return btn


func _make_scroll() -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return scroll


func _make_vbox() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 6)
	return box


func _select_tab(tab_name: String) -> void:
	_active_tab = tab_name
	_tab_commands.set_pressed_no_signal(tab_name == "commands")
	_tab_uses.set_pressed_no_signal(tab_name == "uses")
	_tab_step.set_pressed_no_signal(tab_name == "step")
	_search.visible = tab_name == "commands"
	if _filter_bar != null: _filter_bar.visible = tab_name == "commands"
	_commands_scroll.visible = tab_name == "commands"
	_uses_scroll.visible = tab_name == "uses"
	_step_scroll.visible = tab_name == "step"
	if _footer_label != null:
		if tab_name == "commands":
			_footer_label.text = "Rebuilt Enhanced · %d built-in commands" % _operations.size()
		elif tab_name == "uses":
			_footer_label.text = "Derived callers & links · Always up to date"
		else:
			_footer_label.text = "Edits sync 1:1 with GDScript Code"


func _make_filter_pill(label: String, mode: String, active: bool) -> Button:
	var btn := Button.new()
	btn.text = label
	btn.toggle_mode = true
	btn.button_pressed = active
	btn.add_theme_font_size_override("font_size", 10)
	btn.pressed.connect(func(): set_yield_filter(mode))
	return btn


func _update_yield_filter_counts() -> void:
	if _filter_all_btn == null: return
	var total := _operations.size()
	var interactive := 0
	for raw in _operations:
		if bool((raw as Dictionary).get("yields", false)):
			interactive += 1
	var instant := total - interactive
	_filter_all_btn.text = "All %d" % total
	_filter_instant_btn.text = "Instant %d" % instant
	_filter_interactive_btn.text = "Interactive %d" % interactive
	if _search != null:
		_search.placeholder_text = "Search %d commands..." % total


func _render_commands() -> void:
	if _commands_box == null: return
	for child in _commands_box.get_children(): child.queue_free()
	var filter := _search.text.strip_edges().to_lower() if _search != null else ""
	var grouped := {}
	for entry in GROUP_ORDER:
		grouped[entry[0]] = []
	for raw in _operations:
		var op: Dictionary = raw as Dictionary
		var op_name := str(op.get("name", ""))
		var summary := str(op.get("summary", ""))
		var yields := bool(op.get("yields", false))
		if _yield_filter == "instant" and yields: continue
		if _yield_filter == "interactive" and not yields: continue
		if not filter.is_empty() and not op_name.to_lower().contains(filter) and not summary.to_lower().contains(filter):
			continue
		var grp := str(op.get("group", "core"))
		if not grouped.has(grp): grouped[grp] = []
		(grouped[grp] as Array).append(op)

	for entry in GROUP_ORDER:
		var grp_key: String = entry[0]
		var grp_title: String = entry[1]
		var grp_color := Color(str(entry[2]))
		var ops: Array = grouped.get(grp_key, [])
		if ops.is_empty(): continue
		var collapsed := bool(_collapsed_groups.get(grp_key, false)) and filter.is_empty()
		var hdr := Button.new()
		hdr.flat = true
		hdr.alignment = HORIZONTAL_ALIGNMENT_LEFT
		hdr.text = "%s %s (%d)" % ["▸" if collapsed else "▾", grp_title, ops.size()]
		hdr.add_theme_font_size_override("font_size", 11)
		hdr.add_theme_color_override("font_color", grp_color)
		hdr.pressed.connect(func():
			_collapsed_groups[grp_key] = not bool(_collapsed_groups.get(grp_key, false))
			_render_commands())
		_commands_box.add_child(hdr)
		if collapsed: continue
		for op in ops:
			_commands_box.add_child(_build_command_card(op))


func _build_command_card(op: Dictionary) -> PanelContainer:
	var op_name := str(op.get("name", ""))
	var yields := bool(op.get("yields", false))
	var dimmed := yields and _instant_only_context
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var st := StyleBoxFlat.new()
	st.bg_color = Color("#0c1118") if dimmed else Color("#0a1219")
	st.border_color = Color("#4a3338") if dimmed else (Color("#9a6c1a") if yields else Color("#1e2d3b"))
	st.set_border_width_all(1)
	st.set_corner_radius_all(4)
	st.set_content_margin_all(6)
	card.add_theme_stylebox_override("panel", st)
	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 3)
	card.add_child(vbox)

	# Full signature + return type on its own wrapped row so return types never ellipsize or collide with badges
	var sig := Label.new()
	sig.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sig.custom_minimum_size = Vector2(10, 0)
	sig.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sig.text = _format_signature(op)
	sig.tooltip_text = _full_signature_tooltip(op)
	sig.add_theme_color_override("font_color", Color("#9b8656") if dimmed else (Color("#ffd37a") if yields else Color("#9dcfff")))
	sig.add_theme_font_size_override("font_size", 10)
	vbox.add_child(sig)

	# Summary or high-contrast Instant-only reason text (kept full opacity >= 8:1 contrast!)
	var desc := Label.new()
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc.custom_minimum_size = Vector2(10, 0)
	desc.text = "Unavailable in Instant hooks" if dimmed else _author_summary_for(op_name, str(op.get("summary", "")))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_color_override("font_color", Color("#ff9cad") if dimmed else Color("#9eb1c2"))
	desc.add_theme_font_size_override("font_size", 10)
	vbox.add_child(desc)

	var foot := HBoxContainer.new()
	foot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_theme_constant_override("separation", 6)
	vbox.add_child(foot)

	var badge := Label.new()
	badge.text = "PROMPTS" if yields else "INSTANT"
	badge.add_theme_font_size_override("font_size", 9)
	badge.add_theme_color_override("font_color", Color("#9a8048") if dimmed else (Color("#ffd37a") if yields else Color("#cfb7ff")))
	foot.add_child(badge)

	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(sp)

	var insert_btn := Button.new()
	insert_btn.text = "+ Insert"
	insert_btn.flat = true
	insert_btn.disabled = dimmed
	insert_btn.add_theme_font_size_override("font_size", 10)
	insert_btn.add_theme_color_override("font_color", Color("#5eead4"))
	insert_btn.add_theme_color_override("font_disabled_color", Color("#4e6172"))
	insert_btn.pressed.connect(func(): insert_snippet_requested.emit(_snippet_for(op), op_name))
	foot.add_child(insert_btn)
	return card


func _render_uses(used_by: Array, references: Array) -> void:
	if _uses_box == null: return
	for child in _uses_box.get_children(): child.queue_free()
	_add_section_heading(_uses_box, "CALLED BY (%d %s)" % [used_by.size(), "TRIGGER" if used_by.size() == 1 else "TRIGGERS"])
	if used_by.is_empty():
		_add_muted_note(_uses_box, "No Action Points, XAPs, or Encounters call this action yet.")
	for raw in used_by:
		var r: Dictionary = raw as Dictionary
		var card := _make_info_card()
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 6)
		card.add_child(row)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 1)
		row.add_child(info)
		var src := str(r.get("source", ""))
		var title := Label.new()
		title.text = _friendly_source_name(src)
		title.add_theme_color_override("font_color", Color("#edf4fb"))
		title.add_theme_font_size_override("font_size", 12)
		info.add_child(title)
		var sub := Label.new()
		sub.text = _friendly_field_name(str(r.get("field", "")))
		sub.add_theme_color_override("font_color", Color("#9eb1c2"))
		sub.add_theme_font_size_override("font_size", 10)
		info.add_child(sub)
		var open_btn := Button.new()
		open_btn.text = "Open"
		open_btn.pressed.connect(func(): caller_open_requested.emit(src))
		row.add_child(open_btn)
		_uses_box.add_child(card)

	_add_section_heading(_uses_box, "OUTGOING REFERENCES (%d)" % references.size())
	if references.is_empty():
		_add_muted_note(_uses_box, "No items, battles, treasures, or helpers referenced yet.")
	for raw in references:
		var r: Dictionary = raw as Dictionary
		var card := _make_info_card()
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 6)
		card.add_child(row)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 1)
		row.add_child(info)
		var friendly := _friendly_target(str(r.get("targetId", "")), str(r.get("targetKind", "")))
		var title := Label.new()
		title.text = friendly[0]
		title.add_theme_color_override("font_color", Color("#edf4fb"))
		title.add_theme_font_size_override("font_size", 12)
		info.add_child(title)
		var sub := Label.new()
		sub.text = friendly[1]
		sub.add_theme_color_override("font_color", Color("#9eb1c2"))
		sub.add_theme_font_size_override("font_size", 10)
		info.add_child(sub)
		var status := str(r.get("resolution", r.get("status", "resolved"))).to_lower()
		var badge := Label.new()
		badge.text = "Resolved" if status == "resolved" else status.capitalize()
		badge.add_theme_color_override("font_color", Color("#a7f3c3") if status == "resolved" else Color("#ff9cad"))
		badge.add_theme_font_size_override("font_size", 10)
		row.add_child(badge)
		_uses_box.add_child(card)


func _render_step_inspector() -> void:
	if _step_box == null: return
	for child in _step_box.get_children(): child.queue_free()
	if _selected_step.is_empty():
		_add_muted_note(_step_box, "Select a step card in Visual Outline to edit its fields here.")
		return
	var kind := str(_selected_step.get("kind", ""))
	_add_section_heading(_step_box, "SELECTED STEP · %s" % kind.to_upper())
	if kind == "operation" and str(_selected_step.get("operation", "")) == "show_text":
		var args: Dictionary = _selected_step.get("arguments", {}) as Dictionary
		var txt_expr: Dictionary = args.get("text", {}) as Dictionary
		var txt_val: String = str((txt_expr.get("value", {}) as Dictionary).get("value", ""))
		var edit := TextEdit.new()
		edit.custom_minimum_size = Vector2(0, 96)
		edit.text = txt_val
		_step_box.add_child(edit)
		var apply_btn := Button.new()
		apply_btn.text = "Apply Text Step"
		apply_btn.pressed.connect(func():
			var next := _selected_step.duplicate(true)
			next["arguments"] = {"text": {"kind": "literal", "value": {"kind": "string", "value": edit.text}}}
			step_updated.emit(next))
		_step_box.add_child(apply_btn)
	elif kind == "comment":
		var line := LineEdit.new()
		line.text = str(_selected_step.get("text", ""))
		_step_box.add_child(line)
		var apply_btn := Button.new()
		apply_btn.text = "Apply Note"
		apply_btn.pressed.connect(func():
			var next := _selected_step.duplicate(true)
			next["text"] = line.text
			step_updated.emit(next))
		_step_box.add_child(apply_btn)
	else:
		_add_muted_note(_step_box, "Edit complex expressions or branches directly in Code View or Split View; Outline stays synchronized.")


func _add_section_heading(parent: VBoxContainer, text: String) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_color_override("font_color", Color("#9dcfff"))
	lbl.add_theme_font_size_override("font_size", 10)
	parent.add_child(lbl)


func _add_muted_note(parent: VBoxContainer, text: String) -> void:
	var lbl := Label.new()
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_color_override("font_color", Color("#9eb1c2"))
	lbl.add_theme_font_size_override("font_size", 11)
	parent.add_child(lbl)


static func _make_info_card() -> PanelContainer:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var st := StyleBoxFlat.new()
	st.bg_color = Color("#0a1219")
	st.border_color = Color("#1e2d3b")
	st.set_border_width_all(1)
	st.set_corner_radius_all(4)
	st.set_content_margin_all(7)
	card.add_theme_stylebox_override("panel", st)
	return card


static func _friendly_source_name(src: String) -> String:
	var parts := src.split(":")
	if parts.size() >= 4 and parts[0] == "action-point":
		var kind := "Land" if parts[1] == "land" else "Dungeon"
		return "Action Point %s · %s %s" % [parts[3], kind, parts[2]]
	if parts.size() >= 2 and parts[0] == "extra-action-point":
		return "Extra AP %s" % parts[1]
	if parts.size() >= 4 and parts[0] == "simple-encounter" and parts[2] == "result":
		return "Simple Encounter %s · Result %d" % [parts[1], parts[3].to_int() + 1]
	if parts.size() >= 2 and parts[0] == "simple-encounter":
		return "Simple Encounter %s" % parts[1]
	if parts.size() >= 4 and parts[0] == "complex-encounter" and parts[2] == "result":
		return "Complex Encounter %s · Result %d" % [parts[1], parts[3].to_int() + 1]
	if parts.size() >= 2 and parts[0] == "complex-encounter":
		return "Complex Encounter %s" % parts[1]
	if src.begins_with("scenario-action:"):
		return src.trim_prefix("scenario-action:")
	if src.begins_with("status-effect:"):
		return "Status Effect · %s" % src.trim_prefix("status-effect:")
	if src.begins_with("classic.spell."):
		return "Spell #%s" % src.trim_prefix("classic.spell.")
	if src.begins_with("classic.item."):
		return "Item #%s" % src.trim_prefix("classic.item.")
	if src.begins_with("classic.monster."):
		return "Monster #%s" % src.trim_prefix("classic.monster.")
	return src


static func _friendly_field_name(field: String) -> String:
	var re := RegEx.new()
	re.compile("timeline\\[(\\d+)\\]")
	var m := re.search(field)
	if m != null:
		return "Step %d · Call Scenario Action" % (m.get_string(1).to_int() + 1)
	if field.begins_with("body["):
		return "Called inside Scenario Action"
	return field


static func _friendly_target(target_id: String, target_kind: String) -> Array[String]:
	if target_id.begins_with("scenario-action:"):
		var slug := target_id.trim_prefix("scenario-action:")
		var role := "Private Helper" if slug.begins_with("_") else "Scenario Action"
		return [slug, role]
	if target_id.begins_with("status-effect:"):
		return [target_id.trim_prefix("status-effect:"), "Status Effect"]
	var clean_kind := target_kind.replace("-", " ").capitalize()
	return [target_id, clean_kind]


static func _format_signature(op: Dictionary) -> String:
	var op_name := str(op.get("name", ""))
	if op_name == "choose":
		return "match choose(prompt, opts):"
	var param_parts: Array[String] = []
	for raw in op.get("params", []):
		var p: Dictionary = raw as Dictionary
		var pn := str(p.get("name", ""))
		param_parts.append("%s?" % pn if bool(p.get("optional", false)) else pn)
	var ret := str(op.get("returnType", "void"))
	var suffix := "" if ret == "void" or ret.is_empty() else " -> %s" % ret
	return "%s(%s)%s" % [op_name, ", ".join(param_parts), suffix]


static func _full_signature_tooltip(op: Dictionary) -> String:
	var op_name := str(op.get("name", ""))
	var parts: Array[String] = []
	for raw in op.get("params", []):
		var p: Dictionary = raw as Dictionary
		var pn := str(p.get("name", ""))
		var pt := str(p.get("typeName", ""))
		parts.append("%s%s: %s" % [pn, "?" if bool(p.get("optional", false)) else "", pt])
	var ret := str(op.get("returnType", "void"))
	var kind := "Interactive (prompts player)" if bool(op.get("yields", false)) else "Instant (no prompts)"
	return "%s(%s) -> %s\n%s\n%s" % [op_name, ", ".join(parts), ret, kind, str(op.get("summary", ""))]


static func _author_summary_for(op_name: String, fallback: String) -> String:
	return {
		"show_text": "Display narration text in the adventure log.",
		"choose": "Ask the player to pick an option and branch on the chosen label.",
		"start_battle": "Launch a Battle and continue after combat and rewards finish.",
		"grant_item": "Give an Item to a party target (e.g. \"lead\") or character.",
		"grant_treasure": "Open a Treasure reward chest for the party.",
		"take_gold": "Spend gold from the party; returns true if the party can afford it.",
		"advance_time": "Advance the adventure clock by minutes (runs aging checks if crossed).",
		"read_state": "Read a persistent World, Map, or Party variable by key.",
		"write_state": "Save a value into a persistent World, Map, or Party variable.",
	}.get(op_name, fallback)


static func _snippet_for(op: Dictionary) -> String:
	var op_name := str(op.get("name", ""))
	var presets := {
		"show_text": "    show_text(\"Narration text here.\")\n",
		"choose": "    match choose(\"Choose an option:\", [\"Continue\", \"Leave\"]):\n        \"Continue\":\n            show_text(\"You press onward.\")\n        \"Leave\":\n            return\n",
		"start_battle": "    start_battle(Battle(1))\n",
		"grant_item": "    grant_item(\"lead\", Item(1), false)\n",
		"grant_treasure": "    grant_treasure(Treasure(1))\n",
		"take_gold": "    var paid: bool = take_gold(10)\n    if paid:\n        show_text(\"Paid 10 gold.\")\n",
		"advance_time": "    advance_time(60)\n",
		"read_state": "    var flag_val: String = read_state(\"campaign\", \"global\", \"flag_name\")\n",
		"write_state": "    write_state(\"campaign\", \"global\", \"flag_name\", \"1\")\n",
		"apply_effect": "    apply_effect(ctx.caster, StatusEffect.dire_bear_form, 10, 1)\n",
		"has_effect": "    var active: bool = has_effect(ctx.actor, StatusEffect.dire_bear_form)\n",
		"pick_companion": "    var ally: Companion = pick_companion(\"Choose a companion:\", \"available\", true)\n",
		"pick_from_list": "    var idx: int = pick_from_list(\"Choose an option:\", [\"First\", \"Second\"])\n",
		"summon_companion": "    summon_companion(ally, {\"x\": 3, \"y\": 4})\n",
		"grant_companion_xp": "    grant_companion_xp(ally, 100)\n",
		"actor_hp": "    var hp: int = actor_hp(ctx.actor)\n",
		"damage_actor": "    damage_actor(ctx.target, 6, \"fire\")\n",
		"heal_actor": "    heal_actor(ctx.actor, 10)\n",
	}
	if presets.has(op_name): return presets[op_name]
	var args: Array[String] = []
	for raw in op.get("params", []):
		var p: Dictionary = raw as Dictionary
		if not bool(p.get("optional", false)):
			args.append(str(p.get("name", "arg")))
	return "    %s(%s)\n" % [op_name, ", ".join(args)]
