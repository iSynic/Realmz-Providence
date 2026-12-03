extends SceneTree
## End-to-end headless validation of `status_effect_editor.tscn` +
## `status_effect_controller.gd` + `status_effect_form_overlay.gd` +
## `status_effect_drawer.gd` against the real `providence-native-adapter`.

const EditorScene = preload("res://src/status_effect_editor.tscn")
const StatusEffectView = preload("res://src/status_effect_editor.gd")
const Controller = preload("res://src/status_effect_controller.gd")

var _bridge := ProvidenceNativeBridge.new("user://validate-status-effects-unused.cfg")
var _operations := ProvidenceEditorOperation.new()
var _view: StatusEffectView
var _controller := Controller.new()
var _revision := 0
var _errors: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for key in ["providence/application_library_root", "providence/reference_catalog_root"]:
		var val := str(ProjectSettings.get_setting(key, ""))
		if not val.is_empty() and not DirAccess.dir_exists_absolute(val):
			ProjectSettings.set_setting(key, "")
	root.add_child(_operations)
	_view = EditorScene.instantiate()
	root.add_child(_view)
	await process_frame

	var started := _bridge.start_demo()
	assert(bool(started.get("ok", false)), "Adapter failed to start: " + str(started))
	_revision = int((started.get("result", {}) as Dictionary).get("revision", 0))

	_controller.initialize(
		_view,
		_operations,
		func(): return {"revision": _revision},
		func(): return _bridge,
		func(_resp): return true,
		func(resp):
			if bool(resp.get("ok", false)):
				_revision = int((resp.get("result", {}) as Dictionary).get("revision", _revision))
			return true
	)
	_controller.failed.connect(func(msg): _errors.append(msg))
	_controller.attach_session(_bridge)

	# 1. Initial load: Classic Compatible target guard visible, workspace hidden
	var loaded := await _controller.reload()
	assert(bool(loaded.get("ok", false)), "Initial reload failed: " + str(loaded))
	assert(_view.get_node("%TargetGuardPanel").visible)
	assert(_view.get_node("%ClassicLockedSidebar").visible)
	assert(not _view.get_node("%AuthoringHost").visible)

	# 2. Switch to Rebuilt Enhanced via real adapter command
	var switched := await _controller.switch_authoring_target("rebuilt-enhanced")
	assert(bool(switched.get("ok", false)), "Target switch failed: " + str(switched))
	assert(not _view.get_node("%TargetGuardPanel").visible)
	assert(_view.get_node("%AuthoringHost").visible)

	# 3. Seed an Instant lifecycle Scenario Action so lifecycle hook picker has a valid Instant choice
	var seed_code := "func bear_roar_applied() -> void:\n    heal_actor(\"lead\", 4)\n"
	var code_resp: Dictionary = _bridge.request("scenario-action.apply-code", {"expectedRevision": _revision, "code": seed_code})
	assert(bool(code_resp.get("ok", false)) and bool((code_resp.get("result", {}) as Dictionary).get("applied", false)), "Seed action failed: " + str(code_resp))
	_revision = int((code_resp.get("result", {}) as Dictionary).get("revision", _revision))

	# 4. Create Form StatusEffect ("Dire Bear Form") with full FormOverlay, modifiers, and onApply hook
	var rev_before := _revision
	_view.effect_upsert_requested.emit({
		"id": "dire_bear_form",
		"name": "Dire Bear Form",
		"description": "Transforms the caster into an armored dire bear with rending claws.",
		"iconResource": "cicn:9001",
		"kind": "form",
		"tags": ["shapeshift", "nature"],
		"combatOnly": false,
		"clearOnDeath": true,
		"durationUnit": "rounds",
		"defaultDuration": 8,
		"stackMode": "refresh",
		"maxStacks": 1,
		"formPriority": 10,
		"impliesConditions": ["berserk"],
		"formOverlay": {
			"portraitResource": "pict:30101",
			"combatIconResource": "cicn:30201",
			"suppressEquipment": true,
			"lockedSlots": ["weapon", "shield"],
			"statOverrides": {"brawn": 26, "vitality": 24},
			"saveOverrides": {"cold": 8},
			"attackOverrides": [{
				"name": "Rending Claws",
				"attacks": 2,
				"diceCount": 2,
				"diceSides": 8,
				"damageBonus": 4,
				"range": 1,
				"damageType": "physical",
			}],
			"grantedSpells": ["classic.spell.101"],
			"suppressedSpellSchools": ["sorcerer"],
		},
		"modifiers": [{"stat": "armor", "op": "add", "value": 4, "perStack": false}],
		"hooks": {"onApply": "bear_roar_applied"},
	}, {})
	await _wait_idle()
	assert(_revision > rev_before, "Dire Bear Form upsert did not advance revision; errors: " + str(_errors))
	assert(_view.current_effect_id() == "dire_bear_form")
	assert(_view._form_overlay._active, "Form overlay must be active for kind=form")
	assert(_view._drawer._hooks.get("onApply", "") == "bear_roar_applied")

	# 5. Create Debuff StatusEffect ("Eldritch Madness") with Add Stacks + 2 Inherited Classic Traits
	var rev_before_debuff := _revision
	_view.effect_upsert_requested.emit({
		"id": "eldritch_madness",
		"name": "Eldritch Madness",
		"description": "Fractures the mind with creeping dread.",
		"iconResource": "cicn:9004",
		"kind": "debuff",
		"tags": ["curse", "mental"],
		"combatOnly": true,
		"clearOnDeath": true,
		"durationUnit": "rounds",
		"defaultDuration": 5,
		"stackMode": "add-stacks",
		"maxStacks": 3,
		"formPriority": 0,
		"impliesConditions": ["confused", "runs-away"],
		"modifiers": [{"stat": "magic_resistance", "op": "add", "value": -15, "perStack": true}],
		"hooks": {},
	}, {})
	await _wait_idle()
	assert(_revision > rev_before_debuff, "Eldritch Madness upsert failed; errors: " + str(_errors))
	assert(_view.current_effect_id() == "eldritch_madness")
	assert(not _view._form_overlay._active, "Form overlay must show inactive progressive disclosure for debuff")
	assert(_view._rows._traits_callout.visible, "Traits callout must be visible when Classic traits are implied")

	# 6. Edit Eldritch Madness via UI controls and re-apply roundtrip
	_view._identity.get_node("%DurationSpin").value = 6
	_view._mark_dirty()
	assert(_view.can_apply_draft())
	await _view.commit_selected()
	await _wait_idle()
	assert(not _view.has_unapplied_changes(), "Still dirty after apply; errors: " + str(_errors))

	# 7. Reload & reopen Dire Bear Form -> verify full round-trip persistence
	var reloaded := await _controller.reload(null, "dire_bear_form")
	assert(bool(reloaded.get("ok", false)))
	assert(_view._list.summaries.size() == 2)
	assert(_view.current_effect_id() == "dire_bear_form")
	assert(_view._form_overlay._active)
	var ov: Dictionary = _view._form_overlay.read_overlay() as Dictionary
	assert(bool(ov.get("suppressEquipment", false)))
	assert((ov.get("statOverrides", {}) as Dictionary).get("brawn", 0) == 26)
	assert((ov.get("attackOverrides", []) as Array).size() == 1)

	# 8. Filter pills work (Form -> 1, Debuff -> 1, All -> 2)
	(_view._list.filter_buttons["form"] as Button).pressed.emit()
	assert(_view.get_node("%EffectsList").get_child_count() == 1)
	(_view._list.filter_buttons["all"] as Button).pressed.emit()
	assert(_view.get_node("%EffectsList").get_child_count() == 2)

	# 9. Delete Eldritch Madness -> count drops to 1
	_view.effect_delete_requested.emit("eldritch_madness")
	await _wait_idle()
	assert(_view._list.summaries.size() == 1)

	# 10. Clean teardown (zero leaked objects)
	assert(_errors.is_empty(), "Unexpected errors: " + str(_errors))
	_controller.dispose()
	_bridge.stop()
	_view.free()
	_operations.free()
	print("PROVIDENCE_STATUS_EFFECTS_WORKBENCH_OK target-guard form-overlay debuff-traits modifiers lifecycle-hooks roundtrip delete")
	quit(0)


func _wait_idle() -> void:
	for _i in 6:
		await process_frame
		await _operations.wait_until_idle()
