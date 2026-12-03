extends GridContainer

signal ban_toggled(identity: String, checked: bool)

const CHOICE_WIDTH := 220.0
const ROW_HEIGHT := 30.0

var _enabled := false
var _query := ""
## Slots the rule catalog reports as empty or as the unchanged application template stay folded
## until the author asks for them; populated or unknown slots always show, named or not.
var show_unused := false


func _ready() -> void:
	# Columns follow the card's width only; the card then ends at its last row.
	get_parent().resized.connect(_fit_columns)


func _fit_columns() -> void:
	var fitted := clampi(int(get_parent().size.x / CHOICE_WIDTH), 1, 4)
	if fitted != columns: columns = fitted


## Unused slots the toggle folds away: those the current filter would otherwise show, excluding
## one the author names by number (that one shows regardless).
func unused_count() -> int:
	return get_children().filter(func(child: CheckBox): return _is_unused(child) and _match(child) == "name").size()


func _is_unused(child: CheckBox) -> bool:
	return bool(child.get_meta("vacant", false)) and not child.button_pressed


func set_choices(catalog: Array, bans: Array) -> Array:
	var focus := get_viewport().gui_get_focus_owner()
	var focused_identity := str(focus.get_meta("identity", "")) if focus != null else ""
	for child in get_children():
		remove_child(child)
		child.queue_free()
	var missing: Array = bans.duplicate()
	for row in catalog:
		if int(row.get("classicId", 0)) < 1 or int(row.get("classicId", 0)) > 30: continue
		var identity := str(row.identity)
		var label := str(row.get("displayName", row.get("name", "")))
		if label.strip_edges().is_empty(): label = "Custom %s %d" % [identity.get_slice(".", 1), int(row.authorId)]
		_add_choice(identity, label, identity in bans, false, focused_identity)
		var added := get_child(get_child_count() - 1)
		added.set_meta("vacant", str(row.get("recordContent", "")) in ["empty", "template-only"])
		# The number the author sees (zero-based), not the one-based identity suffix.
		added.set_meta("author_number", str(int(row.authorId)))
		missing.erase(identity)
	# A ban whose definition is gone still reads as the author's numbering: classic.race.30 is Race 29.
	for identity in missing:
		var id := str(identity)
		var classic := id.get_slice(".", id.get_slice_count(".") - 1)
		var known := id.get_slice_count(".") == 3 and classic.is_valid_int()
		var label := "%s %d · missing definition" % [id.get_slice(".", 1).capitalize(), int(classic) - 1] if known else "%s · missing definition" % id
		_add_choice(id, label, true, true, focused_identity)
		if known: get_child(get_child_count() - 1).set_meta("author_number", str(int(classic) - 1))
	_fit_columns.call_deferred()
	return missing


func set_enabled(enabled: bool) -> void:
	_enabled = enabled
	for child in get_children(): child.disabled = not enabled


func clear_choices() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()


func _add_choice(identity: String, label: String, checked: bool, missing: bool, focused_identity: String) -> void:
	var check := CheckBox.new()
	check.theme_type_variation = "ScenarioBan"
	check.text = label
	check.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	check.custom_minimum_size.y = ROW_HEIGHT
	check.clip_text = true
	check.button_pressed = checked
	check.disabled = not _enabled
	check.set_meta("identity", identity)
	check.tooltip_text = "Exact imported ban; uncheck to remove it explicitly." if missing else label + " · checked means blocked from playing"
	check.toggled.connect(func(value: bool): _tint(check); ban_toggled.emit(identity, value))
	_tint.call_deferred(check)
	add_child(check)
	if identity == focused_identity:
		call_deferred("_restore_focus", check)


# A blocked race or caste reads in the problem colour on a faint problem-coloured row, so the
# blocks stand out in a long list.
func _tint(check: CheckBox) -> void:
	if not is_instance_valid(check): return
	var problem := get_theme_color("problem", "Workbench")
	for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		if check.button_pressed: check.add_theme_color_override(state, problem)
		else: check.remove_theme_color_override(state)
	for state in ["pressed", "hover_pressed"]:
		check.remove_theme_stylebox_override(state)
		var box := check.get_theme_stylebox(state).duplicate() as StyleBoxFlat
		if not check.button_pressed or box == null: continue
		box.bg_color = Color(problem, 0.12)
		check.add_theme_stylebox_override(state, box)


func _restore_focus(check: CheckBox) -> void:
	if is_instance_valid(check) and check.is_inside_tree(): check.grab_focus()


func filter_choices(query: String) -> void:
	_query = query.strip_edges()
	for child in get_children():
		# An unused slot stays folded unless the author shows unused slots or names it by number.
		var kind := _match(child)
		child.visible = kind != "" and (show_unused or kind == "number" or not _is_unused(child))
	_fit_columns()


## How a row matches the filter: "name" (or no filter), "number", or "" for no match. A query of
## digits matches only the author number, so "2" does not find Custom Race 20; "02" and "+2" read as 2.
func _match(child: CheckBox) -> String:
	if _query.is_empty(): return "name"
	if _query.is_valid_int(): return "number" if str(child.get_meta("author_number", "")) == str(int(_query)) else ""
	return "name" if child.text.to_lower().contains(_query.to_lower()) else ""


func set_show_unused(shown: bool) -> void:
	show_unused = shown
	filter_choices(_query)

func choice_for(identity: String) -> CheckBox:
	for child in get_children():
		if child.get_meta("identity", "") == identity:
			child.visible = true
			return child
	return null
