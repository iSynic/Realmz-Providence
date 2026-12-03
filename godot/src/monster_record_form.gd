extends MarginContainer

signal set_requested(set_id: int)
signal field_edited(path: String, value: Variant)
signal description_edited(text: String)
signal bestiary_edited(hidden: bool)
signal action_requested(action: String)
signal reference_requested(path: String)
signal reference_open_requested(path: String)
signal apply_requested
signal discard_requested
signal preferred_id_edited(value: Variant)
signal script_hooks_apply_requested(owner_kind: String, owner_id: String, hooks: Dictionary)
signal script_hook_preview_requested(hook_key: String, action_id: String)
signal script_hook_open_action_requested(action_id: String)
signal script_hook_open_effect_requested(effect_id: String)
signal script_hook_new_action_requested(required_context: String)

const ScriptHooksPanelScript = preload("res://src/record_script_hooks_panel.gd")
const SETS := {"Normal": 0, "Monster": 1, "Mega": -1}
var _fields: Array[Node] = []
var _set_group := ButtonGroup.new()
var _section_group := ButtonGroup.new()
var _binding := false
var _editing := false
var _normal_available := false
var _issues: Array = []
var _description_scope := ""
var _script_hooks_target := "classic-compatible"
var _library_context := false
var _hooks_section_btn: Button
var _hooks_panel: ScriptHooksPanelScript


const TRAIT_COLUMN := 200.0
const COPY_HINT := "Allocation reviews occupied IDs before a scenario copy."
var _copy_hint := COPY_HINT
var _copy_pending := false


func _ready() -> void:
	var controls = preload("res://theme/scenario_control_theme.gd").new()
	(%Description as TextEdit).add_theme_color_override("font_readonly_color", Color(controls.get_color("font_readonly_color", "TextEdit"), 0.58))
	(%Description as TextEdit).add_theme_stylebox_override("read_only", controls.get_stylebox("read_only", "TextEdit"))
	for child in find_children("*", "", true, false):
		if child.has_method("bind_record"):
			_fields.append(child)
			if child.field_path.begins_with("attacks.") and int(child.field_path.get_slice(".", 2)) < 2:
				child.get_node("Value").text_changed.connect(func(_text): _dim_unused_attacks())
			child.field_edited.connect(func(path: String, value: Variant): field_edited.emit(path, value))
			child.reference_requested.connect(func(path: String): reference_requested.emit(path))
			child.reference_open_requested.connect(func(path: String): reference_open_requested.emit(path))
	for node_name in SETS:
		var button := get_node("Content/SetPanel/MonsterSetToolbar/Sets/" + str(node_name)) as Button
		button.button_group = _set_group
		button.pressed.connect(func(): set_requested.emit(int(SETS[node_name])))
	for button: Button in %Sections.get_children():
		button.button_group = _section_group
		button.pressed.connect(show_section.bind(str(button.name)))
	%Sections/Overview.set_pressed_no_signal(true)
	%Description.text_changed.connect(func():
		if _editing and not _binding: description_edited.emit(%Description.text))
	%HideFromBestiary.toggled.connect(func(value: bool):
		if _editing and not _binding: bestiary_edited.emit(value))
	%ApplyDraft.pressed.connect(func(): apply_requested.emit())
	%DiscardDraft.pressed.connect(func(): discard_requested.emit())
	%FirstError.pressed.connect(focus_first_error)
	%PreferredScenarioId.text_changed.connect(func(text: String):
		if _editing and not _binding: preferred_id_edited.emit(int(text) if text.is_valid_int() else (0 if text.strip_edges().is_empty() else text)))
	%BodyScroll.resized.connect(_sync_stacked_attacks)
	$Content/BodyScroll/Pages/Overview.minimum_size_changed.connect(_sync_stacked_attacks)
	for button_name in ["CopyToLibrary", "Duplicate", "ClearSelection"]:
		get_node("Content/MonsterRecordActions/" + button_name).pressed.connect(func(): action_requested.emit(button_name))
	for button_name in ["Customize", "Transfer", "Restore"]:
		get_node("Content/MonsterRecordActions/" + button_name).pressed.connect(func(): action_requested.emit(button_name))
	%Variants.pressed.connect(func(): action_requested.emit("Variants"))
	%AddVariant.pressed.connect(func(): action_requested.emit("Variants"))
	%Switch.pressed.connect(func(): action_requested.emit("Switch"))
	%UsedBy.pressed.connect(func(): action_requested.emit("UsedBy"))
	%ChooseIcon.pressed.connect(func(): reference_requested.emit("iconId"))
	%OpenIcon.pressed.connect(func(): reference_open_requested.emit("iconId"))
	$Content/BodyScroll/Pages/Overview/StatsAndBehavior.resized.connect(_fit_behavior_columns)
	_mount_script_hooks()
	clear_projection()


# Behavior columns are at least 240 px where the pane allows, start-aligned, and share a wide
# pane's spare width up to 320 px; pickers inside them stop at 220 px.
func _fit_behavior_columns() -> void:
	var grid := $Content/BodyScroll/Pages/Overview/StatsAndBehavior/MonsterBehavior/Body/Fields as GridContainer
	# Measured from the shared row, not the pane, so a column never holds the pane at its own width.
	var row := $Content/BodyScroll/Pages/Overview/StatsAndBehavior as HBoxContainer
	var pane := row.get_node("MonsterBehavior") as Control
	var width := (row.size.x - row.get_theme_constant("separation")) / 2.0 - pane.get_theme_stylebox("panel").get_minimum_size().x
	var gap := grid.get_theme_constant("h_separation")
	var column := mini(320, int((width - gap * (grid.columns - 1)) / grid.columns))
	for field: Control in grid.get_children():
		field.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		field.custom_minimum_size.x = column
		for picker_name in ["Reference", "Choice"]:
			var picker := field.get_node_or_null(picker_name) as Control
			if picker == null: continue
			picker.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			picker.custom_minimum_size.x = mini(220, column)


func set_projection(result: Dictionary, normal_not_on_menu: Variant = null) -> void:
	clear_projection()
	_binding = true
	var record: Dictionary = result.get("monster", {})
	if record.is_empty():
		_binding = false
		return
	for button: Button in %Sections.get_children(): button.disabled = false
	for field in _fields:
		field.bind_record(record)
		if field.field_path.begins_with("spells.") or field.field_path.begins_with("items."):
			field.bind_slot_preview(result.get("slotPreview", {}).get(field.field_path.get_slice(".", 0)))
	_dim_unused_attacks()
	var description: Variant = result.get("description")
	(%Description as TextEdit).text = str(description.get("text", "")) if description is Dictionary else ""
	var set_id := int(result.get("setId", 0))
	var names := {0: "Normal", 1: "Monster", -1: "Mega"}
	(%RecordStatus as Label).text = "Monster %d · %s · Read-only inspection; authoring not connected" % [int(record.get("nativeId", -1)), names.get(set_id, "Unknown set")]
	_show_sets(set_id, [], false)
	(%HideFromBestiary as CheckBox).set_pressed_no_signal(normal_not_on_menu != null and bool(normal_not_on_menu))
	(%HideFromBestiary as CheckBox).tooltip_text = "Normal set value; read-only." if normal_not_on_menu != null else "Normal bestiary flag unavailable."
	(%AppearanceStatus as Label).text = "Loading artwork…"
	(%ChooseIcon as Button).text = "Change artwork…"
	(%ChooseIcon as Button).tooltip_text = "Icon %d" % int(record.get("iconId", 0))
	_binding = false


func set_library_template(record: Dictionary, description: String) -> void:
	clear_projection()
	$Content/MonsterRecordActions.hide()
	$Content/SetPanel.hide()
	%RecordStatus.hide()
	for field in _fields:
		field.bind_record(record)
	(%Description as TextEdit).text = description


# A failed read keeps its error; only an unknown record is worded as an absent variant.
func show_missing(set_id: int, native_id: int, message: String) -> void:
	clear_projection()
	var set_name := str(SETS.find_key(set_id)) if SETS.values().has(set_id) else "this"
	var absent := native_id >= 0 and message.contains("was not found")
	(%RecordStatus as Label).text = "Monster %d has no %s variant" % [native_id, set_name] if absent else message
	(%RecordStatus as Label).tooltip_text = message
	_show_sets(set_id, SETS.values().filter(func(value): return value != set_id) if absent else [], native_id < 0)


# A set the monster lacks is a state, not a failure: one line and a way to add the variant.
func show_missing_set(set_id: int, display_name: String, available: Array, authoring: bool) -> void:
	clear_projection()
	var set_name := str(SETS.find_key(set_id))
	(%RecordStatus as Label).text = display_name
	%MissingSetMessage.text = "%s has no %s variant" % [display_name, set_name]
	%AddVariant.text = "Add %s variant…" % set_name
	%AddVariant.disabled = not authoring
	%Variants.disabled = not authoring
	_show_body(false)
	_show_sets(set_id, available, false)


# Every set the monster lacks dims; it stays selectable so its absence can be shown and fixed.
func _show_sets(selected: int, available: Array, disabled: bool) -> void:
	for node_name in SETS:
		var button := get_node("Content/SetPanel/MonsterSetToolbar/Sets/" + str(node_name)) as Button
		var present := available.is_empty() or available.has(int(SETS[node_name]))
		button.disabled = disabled or set_requested.get_connections().is_empty()
		button.set_pressed_no_signal(int(SETS[node_name]) == selected)
		button.modulate.a = 1.0 if present else 0.5
		button.tooltip_text = "" if present else "No %s variant · Variants… adds one" % node_name


func mark_absent_sets(available: Array) -> void:
	for node_name in SETS:
		var button := get_node("Content/SetPanel/MonsterSetToolbar/Sets/" + str(node_name)) as Button
		var present := available.is_empty() or available.has(int(SETS[node_name]))
		button.modulate.a = 1.0 if present else 0.5
		button.tooltip_text = "" if present else "No %s variant · Variants… adds one" % node_name


func _show_body(shown: bool) -> void:
	%MissingSet.visible = not shown
	%Sections.visible = shown
	$Content/DraftFooter.visible = shown
	if shown: show_section(current_section())
	else:
		%BodyScroll.hide()
		if _hooks_panel != null: _hooks_panel.hide()


func clear_projection() -> void:
	_copy_hint = COPY_HINT
	_copy_pending = false
	show_validation([])
	if %MissingSet.visible: _show_body(true)
	%AddVariant.disabled = true
	_binding = true
	configure_editing(false)
	for action in ["Customize", "Transfer", "Restore"]:
		get_node("Content/MonsterRecordActions/" + action).disabled = true
		get_node("Content/MonsterRecordActions/" + action).hide()
	set_reward_art([])
	$Content/MonsterRecordActions/ClearSelection.disabled = true
	for field in _fields:
		field.clear_value()
	(%Description as TextEdit).text = ""
	(%Portrait as TextureRect).texture = null
	%FacingPortrait.texture = null
	(%AppearanceStatus as Label).text = "No artwork"
	(%ChooseIcon as Button).text = "Search icon"
	(%RecordStatus as Label).text = "No scenario monster selected."
	(%HideFromBestiary as CheckBox).set_pressed_no_signal(false)
	for node_name in SETS:
		var button := get_node("Content/SetPanel/MonsterSetToolbar/Sets/" + str(node_name)) as Button
		button.disabled = true
		button.set_pressed_no_signal(false)
	%DraftStatus.text = "No record selected."
	%ApplyDraft.disabled = true
	%DiscardDraft.disabled = true
	for button: Button in %Sections.get_children(): button.disabled = true
	if _hooks_panel != null: _hooks_panel.clear_state()
	_binding = false


func set_appearance(appearance: Dictionary) -> void:
	(%Portrait as TextureRect).texture = appearance.get("texture")
	%FacingPortrait.texture = appearance.get("facingTexture")
	var status := str(appearance.get("status", "Appearance unavailable."))
	(%AppearanceStatus as Label).text = status.get_slice(" · ", 0) + " artwork" if appearance.get("texture") != null else "Art unavailable"
	%AppearanceStatus.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	(%AppearanceStatus as Label).tooltip_text = status


func field_count() -> int:
	return _fields.size()


func focus_reference(path: String) -> bool:
	path = path.replace("[", ".").replace("]", "")
	if path == "iconId": show_section("Overview"); %ChooseIcon.grab_focus(); return true
	for field in _fields:
		if field.field_path == path and field.has_node("Reference"):
			var page: Node = field
			while page.get_parent() != $Content/BodyScroll/Pages: page = page.get_parent()
			show_section(str(page.name))
			$Content/BodyScroll.ensure_control_visible(field)
			field.get_node("Reference").grab_focus()
			return true
	return false


func set_reward_art(art: Array) -> void:
	for field in _fields:
		if not field.field_path.begins_with("money."):
			continue
		var slot := int(field.field_path.get_slice(".", 1))
		var icon := field.get_node("Icon") as TextureRect
		icon.texture = art[slot].get("texture") if art.size() == 3 else null
		icon.tooltip_text = "%s · %s" % [field.field_label, str(art[slot].get("status", "Artwork unavailable")) if art.size() == 3 else "Artwork unavailable"]


func configure_editing(enabled: bool, normal_available := false) -> void:
	_editing = enabled
	for field in _fields: field.configure_editing(enabled)
	%Description.editable = enabled
	%PreferredScenarioId.editable = enabled
	%HideFromBestiary.disabled = not enabled or not normal_available
	_normal_available = normal_available
	_sync_bestiary_tooltip()
	for button_name in ["CopyToLibrary", "Duplicate", "ClearSelection"]:
		get_node("Content/MonsterRecordActions/" + button_name).disabled = not enabled
	%Variants.disabled = not enabled
	%Switch.disabled = not enabled
	%UsedBy.disabled = not enabled
	%ChooseIcon.disabled = not enabled
	%OpenIcon.disabled = not enabled
	if enabled: %RecordStatus.text = %RecordStatus.text.replace("Read-only inspection; authoring not connected", "Scenario")


func show_section(section: String) -> void:
	if %MissingSet.visible: return
	var is_hooks := section == "ScriptHooks" and _script_hooks_target == "rebuilt-enhanced" and not _library_context
	%BodyScroll.visible = not is_hooks
	if _hooks_panel != null:
		_hooks_panel.visible = is_hooks
	for btn: Button in %Sections.get_children():
		btn.set_pressed_no_signal(str(btn.name) == ("ScriptHooks" if is_hooks else section))
	if not is_hooks:
		for page: Control in $Content/BodyScroll/Pages.get_children(): page.visible = str(page.name) == section
		_sync_stacked_attacks()
		%BodyScroll.scroll_vertical = 0


# When the body has room for both, Attacks & traits show under Overview instead of leaving the
# column empty. Traits flow into as many 200 px columns as fit, so they ask for one column at
# least; Attacks and Traits share a row only when Traits would still get two columns there.
func _sync_stacked_attacks() -> void:
	if not is_inside_tree(): return
	var traits := %Layout.get_node("TraitsPanel") as Control
	var flow := traits.get_node("Body/Fields") as Control
	var two_columns: float = traits.get_combined_minimum_size().x - flow.get_combined_minimum_size().x + 2 * TRAIT_COLUMN + flow.get_theme_constant("h_separation")
	%Layout.vertical = %BodyScroll.size.x < %Layout.get_node("AttacksPanel").get_combined_minimum_size().x + %Layout.get_theme_constant("separation") + two_columns
	if not %BodyScroll.visible or not $Content/BodyScroll/Pages/Overview.visible: return
	var pages := $Content/BodyScroll/Pages
	var needed: float = pages.get_node("Overview").get_combined_minimum_size().y + pages.get_theme_constant("separation") + pages.get_node("Attacks").get_combined_minimum_size().y
	pages.get_node("Attacks").visible = needed <= %BodyScroll.size.y


# An attack with no damage is unused: its Form and Special recede but stay editable.
func _dim_unused_attacks() -> void:
	var values := {}
	for field in _fields:
		if field.field_path.begins_with("attacks."): values[field.field_path] = field
	for attack in 5:
		var unused := true
		for slot in 2:
			var damage: Control = values.get("attacks.%d.%d" % [attack, slot])
			if damage != null and str(damage.get_node("Value").text).strip_edges() not in ["", "0"]: unused = false
		for slot in [2, 3]:
			var picker: Control = values.get("attacks.%d.%d" % [attack, slot])
			if picker != null: picker.modulate.a = 0.6 if unused else 1.0


func current_section() -> String:
	if _hooks_panel != null and _hooks_panel.visible:
		return "ScriptHooks"
	for page: Control in $Content/BodyScroll/Pages.get_children():
		if page.visible: return str(page.name)
	return "Overview"


func _mount_script_hooks() -> void:
	_hooks_section_btn = Button.new()
	_hooks_section_btn.name = "ScriptHooks"
	_hooks_section_btn.text = "Script hooks"
	_hooks_section_btn.toggle_mode = true
	_hooks_section_btn.visible = false
	_hooks_section_btn.button_group = _section_group
	_hooks_section_btn.pressed.connect(show_section.bind("ScriptHooks"))
	%Sections.add_child(_hooks_section_btn)

	_hooks_panel = ScriptHooksPanelScript.new()
	_hooks_panel.configure("monster")
	_hooks_panel.visible = false
	_hooks_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hooks_panel.custom_minimum_size = Vector2(0, 560)
	_hooks_panel.hooks_apply_requested.connect(func(k: String, id: String, h: Dictionary): script_hooks_apply_requested.emit(k, id, h))
	_hooks_panel.slot_selected.connect(func(k: String, aid: String): script_hook_preview_requested.emit(k, aid))
	_hooks_panel.open_script_requested.connect(func(aid: String): script_hook_open_action_requested.emit(aid))
	_hooks_panel.open_status_effect_requested.connect(func(eid: String): script_hook_open_effect_requested.emit(eid))
	_hooks_panel.new_action_requested.connect(func(ctx: String): script_hook_new_action_requested.emit(ctx))
	var content := get_node("Content") as VBoxContainer
	var idx := (%BodyScroll as Control).get_index()
	content.add_child(_hooks_panel)
	content.move_child(_hooks_panel, idx + 1)


func set_script_hooks_target(target: String) -> void:
	_script_hooks_target = target
	_sync_hooks_tab_visibility()


func set_script_hooks_payload(payload: Dictionary, owner_label: String = "") -> void:
	if _hooks_panel == null: return
	_hooks_panel.set_hooks_payload(payload, owner_label)
	if _hooks_section_btn != null:
		_hooks_section_btn.text = "Script hooks (%d)" % _hooks_panel.bound_count() if _hooks_panel.bound_count() > 0 else "Script hooks"


func set_script_hook_preview(doc: Dictionary) -> void:
	if _hooks_panel != null:
		_hooks_panel.set_action_preview(doc)


func _sync_hooks_tab_visibility() -> void:
	var show := _script_hooks_target == "rebuilt-enhanced" and not _library_context
	if _hooks_section_btn != null:
		_hooks_section_btn.visible = show
	if not show and _hooks_panel != null and _hooks_panel.visible:
		show_section("Overview")


func show_draft_state(dirty: bool, message: String, locked := false) -> void:
	%DraftStatus.text = message
	%ApplyDraft.disabled = not dirty or locked or not _editing
	%DiscardDraft.disabled = not dirty or locked


# A Library entry has no sets: its flag travels with the entry into the scenario's Normal record.
func _sync_bestiary_tooltip() -> void:
	if _library_context:
		%HideFromBestiary.tooltip_text = "When checked, scenario copies of this entry are hidden from the bestiary."
	else:
		%HideFromBestiary.tooltip_text = "Normal owns this setting." if _normal_available else "Create an active Normal record to change its bestiary setting."


func configure_context(result: Dictionary, library_context: bool, protected := false, operations_allowed := true, scenario_available := true) -> void:
	_library_context = library_context
	_sync_hooks_tab_visibility()
	_sync_bestiary_tooltip()
	%UsedBy.visible = not library_context
	for field in _fields: field.configure_reference_access(operations_allowed and scenario_available)
	%ChooseIcon.disabled = not _editing or not scenario_available
	%OpenIcon.disabled = not operations_allowed or not scenario_available or int(result.get("monster", {}).get("iconId", 0)) == 0
	%ReferenceContext.visible = library_context and not scenario_available
	# The Library keeps the set toolbar for its one shared control, Hide from bestiary.
	$Content/SetPanel.visible = true
	for node_name in ["Normal", "Monster", "Mega", "Variants", "Switch"]:
		get_node("Content/SetPanel/MonsterSetToolbar/Sets/" + node_name).visible = not library_context
	%LibraryIdentity.visible = library_context
	$Content/MonsterRecordActions/CopyToLibrary.visible = not library_context
	$Content/MonsterRecordActions/ClearSelection.text = "Remove…" if library_context else "Clear…"
	$Content/MonsterRecordActions/Customize.visible = library_context and protected
	$Content/MonsterRecordActions/Transfer.visible = library_context
	$Content/MonsterRecordActions/Restore.visible = library_context and result.get("entry", {}).get("origin", {}).get("kind") == "built-in-override"
	for action in ["Customize", "Transfer", "Restore"]: get_node("Content/MonsterRecordActions/" + action).disabled = not operations_allowed
	$Content/MonsterRecordActions/Transfer.disabled = not operations_allowed or not scenario_available
	if library_context:
		$Content/MonsterRecordActions/Duplicate.disabled = not operations_allowed
		$Content/MonsterRecordActions/ClearSelection.disabled = protected or not operations_allowed
	_binding = true
	var preferred: Variant = result.get("preferredScenarioMonsterId")
	# Zero is no preference; the placeholder reads "None".
	%PreferredScenarioId.text = preferred if preferred is String else (str(int(preferred)) if preferred != null and int(preferred) != 0 else "")
	_description_scope = "Copied with the monster into a scenario." if library_context else "Shared by every difficulty set of this monster."
	%DescriptionScope.text = _description_scope
	_binding = false
	if library_context:
		%RecordStatus.text = str(result.get("entry", {}).get("label", ""))
		%RecordStatus.tooltip_text = "Built-in monster" if protected else "Custom monster"
	else:
		%RecordStatus.text = str(result.get("monster", {}).get("displayName", ""))
		%RecordStatus.tooltip_text = "Monster %d · %s set" % [int(result.get("monster", {}).get("nativeId", 0)), {0: "Normal", 1: "Monster", -1: "Mega"}.get(int(result.get("setId", 0)), "Unknown")]


func show_validation(issues: Array) -> void:
	_issues = issues.duplicate(true)
	%FirstError.visible = not issues.is_empty()
	%FirstError.disabled = issues.is_empty()
	for field in _fields:
		if not field.has_method("show_validation"): continue
		var matching: Array = issues.filter(func(issue): return issue.field == field.field_path)
		field.show_validation(str(matching[0].message) if not matching.is_empty() else "")
	var descriptions: Array = issues.filter(func(issue): return issue.field == "description")
	%DescriptionScope.text = str(descriptions[0].message) if not descriptions.is_empty() else _description_scope
	var preferred: Array = issues.filter(func(issue): return issue.field == "preferredScenarioMonsterId")
	%Hint.text = str(preferred[0].message) if not preferred.is_empty() else _copy_hint_text()


# The preferred number is a wish; the hint names the number a copy into this scenario gets now.
func show_copy_target(target: int, preferred_taken: bool) -> void:
	_copy_hint = "Copies as Monster %d%s" % [target, " · the preferred number is taken" if preferred_taken else ""]
	%Hint.text = _copy_hint_text()
	%Hint.show()


# An unapplied preferred number does not move the copy target until it is applied.
func set_copy_target_pending(pending: bool) -> void:
	if _copy_pending == pending: return
	_copy_pending = pending
	if not _issues.any(func(issue): return issue.field == "preferredScenarioMonsterId"): %Hint.text = _copy_hint_text()


func _copy_hint_text() -> String:
	return "Apply to see the number a copy receives" if _copy_pending and _copy_hint != COPY_HINT else _copy_hint


func focus_first_error() -> void:
	if _issues.is_empty(): return
	var path: String = _issues[0].field
	if path == "description": show_section("Overview"); %Description.grab_focus(); return
	if path == "preferredScenarioMonsterId": %PreferredScenarioId.grab_focus(); return
	for field in _fields:
		if field.field_path != path: continue
		var page: Node = field
		while page.get_parent() != $Content/BodyScroll/Pages: page = page.get_parent()
		show_section(str(page.name))
		field.get_node("Value").grab_focus()
		return

func supports_source_field(path: String) -> bool:
	path=path.replace("[",".").replace("]","")
	return path in ["iconId","description","sharedDescription"] or _fields.any(func(field): return field.field_path==path)

func focus_source_field(path: String) -> bool:
	path=path.replace("[",".").replace("]","")
	if path=="iconId": show_section("Overview"); %ChooseIcon.grab_focus(); return true
	if path in ["description","sharedDescription"]: show_section("Overview"); %Description.grab_focus(); return true
	for field in _fields:
		if field.field_path!=path: continue
		var page:Node=field
		while page.get_parent()!=$Content/BodyScroll/Pages: page=page.get_parent()
		show_section(str(page.name)); $Content/BodyScroll.ensure_control_visible(field)
		var control:Control=field.get_node("Reference" if field.has_node("Reference") else "Value")
		if control is SpinBox: control=control.get_line_edit()
		control.grab_focus(); return true
	return false
