extends SceneTree


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not FileAccess.file_exists(args[0].path_join("assets-corpus-disposable.marker")):
		quit(2)
		return
	var shell = load("res://src/editor_shell.tscn").instantiate()
	root.add_child(shell)
	if not shell.startup_presentable: await shell.startup_completed
	await shell._project_session.open_project(args[0])
	assert(shell._bridge.is_project_backed())
	var revision: int = shell._session_view.revision
	# Media pages leave cross-media navigation to the route tabs: Reference
	# Libraries opens stock media and the Assets sidebar opens My Library.
	for tab in [7, 8, 9]:
		for entry in [["assets.library-assets", "stock"], ["assets.project-assets", "personal"]]:
			await shell._navigation.select_tab(tab)
			await shell._navigation.select_route(entry[0])
			if entry[1] == "personal": shell._assets.library_workbench.get_node("%Personal").pressed.emit()
			await shell._assets.catalog_ready
			assert(not shell._unapplied_dialog.visible)
			var library = shell._assets.library_workbench
			assert(library != null and shell._document_tabs.get_current_tab_control() == library)
			assert(library._scope == entry[1] and shell._session_view.revision == revision)
			if entry[1] == "stock":
				assert(not library.get_node("%Gallery")._rows.is_empty())
			else:
				assert(library.get_node("%Bag").is_visible_in_tree() and library.get_node("%Vault").is_visible_in_tree())
			await process_frame
	shell._bridge.stop()
	print("PROVIDENCE_LIBRARY_NAVIGATION_OK picture-sound-icon-tabs route-and-sidebar-entry personal-stock no-mutation")
	quit()
