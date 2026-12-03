class_name ProvidenceScenarioActionEditor
extends VBoxContainer
## Native Godot Scenario Actions workbench (route `scripts.scenario-actions`).
## Presents the Classic Compatible target guard or the synchronized Outline /
## GDScript Code / Split editor, Persistent Variables, and collapsible drawer.
## All parsing, formatting, and validation remain owned by `providence-core`.

signal target_switch_requested(target: String)
signal action_open_requested(action_id: String)
signal action_create_requested(action: Dictionary)
signal action_apply_outline_requested(action: Dictionary)
signal action_apply_code_requested(code: String)
signal action_delete_requested(action_id: String)
signal state_variable_upsert_requested(variable: Dictionary)
signal state_variable_delete_requested(scope: String, var_name: String)
signal caller_open_requested(source_identity: String)
signal return_to_action_points_requested
signal apply_state_changed(can_apply: bool)

var _authoring_target := "classic-compatible"
var _summaries: Array = []
var _catalog := ProvidenceScenarioActionCatalog.new()
var _variables: Array = []
var _document: Dictionary = {}
var _saved_code := ""
var _saved_body: Array = []
var _active_mode := "split"
var _dirty_source := ""
var _applied_payload: Dictionary = {}
var _updating := false
var _pending_quick_fix: Dictionary = {}
var _issue_text := ""
var _issue_line := 0

@onready var _locked_sidebar: PanelContainer = %ClassicLockedSidebar
@onready var _actions_header: HBoxContainer = %ActionsHeader
@onready var _actions_title: Label = %ActionsTitle
@onready var _new_btn: Button = %NewActionButton
@onready var _filter_input: LineEdit = %ActionFilterInput
@onready var _action_list: ItemList = %ActionList
@onready var _vars_header: HBoxContainer = %VariablesHeader
@onready var _vars_title: Label = %VariablesTitle
@onready var _add_var_btn: Button = %AddVariableButton
@onready var _var_editor_row: VBoxContainer = %VariableEditorRow
@onready var _vars_scroll: ScrollContainer = %VariablesScroll
@onready var _vars_legend: Label = %VariablesLegend
@onready var _classic_col: PanelContainer = %ClassicCol
@onready var _enhanced_col: PanelContainer = %EnhancedCol
@onready var _var_scope: OptionButton = %VarScopeOption
@onready var _var_name: LineEdit = %VarNameInput
@onready var _var_type: OptionButton = %VarTypeOption
@onready var _var_default: LineEdit = %VarDefaultInput
@onready var _save_var_btn: Button = %SaveVarButton
@onready var _vars_list: VBoxContainer = %VariablesList
@onready var _target_guard: CenterContainer = %TargetGuardPanel
@onready var _switch_btn: Button = %SwitchToEnhancedButton
@onready var _return_ap_btn: Button = %ReturnToActionPointsButton
@onready var _workspace: VBoxContainer = %AuthoringWorkspace
@onready var _name_label: Label = %ActionNameLabel
@onready var _desc_input: LineEdit = %ActionDescriptionInput
@onready var _ctx_option: OptionButton = %ContextOption
@onready var _vis_option: OptionButton = %VisibilityOption
@onready var _format_btn: Button = %FormatButton
@onready var _apply_btn: Button = %ApplyButton
@onready var _header_dup_btn: Button = %HeaderDuplicateButton
@onready var _del_btn: Button = %DeleteActionButton
@onready var _drawer_toggle: Button = %ToggleDrawerButton
@onready var _mode_outline: Button = %ModeOutlineButton
@onready var _mode_code: Button = %ModeCodeButton
@onready var _mode_split: Button = %ModeSplitButton
@onready var _params_label: Label = %ParamsLabel
@onready var _add_param_btn: Button = %AddParamButton
@onready var _param_editor_row: HBoxContainer = %ParamEditorRow
@onready var _param_name_input: LineEdit = %ParamNameInput
@onready var _param_type_option: OptionButton = %ParamTypeOption
@onready var _save_param_btn: Button = %SaveParamButton
@onready var _cancel_param_btn: Button = %CancelParamButton
@onready var _status_badge: Label = %StatusBadgeLabel
@onready var _outline_pane: VBoxContainer = %OutlinePane
@onready var _code_pane: VBoxContainer = %CodePane
const OutlineTreeScript = preload("res://src/scenario_action_outline_tree.gd")
const DrawerScript = preload("res://src/scenario_action_drawer.gd")

@onready var _add_step_opt: OptionButton = %AddStepOption
@onready var _add_step_btn: Button = %AddStepButton
@onready var _outline_tree: OutlineTreeScript = %OutlineTree
@onready var _code_edit: CodeEdit = %CodeEditor
@onready var _problems_label: Label = %ProblemsLabel
@onready var _quick_fix_btn: Button = %QuickFixButton
@onready var _drawer: DrawerScript = %RightDrawer


func owns_apply_action() -> bool:
	return true


func route_identity() -> String:
	return "scripts.scenario-actions"


func _ready() -> void:
	_setup_options()
	_configure_highlighter()
	_style_primary_cta()
	_connect_signals()
	_set_mode("outline" if get_viewport_rect().size.x < 1700.0 else "split")
	set_authoring_target(_authoring_target)


func _style_primary_cta() -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Color("#123942")
	box.border_color = Color("#5eead4")
	box.set_border_width_all(1)
	box.set_corner_radius_all(5)
	box.set_content_margin_all(8)
	_switch_btn.add_theme_stylebox_override("normal", box)
	var hover := box.duplicate() as StyleBoxFlat
	hover.bg_color = Color("#194b57")
	_switch_btn.add_theme_stylebox_override("hover", hover)
	_switch_btn.add_theme_color_override("font_color", Color("#edf4fb"))

	var amber := StyleBoxFlat.new()
	amber.bg_color = Color("#16150e")
	amber.border_color = Color("#8a6d2d")
	amber.set_border_width_all(1)
	amber.set_corner_radius_all(5)
	amber.set_content_margin_all(10)
	_classic_col.add_theme_stylebox_override("panel", amber)
	_locked_sidebar.add_theme_stylebox_override("panel", amber.duplicate())

	var teal := StyleBoxFlat.new()
	teal.bg_color = Color("#0c1a1e")
	teal.border_color = Color("#14b8a6")
	teal.set_border_width_all(1)
	teal.set_corner_radius_all(5)
	teal.set_content_margin_all(10)
	_enhanced_col.add_theme_stylebox_override("panel", teal)


func _setup_options() -> void:
	for item in [["World", "campaign"], ["Map", "map"], ["Party", "party"]]:
		_var_scope.add_item(item[0])
		_var_scope.set_item_metadata(_var_scope.item_count - 1, item[1])
	for item in [["bool", "bool"], ["int", "int"], ["str", "string"]]:
		_var_type.add_item(item[0])
		_var_type.set_item_metadata(_var_type.item_count - 1, item[1])
	for item in [["int", "int"], ["String", "string"], ["bool", "bool"]]:
		_param_type_option.add_item(item[0])
		_param_type_option.set_item_metadata(_param_type_option.item_count - 1, item[1])
	for item in [
		["Map script", "action"],
		["Encounter script", "encounter"],
		["Map & encounter", "both"],
		["Spell hook", "spell"],
		["Item hook", "item"],
		["Effect hook", "rule-modifier"],
		["Monster AI", "monster-ai"],
	]:
		_ctx_option.add_item(item[0])
		_ctx_option.set_item_metadata(_ctx_option.item_count - 1, item[1])
	for item in [["Public", "public"], ["Private", "private"]]:
		_vis_option.add_item(item[0])
		_vis_option.set_item_metadata(_vis_option.item_count - 1, item[1])
	_name_label.clip_text = false
	_desc_input.custom_minimum_size = Vector2(120, 0)
	for item in [["Show Text", "show_text"], ["Ask Choice", "match_choice"], ["If Branch", "if"],
			["Take Gold", "take_gold"], ["Advance Time", "advance_time"], ["Stop Action", "return"], ["Note", "comment"]]:
		_add_step_opt.add_item(item[0])
		_add_step_opt.set_item_metadata(_add_step_opt.item_count - 1, item[1])


func _configure_highlighter() -> void:
	var hl := CodeHighlighter.new()
	hl.number_color = Color("#ffb29e")
	hl.symbol_color = Color("#9eb1c2")
	hl.function_color = Color("#9dcfff")
	hl.member_variable_color = Color("#ffd37a")
	for kw in ["func", "var", "if", "elif", "else", "while", "for", "in", "match", "return", "not", "and", "or", "void", "true", "false"]:
		hl.add_keyword_color(kw, Color("#cfb7ff"))
	for builtin in [
		"show_text", "choose", "start_battle", "grant_item", "grant_treasure", "take_gold", "advance_time", "read_state", "write_state",
		"actor_name", "actor_stat", "actor_hp", "actor_max_hp", "damage_actor", "heal_actor", "teach_spell",
		"apply_effect", "remove_effect", "dispel_effects_by_tag", "has_effect", "expire_effect", "effect_get", "effect_set",
		"companions", "recruit_companion", "release_companion", "summon_companion", "dismiss_companion",
		"is_companion_active", "companion_hp", "heal_companion", "grant_companion_xp", "transform_companion",
		"pick_companion", "pick_from_list",
	]:
		hl.add_keyword_color(builtin, Color("#9dcfff"))
	for domain in ["Item", "Battle", "Treasure", "Shop", "Spell", "Monster", "Quest", "Map", "Message", "StatusEffect"]:
		hl.add_keyword_color(domain, Color("#ffd37a"))
	hl.add_color_region("\"", "\"", Color("#a7f3c3"))
	hl.add_color_region("#", "", Color("#849ab0"), true)
	_code_edit.syntax_highlighter = hl


func _connect_signals() -> void:
	_switch_btn.pressed.connect(func(): target_switch_requested.emit("rebuilt-enhanced"))
	_return_ap_btn.pressed.connect(func(): return_to_action_points_requested.emit())
	_new_btn.pressed.connect(_create_new_action)
	_header_dup_btn.pressed.connect(_duplicate_selected_action)
	_del_btn.pressed.connect(func(): if not _document.is_empty(): action_delete_requested.emit(str(_document.get("id", ""))))
	_catalog.bind(_filter_input, %ActionFilterRow, _action_list)
	_catalog.open_requested.connect(func(identity: String): action_open_requested.emit(identity))
	_add_var_btn.pressed.connect(func(): _var_editor_row.visible = not _var_editor_row.visible)
	_save_var_btn.pressed.connect(_submit_new_variable)
	_mode_outline.pressed.connect(func(): _set_mode("outline"))
	_mode_code.pressed.connect(func(): _set_mode("code"))
	_mode_split.pressed.connect(func(): _set_mode("split"))
	_drawer_toggle.toggled.connect(_on_drawer_toggled)
	_drawer.collapse_requested.connect(func(): _drawer_toggle.button_pressed = false)
	_drawer.insert_snippet_requested.connect(_on_insert_snippet)
	_drawer.caller_open_requested.connect(func(src): caller_open_requested.emit(src))
	_drawer.step_updated.connect(func(stmt): _outline_tree.update_selected_statement(stmt))
	_outline_tree.step_selected.connect(func(_path, stmt): _drawer.set_selected_step(stmt))
	_outline_tree.edit_step_requested.connect(func(_path, stmt):
		_drawer.set_selected_step(stmt)
		_drawer_toggle.button_pressed = true
		_drawer.show_tab("step"))
	_outline_tree.body_changed.connect(_on_outline_body_changed)
	_outline_tree.helper_open_requested.connect(func(id): action_open_requested.emit(id))
	_add_step_btn.pressed.connect(func():
		var kind := str(_add_step_opt.get_item_metadata(_add_step_opt.selected))
		_outline_tree.append_template_step(kind))
	_code_edit.text_changed.connect(_on_code_changed)
	_desc_input.text_changed.connect(func(_t): _mark_outline_dirty())
	_ctx_option.item_selected.connect(func(_i): _mark_outline_dirty())
	_vis_option.item_selected.connect(func(_i): _mark_outline_dirty())
	_apply_btn.pressed.connect(commit_selected)
	%RevertButton.pressed.connect(discard_draft)
	_format_btn.pressed.connect(commit_selected)
	_quick_fix_btn.pressed.connect(_apply_quick_fix)
	%GoToIssue.pressed.connect(_go_to_issue)
	_add_param_btn.pressed.connect(func(): _param_editor_row.visible = not _param_editor_row.visible)
	_cancel_param_btn.pressed.connect(func(): _param_editor_row.visible = false)
	_save_param_btn.pressed.connect(_submit_new_parameter)
	%VariablesToggle.toggled.connect(func(_on): _sync_variables_visibility())


func set_authoring_target(target: String) -> void:
	_authoring_target = target
	var enhanced := target == "rebuilt-enhanced"
	_target_guard.visible = not enhanced
	_workspace.visible = enhanced
	_drawer.visible = enhanced and _drawer_toggle.button_pressed
	_drawer_toggle.visible = enhanced and not _drawer_toggle.button_pressed
	_locked_sidebar.visible = not enhanced
	for node in [_actions_header, _filter_input, _action_list, _vars_header]:
		node.visible = enhanced
	_sync_variables_visibility()
	if not enhanced:
		_var_editor_row.visible = false
	_new_btn.disabled = not enhanced
	_add_var_btn.disabled = not enhanced
	_catalog.set_enabled(enhanced)


# The variables list folds away so the script list can take the sidebar height.
func _sync_variables_visibility() -> void:
	var shown: bool = _authoring_target == "rebuilt-enhanced" and %VariablesToggle.button_pressed
	_vars_scroll.visible = shown
	_vars_legend.visible = shown
	%VariablesToggle.text = "▾" if %VariablesToggle.button_pressed else "▸"


func set_host_catalog(operations: Array) -> void:
	_drawer.set_host_catalog(operations)


func set_summaries(items: Array) -> void:
	_summaries = items.duplicate(true)
	_actions_title.tooltip_text = "%d Scenario Action%s" % [_summaries.size(), "" if _summaries.size() == 1 else "s"]
	_catalog.set_summaries(_summaries)


func set_state_variables(items: Array) -> void:
	_variables = items.duplicate(true)
	_vars_title.text = "PERSISTENT VARIABLES · %d" % _variables.size()
	for child in _vars_list.get_children():
		_vars_list.remove_child(child)
		child.queue_free()
	for raw in _variables:
		var v: Dictionary = raw as Dictionary
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 5)
		var sc := Label.new()
		var scope := str(v.get("scope", "campaign"))
		sc.text = "World" if scope == "campaign" else ("Map" if scope == "map" else "Party")
		sc.custom_minimum_size = Vector2(44, 0)
		sc.add_theme_font_size_override("font_size", 11)
		sc.add_theme_color_override("font_color", Color("#cfb7ff") if scope == "campaign" else (Color("#9dcfff") if scope == "map" else Color("#a7f3c3")))
		row.add_child(sc)
		var nm := Label.new()
		var vtype := str(v.get("valueType", ""))
		var lit_str := _lit_text(v.get("defaultValue", {}))
		nm.text = "%s = %s" % [str(v.get("name", "")), lit_str]
		nm.tooltip_text = "%s (%s · %s) = %s" % [str(v.get("name", "")), scope.capitalize(), vtype, lit_str]
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.clip_text = true
		nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		nm.add_theme_font_size_override("font_size", 12)
		row.add_child(nm)
		var rm := Button.new()
		rm.text = "×"
		rm.flat = true
		var v_name := str(v.get("name", ""))
		rm.pressed.connect(func(): state_variable_delete_requested.emit(scope, v_name))
		row.add_child(rm)
		_vars_list.add_child(row)
	# The list takes its rows' height (up to five or so), so the help sits right under them.
	_vars_scroll.custom_minimum_size.y = minf(_vars_list.get_combined_minimum_size().y, 132.0)


func set_document(payload: Dictionary) -> void:
	_updating = true
	_applied_payload = payload.duplicate(true)
	_document = (payload.get("action", {}) as Dictionary).duplicate(true)
	_saved_code = str(payload.get("code", ""))
	_saved_body = (_document.get("body", []) as Array).duplicate(true)
	_dirty_source = ""
	_pending_quick_fix.clear()
	_quick_fix_btn.visible = false
	_param_editor_row.visible = false
	var has_doc := not _document.is_empty()
	_name_label.text = str(_document.get("id", "No action selected")) if has_doc else "No action selected"
	var desc := str(_document.get("description", "")).strip_edges()
	_desc_input.text = (desc if not desc.is_empty() else str(_document.get("name", ""))) if has_doc else ""
	_select_context_option(_document.get("allowedContexts", []) as Array)
	_select_option_by_meta(_vis_option, str(_document.get("visibility", "public")))
	_code_edit.text = _saved_code
	_outline_tree.set_body(_saved_body, false)
	_drawer.set_selected_step(_outline_tree.selected_statement())
	_drawer.set_action_context(_document.get("allowedContexts", []) as Array)
	_drawer.set_uses(payload.get("usedBy", []) as Array, payload.get("references", []) as Array)
	_render_params(_document.get("parameters", []) as Array)
	var diags: Array = payload.get("diagnostics", []) as Array
	set_diagnostics(diags, int(payload.get("stepCount", _saved_body.size())))
	_header_dup_btn.disabled = not has_doc or _authoring_target != "rebuilt-enhanced"
	_del_btn.disabled = not has_doc
	_updating = false
	_set_dirty("")
	_catalog.render(selected_identity())


# The footer is the one status line. Issues describe the steps as last checked,
# so Apply stays off until the author edits them; the strip above the footer
# appears only to offer a quick fix.
func set_diagnostics(diagnostics: Array, step_count: int = -1) -> void:
	var steps := step_count if step_count >= 0 else _saved_body.size()
	_pending_quick_fix.clear()
	_quick_fix_btn.visible = false
	_issue_line = 0
	_issue_text = ""
	if diagnostics.is_empty():
		_status_badge.text = "Compiled · %s · 0 issues" % _steps_text(steps)
		_problems_label.text = "0 issues · Compiled · %s" % _steps_text(steps)
		%ProblemsStrip.visible = false
		_render_footer()
		return
	var first: Dictionary = diagnostics[0] as Dictionary
	var msg := str(first.get("message", "Script compile error"))
	_issue_line = int(first.get("line", 0))
	var loc := ("Line %d · " % _issue_line) if _issue_line > 0 and _active_mode != "outline" else ""
	var count := "%d issue%s" % [diagnostics.size(), "" if diagnostics.size() == 1 else "s"]
	_issue_text = "%s · %s%s" % [count, loc, msg]
	_status_badge.text = "%s · %s" % [count, _steps_text(steps)]
	_problems_label.text = "%s: %s%s" % [count, loc, msg]
	var suggestion := str(first.get("suggestion", ""))
	if not suggestion.is_empty():
		_pending_quick_fix = {"line": _issue_line, "suggestion": suggestion, "message": msg}
		_quick_fix_btn.text = "Apply %s" % suggestion
		_quick_fix_btn.visible = true
	%ProblemsStrip.visible = _quick_fix_btn.visible
	_render_footer()


func clear_document() -> void:
	set_document({})


func selected_identity() -> String:
	return str(_document.get("id", ""))


func has_unapplied_changes() -> bool:
	return not _dirty_source.is_empty()


func can_apply_draft() -> bool:
	return has_unapplied_changes() and not _document.is_empty()


# Revert restores the name, settings and steps from the applied document.
func discard_draft() -> void:
	if _document.is_empty(): return
	set_document(_applied_payload)


static func _steps_text(count: int) -> String:
	return "%d step%s" % [count, "" if count == 1 else "s"]


func _set_dirty(source: String) -> void:
	# An edit after a check makes its issues stale until the next Apply checks again.
	if not source.is_empty() and not _updating: _issue_text = ""
	_dirty_source = source
	_render_footer()


func _render_footer() -> void:
	var dirty := not _dirty_source.is_empty() and not _document.is_empty()
	var issues := not _issue_text.is_empty() and not _document.is_empty()
	_apply_btn.disabled = not dirty or issues
	%RevertButton.disabled = not dirty
	%GoToIssue.visible = issues
	%DraftState.text = "● %s" % _issue_text if issues else ("● Unapplied changes" if dirty else "No unapplied changes")
	%DraftState.theme_type_variation = &"ScriptIssue" if issues else (&"ScriptPending" if dirty else &"ScriptQuiet")
	apply_state_changed.emit(dirty and not issues)


func _go_to_issue() -> void:
	if _issue_line <= 0: return
	_set_mode("code")
	_code_edit.set_caret_line(_issue_line - 1)
	_code_edit.grab_focus()


func commit_selected() -> void:
	if _document.is_empty(): return
	if _dirty_source == "code":
		action_apply_code_requested.emit(_code_edit.text)
		return
	var next := _document.duplicate(true)
	next["description"] = _desc_input.text.strip_edges()
	next["visibility"] = str(_vis_option.get_item_metadata(_vis_option.selected))
	var ctx_meta := str(_ctx_option.get_item_metadata(_ctx_option.selected))
	next["allowedContexts"] = ["action", "encounter"] if ctx_meta == "both" else [ctx_meta]
	next["body"] = _outline_tree.current_body()
	action_apply_outline_requested.emit(_normalize_json_ints(next) as Dictionary)


func _set_mode(mode: String) -> void:
	_active_mode = mode
	_mode_outline.set_pressed_no_signal(mode == "outline")
	_mode_code.set_pressed_no_signal(mode == "code")
	_mode_split.set_pressed_no_signal(mode == "split")
	_outline_pane.visible = mode in ["outline", "split"]
	_code_pane.visible = mode in ["code", "split"]


func _on_outline_body_changed(_body: Array) -> void:
	if _updating: return
	_mark_outline_dirty()


func _mark_outline_dirty() -> void:
	if _updating or _document.is_empty(): return
	_set_dirty("outline")


func _on_code_changed() -> void:
	if _updating or _document.is_empty(): return
	_set_dirty("code")


func _on_drawer_toggled(pressed: bool) -> void:
	_drawer.visible = pressed and _authoring_target == "rebuilt-enhanced"
	_drawer_toggle.visible = _authoring_target == "rebuilt-enhanced" and not pressed
	_drawer_toggle.text = "◂ Commands / Uses / Step"


func _on_insert_snippet(snippet: String, template_kind: String) -> void:
	if _active_mode == "outline":
		_outline_tree.append_template_step(template_kind)
		return
	_code_edit.insert_text_at_caret(snippet)
	_on_code_changed()


func _create_new_action() -> void:
	var n := _summaries.size() + 1
	var slug := "scenario_action_%d" % n
	action_create_requested.emit({
		"id": slug,
		"name": slug,
		"description": "New Scenario Action %d" % n,
		"visibility": "public",
		"category": "story",
		"parameters": [],
		"returnType": "void",
		"allowedContexts": ["action", "encounter"],
		"body": [{"kind": "operation", "operation": "show_text",
			"arguments": {"text": {"kind": "literal", "value": {"kind": "string", "value": "Describe what happens here."}}}}],
	})


func _duplicate_selected_action() -> void:
	if _document.is_empty(): return
	var copy := _document.duplicate(true)
	var base := str(copy.get("name", "action")) + "_copy"
	copy["id"] = base
	copy["name"] = base
	action_create_requested.emit(_normalize_json_ints(copy) as Dictionary)


func _submit_new_variable() -> void:
	var var_name := _var_name.text.strip_edges()
	if var_name.is_empty(): return
	var scope := str(_var_scope.get_item_metadata(_var_scope.selected))
	var vtype := str(_var_type.get_item_metadata(_var_type.selected))
	var raw_def := _var_default.text.strip_edges()
	var lit := {"kind": "bool", "value": raw_def.to_lower() == "true"} if vtype == "bool" else (
		{"kind": "int", "value": raw_def.to_int()} if vtype == "int" else {"kind": "string", "value": raw_def})
	state_variable_upsert_requested.emit({"scope": scope, "name": var_name, "valueType": vtype, "defaultValue": lit, "description": ""})
	_var_name.text = ""
	_var_default.text = ""
	_var_editor_row.visible = false


func _submit_new_parameter() -> void:
	if _document.is_empty(): return
	var pname := _param_name_input.text.strip_edges()
	if pname.is_empty(): return
	var ptype := str(_param_type_option.get_item_metadata(_param_type_option.selected))
	var params: Array = (_document.get("parameters", []) as Array).duplicate(true)
	for existing in params:
		if str((existing as Dictionary).get("name", "")) == pname:
			return
	params.append({"name": pname, "valueType": ptype, "maxLength": null})
	_document["parameters"] = params
	_render_params(params)
	_param_name_input.text = ""
	_param_editor_row.visible = false
	_mark_outline_dirty()


func _apply_quick_fix() -> void:
	if _pending_quick_fix.is_empty(): return
	var suggestion := str(_pending_quick_fix.get("suggestion", ""))
	if suggestion.is_empty(): return
	var line_idx := maxi(0, int(_pending_quick_fix.get("line", 1)) - 1)
	if line_idx < _code_edit.get_line_count():
		var line_text := _code_edit.get_line(line_idx)
		var regex := RegEx.new()
		regex.compile("(Item|Battle|Treasure|Shop|Spell|Monster|Quest|Map|Message|StatusEffect)\\.[A-Za-z0-9_]+")
		var m := regex.search(line_text)
		if m != null:
			_code_edit.set_line(line_idx, line_text.substr(0, m.get_start()) + suggestion + line_text.substr(m.get_end()))
			_dirty_source = "code"
			commit_selected()


func _render_params(params: Array) -> void:
	_params_label.visible = not params.is_empty()
	var parts: Array[String] = []
	for p in params:
		var pd: Dictionary = p as Dictionary
		var vtype := str(pd.get("valueType", ""))
		parts.append("%s (%s)" % [str(pd.get("name", "")), "String" if vtype == "string" else vtype])
	_params_label.text = "Parameters: " + " · ".join(parts)


func _select_context_option(contexts: Array) -> void:
	var target := "both" if contexts.has("action") and contexts.has("encounter") else (str(contexts[0]) if not contexts.is_empty() else "action")
	_select_option_by_meta(_ctx_option, target)


static func _select_option_by_meta(opt: OptionButton, meta: String) -> void:
	for idx in opt.item_count:
		if str(opt.get_item_metadata(idx)) == meta:
			opt.select(idx)
			return


static func _lit_text(lit: Variant) -> String:
	if not lit is Dictionary: return str(lit)
	var d: Dictionary = lit
	var kind := str(d.get("kind", ""))
	if kind == "string": return "\"%s\"" % str(d.get("value", ""))
	if kind == "int": return str(int(d.get("value", 0)))
	return str(d.get("value", "null"))


static func _normalize_json_ints(value: Variant) -> Variant:
	if value is float and is_finite(value) and value == floor(value):
		return int(value)
	if value is Dictionary:
		var out := {}
		for k in (value as Dictionary).keys():
			out[k] = _normalize_json_ints((value as Dictionary)[k])
		return out
	if value is Array:
		var out := []
		for item in (value as Array):
			out.append(_normalize_json_ints(item))
		return out
	return value
