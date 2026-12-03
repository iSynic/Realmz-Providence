class_name ProvidenceRebuiltPackageContext
extends RefCounted

const FILE_NAME := "rebuilt-package-context.json"
const MAX_BYTES := 65536
const REQUIRED := ["applicationPackage", "applicationCampaignId", "applicationPackageHash", "classicApplicationDataDirectory"]
const PATHS := ["applicationPackage", "applicationMediaCatalogPath", "classicApplicationDataDirectory"]


static func resolve(library_root: String, settings_path: String = ProvidenceRebuiltPreviewSettings.SETTINGS_PATH) -> Dictionary:
	var candidate := _select_candidate(library_root, settings_path)
	var path := str(candidate.get("path", ""))
	var explicit := bool(candidate.get("explicit", false))
	if path.is_empty() or (not explicit and not FileAccess.file_exists(path)):
		return {"ok": true, "parameters": {}}
	return validate_file(path)


static func describe(library_root: String, settings_path: String = ProvidenceRebuiltPreviewSettings.SETTINGS_PATH) -> Dictionary:
	var candidate := _select_candidate(library_root, settings_path)
	var path := str(candidate.get("path", ""))
	var explicit := bool(candidate.get("explicit", false))
	var source := str(candidate.get("source", "None"))
	if path.is_empty() or (not explicit and not FileAccess.file_exists(path)):
		return {"configured": false, "ok": true, "source": "None", "path": "", "error": ""}
	var validated := validate_file(path)
	return {
		"configured": true,
		"ok": bool(validated.get("ok", false)),
		"source": source,
		"path": path,
		"error": str(validated.get("error", "")),
	}


static func validate_file(path: String) -> Dictionary:
	var normalized := path.strip_edges().simplify_path()
	if normalized.is_empty():
		return _failure("Choose a valid rebuilt-package-context.json file.")
	var file := FileAccess.open(normalized, FileAccess.READ)
	if file == null or file.get_length() > MAX_BYTES:
		return _failure("Could not read the configured Rebuilt application support (%s). Update it in Edit → Preferences… or choose a complete paired stock library." % normalized)
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not parsed is Dictionary:
		return _failure("The configured Rebuilt application support is not a valid context file.")
	var context: Dictionary = parsed.duplicate(true)
	for key: String in REQUIRED:
		if not context.get(key) is String or str(context[key]).strip_edges().is_empty():
			return _failure("The configured Rebuilt application support is missing %s." % key)
	for key: String in PATHS:
		if not context.has(key):
			continue
		if not context[key] is String:
			return _failure("The configured Rebuilt support path %s is invalid." % key)
		var value := str(context[key]).strip_edges()
		if value.is_empty():
			return _failure("The configured Rebuilt support path %s is empty." % key)
		context[key] = value.simplify_path() if value.is_absolute_path() else normalized.get_base_dir().path_join(value).simplify_path()
	var package_path := str(context.get("applicationPackage", ""))
	if not FileAccess.file_exists(package_path):
		return _failure("Configured Rebuilt application package was not found at %s. Update the context in Edit → Preferences…." % package_path)
	var data_dir := str(context.get("classicApplicationDataDirectory", ""))
	if not DirAccess.dir_exists_absolute(data_dir):
		return _failure("Configured Classic application data directory was not found at %s. Update the context in Edit → Preferences…." % data_dir)
	if context.has("applicationMediaCatalogPath"):
		var catalog_path := str(context.get("applicationMediaCatalogPath", ""))
		if not FileAccess.file_exists(catalog_path):
			return _failure("Configured Rebuilt media catalog was not found at %s. Update the context in Edit → Preferences…." % catalog_path)
	return {"ok": true, "parameters": {"packageFinalization": context}}


static func _select_candidate(library_root: String, settings_path: String) -> Dictionary:
	var env_path := OS.get_environment("PROVIDENCE_REBUILT_PACKAGE_CONTEXT").strip_edges()
	if not env_path.is_empty():
		return {"path": env_path.simplify_path(), "explicit": true, "source": "Environment"}
	var saved_path := ProvidenceRebuiltPreviewSettings.get_value(
		ProvidenceRebuiltPreviewSettings.KEY_PACKAGE_CONTEXT_PATH,
		settings_path
	)
	if not saved_path.is_empty():
		return {"path": saved_path, "explicit": true, "source": "Preferences"}
	var normalized_library := library_root.strip_edges()
	if not normalized_library.is_empty():
		return {"path": normalized_library.path_join(FILE_NAME).simplify_path(), "explicit": false, "source": "Application library"}
	return {"path": "", "explicit": false, "source": "None"}


static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
