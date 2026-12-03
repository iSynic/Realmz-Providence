## View Scenario decodes a Classic folder into a scratch store so the editors can
## read it. The scratch lives under the editor's own data folder, is never offered
## as a project, and is removed when the view closes. Nothing here touches the
## scenario folder itself.
extends RefCounted

const ROOT := "user://scenario-views"
const STALE_SECONDS := 2 * 24 * 60 * 60


## Extends an auxiliary adapter launch into a read-only scenario view launch.
static func prepare(directory: String, auxiliary: Dictionary, application_data: String) -> Dictionary:
	var scenario := directory.strip_edges().replace("\\", "/").simplify_path()
	if scenario.is_empty() or not DirAccess.dir_exists_absolute(scenario):
		return {"ok": false, "error": "Choose an existing scenario folder to view."}
	if FileAccess.file_exists(scenario.path_join("project.providence.json")):
		return {"ok": false, "error": "%s is a Providence project. Use Open Project instead." % scenario}
	var root := ProjectSettings.globalize_path(ROOT)
	if DirAccess.make_dir_recursive_absolute(root) != OK:
		return {"ok": false, "error": "The scenario view could not be prepared in %s." % root}
	purge_stale(root)
	var scratch := root.path_join(Crypto.new().generate_random_bytes(16).hex_encode())
	var arguments := PackedStringArray([auxiliary.arguments[0], scenario, "--scratch", scratch])
	if not application_data.is_empty(): arguments.append_array(["--application-data-directory", application_data])
	arguments.append_array((auxiliary.arguments as PackedStringArray).slice(1))
	var prepared := auxiliary.duplicate()
	prepared["arguments"] = arguments
	prepared["view"] = {"directory": scenario, "scratch": scratch}
	return prepared


## Removes one view's scratch store after its adapter has stopped.
static func release(view: Dictionary) -> void:
	var scratch := str(view.get("scratch", ""))
	if _is_scratch(scratch): _remove_tree(scratch)


## A crash can leave a scratch store behind. Only old ones are removed, so a
## second editor window that is still viewing keeps its store.
static func purge_stale(root: String) -> void:
	var now := Time.get_unix_time_from_system()
	for entry in DirAccess.get_directories_at(root):
		var path := root.path_join(entry)
		if _is_scratch(path) and now - FileAccess.get_modified_time(path) > STALE_SECONDS: _remove_tree(path)


# Deletion is confined to generated names directly under the scratch root.
static func _is_scratch(path: String) -> bool:
	var root := ProjectSettings.globalize_path(ROOT).simplify_path()
	var name := path.get_file()
	return path.simplify_path().get_base_dir() == root and name.length() == 32 and name.is_valid_hex_number()


static func _remove_tree(path: String) -> void:
	var directory := DirAccess.open(path)
	if directory == null: return
	directory.include_hidden = true
	for entry in directory.get_directories():
		# A link is removed as a name; its target is never followed.
		if directory.is_link(entry): directory.remove(entry)
		else: _remove_tree(path.path_join(entry))
	for entry in directory.get_files(): directory.remove(entry)
	DirAccess.remove_absolute(path)
