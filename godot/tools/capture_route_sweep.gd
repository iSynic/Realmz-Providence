extends SceneTree

# Opens a project in the real editor shell and saves one capture per sidebar
# route, so a visual review can see every workbench at one viewport.
# Requires a rendering display. Environment:
#   SWEEP_PROJECT  project folder to open (use a copy; the editor takes its writer lock)
#   SWEEP_OUT      existing output folder for <route-identity>.png files
#   SWEEP_W/H      logical viewport size, for example 1920 and 1080
#   SWEEP_ONLY     optional comma-separated route identities
#   SWEEP_UI_SCALE optional UI scale preference ("100" captures at true logical size
#                  instead of the display's automatic scale)

const Catalog = preload("res://src/route_catalog.gd")


func _initialize() -> void:
	_apply_ui_scale(OS.get_environment("SWEEP_UI_SCALE"))
	await process_frame
	var size := Vector2i(int(OS.get_environment("SWEEP_W")), int(OS.get_environment("SWEEP_H")))
	DisplayServer.window_set_size(size)
	await process_frame
	root.content_scale_size = size
	var editor: Control = (load("res://src/editor_shell.tscn") as PackedScene).instantiate()
	root.add_child(editor)
	for _f in range(6): await process_frame
	await _settle(editor)
	await editor._project_session.open_project(OS.get_environment("SWEEP_PROJECT"))
	await _settle(editor)
	var out := OS.get_environment("SWEEP_OUT")
	var only := OS.get_environment("SWEEP_ONLY")
	var seen := {}
	for domain in Catalog.ROUTES:
		var routes: Array = Catalog.ROUTES[domain].get("sidebarRoutes", Catalog.ROUTES[domain].routes)
		for route in routes:
			var identity: String = route[3]
			if seen.has(identity): continue
			seen[identity] = true
			if not only.is_empty() and not identity in only.split(","): continue
			await editor._navigation.activate_domain(domain, false)
			await editor._navigation.route_requested(identity, str(route[2]), str(route[0]))
			for _f in range(45): await process_frame
			await _settle(editor)
			var image := root.get_viewport().get_texture().get_image()
			image.save_png("%s/%s.png" % [out, identity])
			print("SWEEP_OK ", identity)
	editor.queue_free()
	await process_frame
	quit(0)


func _apply_ui_scale(scale: String) -> void:
	if scale.is_empty(): return
	var settings := ConfigFile.new()
	settings.set_value("display", "ui_scale", scale)
	var path := ProjectSettings.globalize_path("user://sweep-display.cfg")
	settings.save(path)
	OS.set_environment("PROVIDENCE_DISPLAY_SETTINGS_PATH", path)


func _settle(editor: Control) -> void:
	await editor._operations.wait_until_idle()
	for _f in range(15): await process_frame
