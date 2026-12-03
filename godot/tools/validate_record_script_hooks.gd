extends SceneTree
## End-to-end headless validation of Phase 3 Record Script Hooks mounted across
## Spells, Items, and Monsters, transitive sync-yield diagnostics, and the
## upgraded 34-command grouped Scenario Actions drawer against the real adapter.

var _shell: Control


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for key in ["providence/application_library_root", "providence/reference_catalog_root"]:
		var val := str(ProjectSettings.get_setting(key, ""))
		if not val.is_empty() and not DirAccess.dir_exists_absolute(val):
			ProjectSettings.set_setting(key, "")

	_shell = preload("res://src/editor_shell.tscn").instantiate()
	root.add_child(_shell)
	await _shell.startup_completed
	await _settle()
	var started: Dictionary = _shell._bridge.start_demo()
	assert(bool(started.get("ok", false)), "Adapter start failed: " + str(started))
	await _shell._activate_session(started)
	await _settle()

	# 1. Classic Compatible mode: Script Hooks tab/buttons MUST stay hidden across Spells, Items, Monsters
	await _shell._navigation.select_route("rules.spells")
	await _settle()
	var spell_view = _shell._documents.view("rules.spells")
	assert(not spell_view._hooks_tab_bar.visible, "Spell Script Hooks tab must be hidden in Classic Compatible mode")

	await _shell._navigation.select_route("economy.items")
	await _settle()
	var item_view = _shell._documents.view("economy.items")
	assert(not item_view._hooks_section_btn.visible, "Item Script Hooks section must be hidden in Classic Compatible mode")

	await _shell._navigation.select_route("combat.monsters")
	await _settle()
	var monster_view = _shell._documents.view("combat.monsters")
	assert(not monster_view.get_node("Workbench").form._hooks_section_btn.visible, "Monster Script Hooks section must be hidden in Classic Compatible mode")

	# 2. Switch to Rebuilt Enhanced and seed Phase 3 hook scripts (including transitive yield chain!)
	var rev := int(_shell._session_view.context().revision)
	rev = _req_rev("authoring-target.set", {"expectedRevision": rev, "target": "rebuilt-enhanced"})
	rev = _seed_action(rev, "validate_arcane_bolt", "func validate_arcane_bolt() -> void:\n    var healed: int = heal_actor(\"lead\", 0)\n    if healed >= 0:\n        return\n", ["spell"])
	rev = _seed_action(rev, "cast_arcane_bolt", "func cast_arcane_bolt() -> void:\n    show_text(\"An arc of silver lightning leaps forth.\")\n", ["spell"])
	rev = _seed_action(rev, "use_companion_horn", "func use_companion_horn() -> void:\n    show_text(\"You sound the brass horn across the ridge.\")\n", ["item"])
	rev = _seed_action(rev, "ward_tactics", "func ward_tactics() -> void:\n    heal_actor(\"lead\", 0)\n", ["monster-ai"])
	rev = _seed_action(rev, "_offer_surrender", "func _offer_surrender() -> void:\n    match choose(\"Parley with the sentinel?\", [\"Accept\", \"Refuse\"]):\n        \"Accept\":\n            return\n        \"Refuse\":\n            return\n", ["action", "encounter"])
	rev = _seed_action(rev, "ward_before_damage", "func ward_before_damage() -> void:\n    _offer_surrender()\n", ["rule-modifier"])

	await _shell._activate_session(_shell._bridge.request("session.describe"))
	await _settle()

	# 3. Verify Script Hooks tab is now visible in Spells & bind onValidate + onCast
	await _shell._navigation.select_route("rules.spells")
	await _settle()
	assert(spell_view._hooks_tab_bar.visible, "Spell Script Hooks tab must appear in Rebuilt Enhanced mode")
	var spell_id := str(spell_view.selected_definition().get("id", ""))
	assert(not spell_id.is_empty(), "Expected selected spell ID")
	rev = int(_shell._session_view.context().revision)
	rev = _req_rev("script-hooks.set", {
		"expectedRevision": rev,
		"ownerKind": "spell",
		"ownerId": spell_id,
		"hooks": {"onValidate": "validate_arcane_bolt", "onCast": "cast_arcane_bolt"},
	})
	await _shell._activate_session(_shell._bridge.request("session.describe"))
	await _settle()
	spell_view.show_script_hooks_tab(true)
	spell_view.script_hooks_refresh_requested.emit("spell", spell_id, str(spell_view.selected_definition().get("name", spell_id)))
	await _settle()
	assert(spell_view._hooks_panel._draft_hooks.get("onValidate", "") == "validate_arcane_bolt")
	assert(spell_view._hooks_panel._draft_hooks.get("onCast", "") == "cast_arcane_bolt")
	assert(spell_view._hooks_panel._diagnostics.is_empty(), "Valid spell hooks should have 0 diagnostics")
	assert(spell_view._hooks_tab_btn.text.contains("(2)"), "Spell hooks badge should show (2), got: " + spell_view._hooks_tab_btn.text)

	# 4. Verify Script Hooks section visible in Items & bind onUse
	await _shell._navigation.select_route("economy.items")
	await _settle()
	assert(item_view._hooks_section_btn.visible, "Item Script Hooks button must appear in Rebuilt Enhanced mode")
	var item_id := str(item_view.draft.definition.get("id", ""))
	assert(not item_id.is_empty(), "Expected selected item ID")
	rev = int(_shell._session_view.context().revision)
	rev = _req_rev("script-hooks.set", {
		"expectedRevision": rev,
		"ownerKind": "item",
		"ownerId": item_id,
		"hooks": {"onUse": "use_companion_horn"},
	})
	await _shell._activate_session(_shell._bridge.request("session.describe"))
	await _settle()
	item_view.show_script_hooks_tab(true)
	item_view.script_hooks_refresh_requested.emit("item", item_id, str(item_view.draft.definition.get("name", item_id)))
	await _settle()
	assert(item_view._hooks_panel._draft_hooks.get("onUse", "") == "use_companion_horn")
	assert(item_view._hooks_section_btn.text.contains("(1)"), "Item hooks badge should show (1), got: " + item_view._hooks_section_btn.text)

	# 5. Verify Monster Script Hooks surfaces transitive sync-yield diagnostic on Instant onBeforeDamage!
	await _shell._navigation.select_route("combat.monsters")
	await _settle()
	var mform = monster_view.get_node("Workbench").form
	assert(mform._hooks_section_btn.visible, "Monster Script Hooks button must appear in Rebuilt Enhanced mode")
	var m_native := int(monster_view.current_selection().get("nativeId", 0))
	var monster_id := "classic.monster.%d" % m_native
	rev = int(_shell._session_view.context().revision)
	rev = _req_rev("script-hooks.set", {
		"expectedRevision": rev,
		"ownerKind": "monster",
		"ownerId": monster_id,
		"hooks": {"chooseAiAction": "ward_tactics", "onBeforeDamage": "ward_before_damage"},
	})
	await _shell._activate_session(_shell._bridge.request("session.describe"))
	await _settle()
	monster_view.show_script_hooks_tab(true)
	monster_view.script_hooks_refresh_requested.emit("monster", monster_id, "Monster %d" % m_native)
	await _settle()
	assert(mform._hooks_panel._diagnostics.size() >= 1, "Transitive yielding hook on Instant onBeforeDamage must surface diagnostic")
	assert(mform._hooks_panel._drawer_diag_card.visible, "Diagnostic card must be visible in drawer")

	# 6. Verify Scenario Actions 57-command grouped drawer + context dimming for Instant hooks
	await _shell._navigation.select_route("scripts.scenario-actions")
	await _settle()
	var sa_view = _shell._documents.view("scripts.scenario-actions")
	var drawer = sa_view.get_node("%RightDrawer")
	assert(drawer._operations.size() == 57, "Expected 57 host operations in drawer, got " + str(drawer._operations.size()))
	assert(drawer._filter_all_btn.text == "All 57", "Got filter_all: " + drawer._filter_all_btn.text)
	assert(drawer._filter_instant_btn.text == "Instant 46", "Got filter_instant: " + drawer._filter_instant_btn.text)
	assert(drawer._filter_interactive_btn.text == "Interactive 11", "Got filter_interactive: " + drawer._filter_interactive_btn.text)
	drawer.set_action_context(["rule-modifier"])
	assert(drawer._instant_only_context, "rule-modifier context must enable Instant-only dimming")

	# 7. Clean teardown
	_shell._bridge.stop()
	_shell.free()
	_shell = null
	await process_frame
	print("PROVIDENCE_RECORD_SCRIPT_HOOKS_OK classic-hidden spells-hooks items-hooks monster-sync-yield-diag drawer-57-grouped")
	quit(0)


func _req_rev(method: String, params: Dictionary) -> int:
	var resp: Dictionary = _shell._bridge.request(method, params)
	assert(bool(resp.get("ok", false)), "Request failed (%s): %s" % [method, str(resp)])
	return int((resp.get("result", {}) as Dictionary).get("revision", 0))


func _seed_action(rev: int, action_id: String, code: String, contexts: Array) -> int:
	var r := _req_code_rev(rev, code)
	var opened: Dictionary = _shell._bridge.request("scenario-action.open", {"id": action_id})
	assert(bool(opened.get("ok", false)), "Open seeded action failed: " + str(opened))
	var act: Dictionary = ((opened.get("result", {}) as Dictionary).get("action", {}) as Dictionary).duplicate(true)
	act["allowedContexts"] = contexts
	var norm = preload("res://src/scenario_action_editor.gd")._normalize_json_ints(act)
	return _req_rev("scenario-action.apply-outline", {"expectedRevision": r, "action": norm})


func _req_code_rev(rev: int, code: String) -> int:
	var resp: Dictionary = _shell._bridge.request("scenario-action.apply-code", {"expectedRevision": rev, "code": code})
	assert(bool(resp.get("ok", false)) and bool((resp.get("result", {}) as Dictionary).get("applied", false)), "Apply code failed: " + str(resp))
	return int((resp.get("result", {}) as Dictionary).get("revision", 0))


func _settle() -> void:
	for _i in 6:
		await process_frame
		while _shell._operations.busy or _shell._bridge.operation_busy():
			await process_frame
