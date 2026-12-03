class_name ProvidenceRebuiltPreviewSettings
extends RefCounted

const SETTINGS_PATH := "user://providence-settings.cfg"
const SECTION := "rebuilt_preview"
const KEY_REBUILT_ROOT := "rebuilt_root"
const KEY_GODOT_PATH := "godot_path"
const KEY_PREVIEW_BRIDGE_PATH := "preview_bridge_path"
const KEY_PACKAGE_CONTEXT_PATH := "package_context_path"
const ALL_KEYS: Array[String] = [
	KEY_REBUILT_ROOT,
	KEY_GODOT_PATH,
	KEY_PREVIEW_BRIDGE_PATH,
	KEY_PACKAGE_CONTEXT_PATH,
]


static func load_all(settings_path: String = SETTINGS_PATH) -> Dictionary:
	var values := {}
	for key in ALL_KEYS:
		values[key] = ""
	var settings := ConfigFile.new()
	if settings.load(settings_path) != OK:
		return values
	for key in ALL_KEYS:
		var raw := str(settings.get_value(SECTION, key, "")).strip_edges()
		values[key] = raw.simplify_path() if not raw.is_empty() else ""
	return values


static func get_value(key: String, settings_path: String = SETTINGS_PATH) -> String:
	if key not in ALL_KEYS:
		return ""
	var settings := ConfigFile.new()
	if settings.load(settings_path) != OK:
		return ""
	var raw := str(settings.get_value(SECTION, key, "")).strip_edges()
	return raw.simplify_path() if not raw.is_empty() else ""


static func save_all(values: Dictionary, settings_path: String = SETTINGS_PATH) -> Dictionary:
	var settings := ConfigFile.new()
	var load_error := settings.load(settings_path)
	if load_error != OK and load_error != ERR_FILE_NOT_FOUND:
		return {"ok": false, "error": "Could not read Providence's local settings."}
	for key in ALL_KEYS:
		if not values.has(key):
			continue
		var normalized := str(values.get(key, "")).strip_edges()
		if normalized.is_empty():
			if settings.has_section_key(SECTION, key):
				settings.erase_section_key(SECTION, key)
		else:
			settings.set_value(SECTION, key, normalized.simplify_path())
	if settings.save(settings_path) != OK:
		return {"ok": false, "error": "Could not save Providence's local settings."}
	return {"ok": true}


static func is_valid_rebuilt_root(directory: String) -> bool:
	var normalized := directory.strip_edges().simplify_path()
	if normalized.is_empty():
		return false
	return (
		FileAccess.file_exists(normalized.path_join("project.godot"))
		and FileAccess.file_exists(normalized.path_join("tools/development_preview_host.tscn"))
	)


static func validate_rebuilt_root(directory: String) -> Dictionary:
	var normalized := directory.strip_edges().simplify_path()
	if normalized.is_empty():
		return {"ok": true, "error": ""}
	if not DirAccess.dir_exists_absolute(normalized):
		return {"ok": false, "error": "Rebuilt directory does not exist: %s" % normalized}
	if not FileAccess.file_exists(normalized.path_join("project.godot")):
		return {"ok": false, "error": "Directory is missing project.godot: %s" % normalized}
	if not FileAccess.file_exists(normalized.path_join("tools/development_preview_host.tscn")):
		return {"ok": false, "error": "Directory is missing tools/development_preview_host.tscn: %s" % normalized}
	return {"ok": true, "error": ""}


static func validate_optional_file(path: String, label: String) -> Dictionary:
	var normalized := path.strip_edges().simplify_path()
	if normalized.is_empty():
		return {"ok": true, "error": ""}
	if not FileAccess.file_exists(normalized):
		return {"ok": false, "error": "%s was not found: %s" % [label, normalized]}
	return {"ok": true, "error": ""}
