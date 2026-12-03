class_name ProvidencePreferencesDialog
extends ConfirmationDialog

signal preferences_saved

var settings_path := ProvidenceRebuiltPreviewSettings.SETTINGS_PATH

var _rebuilt_root: LineEdit
var _godot_path: LineEdit
var _preview_bridge: LineEdit
var _package_context: LineEdit

var _rebuilt_status: Label
var _godot_status: Label
var _bridge_status: Label
var _context_status: Label
var _summary_status: Label

var _dir_picker: FileDialog
var _file_picker: FileDialog
var _active_target: LineEdit

var _preview_resolution: Callable
var _application_library_root := ""


func _ready() -> void:
	name = "PreferencesDialog"
	title = "Providence Preferences — Rebuilt Preview & Support"
	ok_button_text = "Save"
	cancel_button_text = "Cancel"
	dialog_hide_on_ok = false
	wrap_controls = false
	min_size = Vector2i(760, 560)
	_build_content()
	confirmed.connect(_on_confirmed)
	custom_action.connect(_on_custom_action)


func popup_preferences(preview_resolution: Callable, application_library_root: String) -> void:
	_preview_resolution = preview_resolution
	_application_library_root = application_library_root
	var saved := ProvidenceRebuiltPreviewSettings.load_all(settings_path)
	set_values(saved)
	popup_centered(Vector2i(760, 560))
	_rebuilt_root.call_deferred("grab_focus")


func set_values(values: Dictionary) -> void:
	_rebuilt_root.text = str(values.get(ProvidenceRebuiltPreviewSettings.KEY_REBUILT_ROOT, ""))
	_godot_path.text = str(values.get(ProvidenceRebuiltPreviewSettings.KEY_GODOT_PATH, ""))
	_preview_bridge.text = str(values.get(ProvidenceRebuiltPreviewSettings.KEY_PREVIEW_BRIDGE_PATH, ""))
	_package_context.text = str(values.get(ProvidenceRebuiltPreviewSettings.KEY_PACKAGE_CONTEXT_PATH, ""))
	_refresh_validation()


func current_values() -> Dictionary:
	return {
		ProvidenceRebuiltPreviewSettings.KEY_REBUILT_ROOT: _rebuilt_root.text.strip_edges(),
		ProvidenceRebuiltPreviewSettings.KEY_GODOT_PATH: _godot_path.text.strip_edges(),
		ProvidenceRebuiltPreviewSettings.KEY_PREVIEW_BRIDGE_PATH: _preview_bridge.text.strip_edges(),
		ProvidenceRebuiltPreviewSettings.KEY_PACKAGE_CONTEXT_PATH: _package_context.text.strip_edges(),
	}


func validation_text() -> String:
	return _summary_status.text if _summary_status != null else ""


func save_preferences() -> Dictionary:
	var check := _validate_inputs()
	if not bool(check.ok):
		_refresh_validation()
		return check
	var saved := ProvidenceRebuiltPreviewSettings.save_all(current_values(), settings_path)
	if not bool(saved.get("ok", false)):
		_summary_status.text = str(saved.get("error", "Could not save preferences."))
		_summary_status.add_theme_color_override("font_color", Color("e58b7b"))
		return saved
	_refresh_validation()
	preferences_saved.emit()
	return {"ok": true}


func _build_content() -> void:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 8)
	add_child(margin)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	margin.add_child(scroll)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	scroll.add_child(body)

	var intro := Label.new()
	intro.text = "Configure local paths used for File → Preview in Rebuilt (F6) and Rebuilt package finalization. Leave any field blank to use environment variables or automatic detection."
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.add_theme_color_override("font_color", Color("b8c2cc"))
	body.add_child(intro)

	var rebuilt_row := _add_path_section(
		body,
		"Rebuilt Project Directory",
		"Folder containing Realmz Remake 2.0 (project.godot and tools/development_preview_host.tscn).",
		"Auto-detect sibling Realmz Remake 2.0 checkout",
		true,
		PackedStringArray()
	)
	_rebuilt_root = rebuilt_row.input
	_rebuilt_status = rebuilt_row.status

	var godot_row := _add_path_section(
		body,
		"Godot Executable (Optional)",
		"Godot binary used to launch the separate Rebuilt preview window.",
		"Use the running Godot executable",
		false,
		PackedStringArray(["*.exe ; Executable", "* ; All files"])
	)
	_godot_path = godot_row.input
	_godot_status = godot_row.status

	var bridge_row := _add_path_section(
		body,
		"Preview Bridge Executable (Optional)",
		"Path to providence-rebuilt-preview if it is not next to Providence or in CARGO_TARGET_DIR.",
		"Auto-detect providence-rebuilt-preview",
		false,
		PackedStringArray(["*.exe ; Executable", "* ; All files"])
	)
	_preview_bridge = bridge_row.input
	_bridge_status = bridge_row.status

	var context_row := _add_path_section(
		body,
		"Package Finalization Context (Optional)",
		"Optional rebuilt-package-context.json override for Rebuilt package finalization.",
		"Use context paired with the active application library",
		false,
		PackedStringArray(["*.json ; JSON context file"])
	)
	_package_context = context_row.input
	_context_status = context_row.status

	var divider := HSeparator.new()
	body.add_child(divider)

	_summary_status = Label.new()
	_summary_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_summary_status)

	add_button("Clear Overrides", true, "clear_all")
	_build_pickers()


func _add_path_section(
	parent: VBoxContainer,
	heading: String,
	hint: String,
	placeholder: String,
	pick_directory: bool,
	filters: PackedStringArray
) -> Dictionary:
	var section := VBoxContainer.new()
	section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	section.add_theme_constant_override("separation", 4)
	parent.add_child(section)

	var label := Label.new()
	label.text = heading
	section.add_child(label)

	var hint_label := Label.new()
	hint_label.text = hint
	hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint_label.add_theme_color_override("font_color", Color("8f9aa6"))
	section.add_child(hint_label)

	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 6)
	section.add_child(row)

	var input := LineEdit.new()
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	input.placeholder_text = placeholder
	input.text_changed.connect(func(_text: String): _refresh_validation())
	row.add_child(input)

	var browse := Button.new()
	browse.text = "Browse…"
	browse.pressed.connect(_browse.bind(input, pick_directory, filters))
	row.add_child(browse)

	var clear := Button.new()
	clear.text = "Clear"
	clear.pressed.connect(func():
		input.text = ""
		_refresh_validation()
	)
	row.add_child(clear)

	var status := Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_theme_color_override("font_color", Color("9aa5b1"))
	section.add_child(status)

	return {"input": input, "status": status}


func _build_pickers() -> void:
	_dir_picker = FileDialog.new()
	_dir_picker.name = "PreferencesDirPicker"
	_dir_picker.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	_dir_picker.access = FileDialog.ACCESS_FILESYSTEM
	_dir_picker.use_native_dialog = true
	_dir_picker.dir_selected.connect(_on_path_selected)
	add_child(_dir_picker)

	_file_picker = FileDialog.new()
	_file_picker.name = "PreferencesFilePicker"
	_file_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_file_picker.access = FileDialog.ACCESS_FILESYSTEM
	_file_picker.use_native_dialog = true
	_file_picker.file_selected.connect(_on_path_selected)
	add_child(_file_picker)


func _browse(target: LineEdit, pick_directory: bool, filters: PackedStringArray) -> void:
	_active_target = target
	var current := target.text.strip_edges()
	var picker := _dir_picker if pick_directory else _file_picker
	if not pick_directory:
		picker.filters = filters
	if not current.is_empty():
		var dir := current if pick_directory else current.get_base_dir()
		if DirAccess.dir_exists_absolute(dir):
			picker.current_dir = dir
	picker.popup_centered_ratio(0.7)


func _on_path_selected(path: String) -> void:
	if _active_target == null:
		return
	_active_target.text = path.simplify_path()
	_refresh_validation()


func _on_custom_action(action: StringName) -> void:
	if action == &"clear_all":
		set_values({})


func _on_confirmed() -> void:
	var result := save_preferences()
	if bool(result.get("ok", false)):
		hide()


func _validate_inputs() -> Dictionary:
	var rebuilt := ProvidenceRebuiltPreviewSettings.validate_rebuilt_root(_rebuilt_root.text)
	if not bool(rebuilt.ok):
		return rebuilt
	var godot := ProvidenceRebuiltPreviewSettings.validate_optional_file(_godot_path.text, "Godot executable")
	if not bool(godot.ok):
		return godot
	var bridge := ProvidenceRebuiltPreviewSettings.validate_optional_file(_preview_bridge.text, "Preview bridge executable")
	if not bool(bridge.ok):
		return bridge
	var context_path := _package_context.text.strip_edges()
	if not context_path.is_empty():
		var context := ProvidenceRebuiltPackageContext.validate_file(context_path)
		if not bool(context.ok):
			return context
	return {"ok": true, "error": ""}


func _refresh_validation() -> void:
	if _summary_status == null:
		return
	var resolution: Dictionary = _preview_resolution.call() if _preview_resolution.is_valid() else {}
	var context_info := ProvidenceRebuiltPackageContext.describe(_application_library_root, settings_path)

	var rebuilt_check := ProvidenceRebuiltPreviewSettings.validate_rebuilt_root(_rebuilt_root.text)
	_apply_field_status(
		_rebuilt_status,
		_rebuilt_root.text.strip_edges(),
		rebuilt_check,
		str(resolution.get("rebuiltSource", "")),
		str(resolution.get("rebuiltRoot", "")),
		str(resolution.get("rebuiltError", ""))
	)

	var godot_check := ProvidenceRebuiltPreviewSettings.validate_optional_file(_godot_path.text, "Godot executable")
	_apply_field_status(
		_godot_status,
		_godot_path.text.strip_edges(),
		godot_check,
		str(resolution.get("godotSource", "")),
		str(resolution.get("godotExecutable", "")),
		str(resolution.get("godotError", ""))
	)

	var bridge_check := ProvidenceRebuiltPreviewSettings.validate_optional_file(_preview_bridge.text, "Preview bridge executable")
	_apply_field_status(
		_bridge_status,
		_preview_bridge.text.strip_edges(),
		bridge_check,
		str(resolution.get("previewSource", "")),
		str(resolution.get("previewExecutable", "")),
		str(resolution.get("previewError", ""))
	)

	var context_input := _package_context.text.strip_edges()
	var context_check := {"ok": true, "error": ""} if context_input.is_empty() else ProvidenceRebuiltPackageContext.validate_file(context_input)
	if not context_input.is_empty():
		_apply_field_status(_context_status, context_input, context_check, "Preferences", context_input.simplify_path(), "")
	elif bool(context_info.get("configured", false)):
		if bool(context_info.get("ok", false)):
			_context_status.text = "Effective (%s): %s" % [str(context_info.get("source", "")), str(context_info.get("path", ""))]
			_context_status.add_theme_color_override("font_color", Color("7dcaa2"))
		else:
			_context_status.text = str(context_info.get("error", "Configured context is invalid."))
			_context_status.add_theme_color_override("font_color", Color("e58b7b"))
	else:
		_context_status.text = "Not overridden · uses canonical compiler output unless paired library provides rebuilt-package-context.json."
		_context_status.add_theme_color_override("font_color", Color("9aa5b1"))

	var overall := _validate_inputs()
	if not bool(overall.ok):
		_summary_status.text = str(overall.error)
		_summary_status.add_theme_color_override("font_color", Color("e58b7b"))
		get_ok_button().disabled = true
	else:
		get_ok_button().disabled = false
		_summary_status.text = "Ready to save · preferences are stored locally in user://providence-settings.cfg."
		_summary_status.add_theme_color_override("font_color", Color("7dcaa2"))


func _apply_field_status(
	label: Label,
	entered: String,
	check: Dictionary,
	resolved_source: String,
	resolved_path: String,
	resolved_error: String
) -> void:
	if not entered.is_empty():
		if bool(check.ok):
			label.text = "Override valid: %s" % entered.simplify_path()
			label.add_theme_color_override("font_color", Color("7dcaa2"))
		else:
			label.text = str(check.error)
			label.add_theme_color_override("font_color", Color("e58b7b"))
		return
	if not resolved_path.is_empty():
		label.text = "Effective (%s): %s" % [resolved_source, resolved_path]
		label.add_theme_color_override("font_color", Color("9aa5b1"))
	elif not resolved_error.is_empty():
		label.text = resolved_error
		label.add_theme_color_override("font_color", Color("e5b567"))
	else:
		label.text = "Automatic detection"
		label.add_theme_color_override("font_color", Color("9aa5b1"))
