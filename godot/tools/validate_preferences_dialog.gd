extends SceneTree

var _failed := false
var _temp_root := ""


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_temp_root = OS.get_temp_dir().simplify_path().path_join("providence-prefs-test-%d" % Time.get_ticks_usec())
	if DirAccess.make_dir_recursive_absolute(_temp_root) != OK:
		_fail("Could not create temporary validation directory.")
		quit(1)
		return
	await _test_settings_persistence()
	await _test_controller_precedence()
	await _test_package_context_resolution()
	await _test_dialog_workflow()
	await _test_menu_command()
	_cleanup(_temp_root)
	if not _failed:
		print("PROVIDENCE_PREFERENCES_DIALOG_OK persistence=ok precedence=ok context=ok dialog=ok menu=ok")
	quit(1 if _failed else 0)


func _test_settings_persistence() -> void:
	var cfg_path := _temp_root.path_join("providence-settings.cfg")
	var seed := ConfigFile.new()
	seed.set_value("reference_libraries", "realmz_classic_application", "/keep/me")
	seed.save(cfg_path)
	var saved := ProvidenceRebuiltPreviewSettings.save_all({
		ProvidenceRebuiltPreviewSettings.KEY_REBUILT_ROOT: "/tmp/rebuilt-a",
		ProvidenceRebuiltPreviewSettings.KEY_GODOT_PATH: "/tmp/godot",
	}, cfg_path)
	_check(bool(saved.get("ok", false)), "Failed to save preview settings.")
	var loaded := ProvidenceRebuiltPreviewSettings.load_all(cfg_path)
	_check(loaded[ProvidenceRebuiltPreviewSettings.KEY_REBUILT_ROOT] == "/tmp/rebuilt-a", "Saved rebuilt_root did not round-trip.")
	_check(loaded[ProvidenceRebuiltPreviewSettings.KEY_GODOT_PATH] == "/tmp/godot", "Saved godot_path did not round-trip.")
	var verify_other := ConfigFile.new()
	_check(verify_other.load(cfg_path) == OK and str(verify_other.get_value("reference_libraries", "realmz_classic_application", "")) == "/keep/me",
		"Saving preview settings clobbered unrelated ConfigFile sections.")
	ProvidenceRebuiltPreviewSettings.save_all({ProvidenceRebuiltPreviewSettings.KEY_GODOT_PATH: ""}, cfg_path)
	_check(ProvidenceRebuiltPreviewSettings.get_value(ProvidenceRebuiltPreviewSettings.KEY_GODOT_PATH, cfg_path).is_empty(),
		"Clearing a setting did not erase it.")


func _test_controller_precedence() -> void:
	var fixture := _make_rebuilt_fixture("rebuilt-pref")
	var env_fixture := _make_rebuilt_fixture("rebuilt-env")
	var cfg_path := _temp_root.path_join("controller-settings.cfg")
	ProvidenceRebuiltPreviewSettings.save_all({
		ProvidenceRebuiltPreviewSettings.KEY_REBUILT_ROOT: fixture.rebuilt,
		ProvidenceRebuiltPreviewSettings.KEY_GODOT_PATH: fixture.godot,
		ProvidenceRebuiltPreviewSettings.KEY_PREVIEW_BRIDGE_PATH: fixture.bridge,
	}, cfg_path)
	var controller: ProvidenceRebuiltPreviewController = load("res://src/rebuilt_preview_controller.tscn").instantiate()
	controller.settings_path = cfg_path
	root.add_child(controller)
	await process_frame

	var resolved := controller.describe_resolution()
	_check(bool(resolved.ok), "Controller did not resolve valid Preferences overrides: %s" % str(resolved.error))
	_check(str(resolved.rebuiltSource) == "Preferences" and str(resolved.rebuiltRoot) == fixture.rebuilt,
		"Expected rebuilt_root to resolve from Preferences.")
	_check(str(resolved.godotSource) == "Preferences" and str(resolved.godotExecutable) == fixture.godot,
		"Expected godot_path to resolve from Preferences.")
	_check(str(resolved.previewSource) == "Preferences" and str(resolved.previewExecutable) == fixture.bridge,
		"Expected preview_bridge_path to resolve from Preferences.")

	OS.set_environment("PROVIDENCE_REBUILT_ROOT", env_fixture.rebuilt)
	var env_resolved := controller.describe_resolution()
	OS.set_environment("PROVIDENCE_REBUILT_ROOT", "")
	_check(str(env_resolved.rebuiltSource) == "Environment" and str(env_resolved.rebuiltRoot) == env_fixture.rebuilt,
		"Environment variable must take precedence over saved Preferences.")

	ProvidenceRebuiltPreviewSettings.save_all({
		ProvidenceRebuiltPreviewSettings.KEY_REBUILT_ROOT: _temp_root.path_join("does-not-exist"),
	}, cfg_path)
	var missing := controller.describe_resolution()
	_check(not bool(missing.ok) and str(missing.error).contains("Edit → Preferences…"),
		"Broken saved Rebuilt path should guide the user to Edit → Preferences…: %s" % str(missing.error))

	controller.queue_free()
	await process_frame


func _test_package_context_resolution() -> void:
	var cfg_path := _temp_root.path_join("context-settings.cfg")
	var ctx_dir := _temp_root.path_join("ctx")
	var data_dir := ctx_dir.path_join("Realmz Data")
	DirAccess.make_dir_recursive_absolute(data_dir)
	var app_pkg := ctx_dir.path_join("application.realmz2")
	var media_json := ctx_dir.path_join("media.json")
	_write_text(app_pkg, "pkg")
	_write_text(media_json, "{}")
	var valid_ctx := ctx_dir.path_join("rebuilt-package-context.json")
	_write_text(valid_ctx, JSON.stringify({
		"applicationPackage": "application.realmz2",
		"applicationCampaignId": "realmz-classic-application-library",
		"applicationPackageHash": "deadbeef",
		"applicationMediaCatalogPath": "media.json",
		"classicApplicationDataDirectory": "Realmz Data",
	}))
	var broken_ctx := ctx_dir.path_join("broken-context.json")
	_write_text(broken_ctx, JSON.stringify({
		"applicationPackage": "missing.realmz2",
		"applicationCampaignId": "realmz-classic-application-library",
		"applicationPackageHash": "deadbeef",
		"classicApplicationDataDirectory": "Realmz Data",
	}))

	ProvidenceRebuiltPreviewSettings.save_all({
		ProvidenceRebuiltPreviewSettings.KEY_PACKAGE_CONTEXT_PATH: valid_ctx,
	}, cfg_path)
	var resolved := ProvidenceRebuiltPackageContext.resolve("", cfg_path)
	_check(bool(resolved.get("ok", false)), "Valid relative package context from Preferences failed: %s" % str(resolved.get("error", "")))
	var desc := ProvidenceRebuiltPackageContext.describe("", cfg_path)
	_check(str(desc.get("source", "")) == "Preferences" and bool(desc.get("ok", false)), "Package context describe did not report Preferences source.")

	ProvidenceRebuiltPreviewSettings.save_all({
		ProvidenceRebuiltPreviewSettings.KEY_PACKAGE_CONTEXT_PATH: broken_ctx,
	}, cfg_path)
	var broken := ProvidenceRebuiltPackageContext.resolve("", cfg_path)
	_check(not bool(broken.get("ok", false)) and str(broken.get("error", "")).contains("Edit → Preferences…"),
		"Missing applicationPackage in context must guide the user to Edit → Preferences…: %s" % str(broken.get("error", "")))


func _test_dialog_workflow() -> void:
	var fixture := _make_rebuilt_fixture("rebuilt-dialog")
	var cfg_path := _temp_root.path_join("dialog-settings.cfg")
	var dialog := ProvidencePreferencesDialog.new()
	dialog.settings_path = cfg_path
	root.add_child(dialog)
	await process_frame

	var saved_count := [0]
	dialog.preferences_saved.connect(func(): saved_count[0] += 1)
	dialog.set_values({ProvidenceRebuiltPreviewSettings.KEY_REBUILT_ROOT: _temp_root.path_join("missing-dir")})
	_check(dialog.get_ok_button().disabled, "Save must stay disabled for an invalid Rebuilt directory.")
	var bad_save := dialog.save_preferences()
	_check(not bool(bad_save.get("ok", false)), "Invalid preferences should not save.")

	dialog.set_values({
		ProvidenceRebuiltPreviewSettings.KEY_REBUILT_ROOT: fixture.rebuilt,
		ProvidenceRebuiltPreviewSettings.KEY_GODOT_PATH: fixture.godot,
		ProvidenceRebuiltPreviewSettings.KEY_PREVIEW_BRIDGE_PATH: fixture.bridge,
	})
	_check(not dialog.get_ok_button().disabled, "Save must enable when entered overrides are valid.")
	var good_save := dialog.save_preferences()
	_check(bool(good_save.get("ok", false)) and saved_count[0] == 1, "Valid preferences failed to save or emit preferences_saved.")
	_check(ProvidenceRebuiltPreviewSettings.get_value(ProvidenceRebuiltPreviewSettings.KEY_REBUILT_ROOT, cfg_path) == fixture.rebuilt,
		"Dialog did not persist rebuilt_root to settings file.")

	dialog.set_values({})
	var clear_save := dialog.save_preferences()
	_check(bool(clear_save.get("ok", false)) and ProvidenceRebuiltPreviewSettings.get_value(ProvidenceRebuiltPreviewSettings.KEY_REBUILT_ROOT, cfg_path).is_empty(),
		"Clearing preferences in dialog did not remove saved overrides.")

	dialog.queue_free()
	await process_frame


func _test_menu_command() -> void:
	var menu := load("res://src/application_menu.tscn").instantiate() as ProvidenceApplicationMenu
	root.add_child(menu)
	await process_frame
	menu.update_command_state({"sessionConnected": false})
	_check(menu.is_command_enabled(&"edit.preferences"), "Edit -> Preferences must be enabled even before a project is open.")
	menu.update_command_state({"sessionConnected": true, "busy": true})
	_check(not menu.is_command_enabled(&"edit.preferences"), "Edit -> Preferences must disable while busy.")
	menu.update_command_state({"sessionConnected": true, "busy": false})
	_check(menu.is_command_enabled(&"edit.preferences"), "Edit -> Preferences must re-enable after busy finishes.")
	menu.queue_free()
	await process_frame


func _make_rebuilt_fixture(label: String) -> Dictionary:
	var base := _temp_root.path_join(label)
	var rebuilt := base.path_join("rebuilt")
	var tools := rebuilt.path_join("tools")
	DirAccess.make_dir_recursive_absolute(tools)
	var godot := base.path_join("godot.exe")
	var bridge := base.path_join("providence-rebuilt-preview.exe")
	_write_text(rebuilt.path_join("project.godot"), "[application]\n")
	_write_text(tools.path_join("development_preview_host.tscn"), "[gd_scene format=3]\n")
	_write_text(godot, "bin")
	_write_text(bridge, "bin")
	return {"rebuilt": rebuilt.simplify_path(), "godot": godot.simplify_path(), "bridge": bridge.simplify_path()}


func _write_text(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(text)
		file.close()


func _cleanup(dir_path: String) -> void:
	if dir_path.is_empty() or not DirAccess.dir_exists_absolute(dir_path):
		return
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while not entry.is_empty():
		if entry != "." and entry != "..":
			var child := dir_path.path_join(entry)
			if dir.current_is_dir():
				_cleanup(child)
			else:
				DirAccess.remove_absolute(child)
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(dir_path)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_fail(message)


func _fail(message: String) -> void:
	_failed = true
	push_error("PROVIDENCE_PREFERENCES_DIALOG_FAILED: %s" % message)
