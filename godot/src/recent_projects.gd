## The author's recently opened projects, newest first. This is editor preference
## state in the settings file; it never decides what a project contains.
extends RefCounted

const SECTION := "recent_projects"
const KEY := "paths"
const LIMIT := 10

var _settings_path: String


func _init(settings_path: String = "user://providence-settings.cfg") -> void:
	_settings_path = settings_path


## Each entry is {path, name, available}. A project whose folder has gone stays
## listed, marked unavailable, so the author can see what moved.
func entries() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for path: String in _paths():
		result.append({"path": path, "name": path.get_file(),
			"available": FileAccess.file_exists(path.path_join("project.providence.json"))})
	return result


func record(project_path: String) -> void:
	var path := _normalize(project_path)
	if path.is_empty(): return
	var paths := _paths()
	paths = paths.filter(func(existing: String): return not _same(existing, path))
	paths.push_front(path)
	_store(paths.slice(0, LIMIT))


func forget(project_path: String) -> void:
	var path := _normalize(project_path)
	_store(_paths().filter(func(existing: String): return not _same(existing, path)))


func clear() -> void:
	_store([])


func _paths() -> Array:
	var settings := ConfigFile.new()
	if settings.load(_settings_path) != OK: return []
	var stored: Variant = settings.get_value(SECTION, KEY, [])
	if not stored is Array: return []
	return (stored as Array).filter(func(entry: Variant): return entry is String and not (entry as String).is_empty())


func _store(paths: Array) -> void:
	var settings := ConfigFile.new()
	# Other preferences share this file; a missing file is simply a first save.
	settings.load(_settings_path)
	settings.set_value(SECTION, KEY, paths)
	settings.save(_settings_path)


static func _normalize(path: String) -> String:
	return path.strip_edges().replace("\\", "/").simplify_path()


static func _same(left: String, right: String) -> bool:
	# Windows and macOS project folders are case-insensitive.
	return left.to_lower() == right.to_lower() if OS.get_name() != "Linux" else left == right
