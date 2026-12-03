extends RefCounted

# A Library entry's "Copies as Monster N" follows its applied preferred number: Apply reads the
# new plan inside its own operation, an unapplied number only promises a new target, and
# clearing an absent preference leaves the draft clean.

class Bridge extends "res://src/native_bridge.gd":
	var preferred := 0
	var library_revision := 2
	var calls: Array = []
	func is_project_backed() -> bool: return true
	func _request(method: String, params: Dictionary) -> Dictionary:
		calls.append(method)
		match method:
			"monster.catalog":
				return {"ok": true, "result": {"revision": 7, "catalog": {"offset": params.offset, "total": 1, "items": [
					{"nativeId": 1, "displayName": "Fixture monster", "availableSets": [0], "iconId": 392}]}}}
			"monster.open":
				return {"ok": true, "result": {"revision": 7, "setId": params.setId, "monster": {
					"nativeId": params.nativeId, "identity": "monster:%d:%d" % [params.setId, params.nativeId], "iconId": 392, "notOnMenu": false}}}
			"monster-library.list":
				return {"ok": true, "result": {"revision": library_revision, "offset": params.offset, "total": 1, "items": [
					{"identity": "library:custom:0", "label": "Custom fixture", "ownership": "custom", "preferredScenarioMonsterId": preferred,
					"hitDice": 1, "armor": 1, "agility": 1, "iconId": 392}]}}
			"monster-library.describe": return {"ok": true, "result": {"revision": library_revision, "canUndo": false, "canRedo": false}}
			"monster-library.open": return {"ok": true, "result": _entry()}
			"monster-library.draft.prepare": return {"ok": true, "result": {"valid": true}}
			"monster-library.draft.apply":
				preferred = int(params.draft.get("preferredScenarioMonsterId", preferred))
				library_revision += 1
				return {"ok": true, "result": {"document": _entry(), "revision": library_revision}}
			"monster-library.population-plan":
				return {"ok": true, "result": {"format": "providence.monster-population-plan.v1", "projectRevision": params.expectedRevision,
					"libraryRevision": params.expectedLibraryRevision, "offset": params.offset, "total": 1, "rows": [
					{"identity": params.entryIds[0], "targetId": preferred if preferred > 0 else 2, "reason": "preferred-slot" if preferred > 0 else "next-open-slot"}]}}
			"monster-rewards.preview": return {"ok": true, "result": {}}
			"monster-appearance.open": return {"ok": true, "result": {"format": "providence.monster-appearance.v1", "iconId": params.iconId, "state": "missing"}}
		return {"ok": false, "error": "Unexpected monster command " + method}
	func _entry() -> Dictionary:
		var entry := {"identity": "library:custom:0", "ownership": "custom", "label": "Custom fixture", "template": {"iconId": 392}}
		if preferred > 0: entry["preferredScenarioMonsterId"] = preferred
		return {"revision": library_revision, "projectRevision": 7, "protected": false, "entry": entry}


static func verify(root: Window) -> void:
	var bridge := Bridge.new()
	var operations := ProvidenceEditorOperation.new()
	root.add_child(operations)
	var route: Control = load("res://src/monster_editor.tscn").instantiate()
	root.add_child(route)
	route.configure_operations(operations, func(): return bridge)
	route.configure_authoring(func(_response): return true)
	var view: Control = route.get_node("Workbench")
	assert((await route.reload(bridge)).ok)
	assert((await view.library.open_entry("library:custom:0")).ok and view.draft_domain() == "library")
	var hint := view.form.get_node("%Hint") as Label
	assert(hint.text == "Copies as Monster 2", "An entry without a preference did not name the next open number: " + hint.text)
	var preferred := view.form.get_node("%PreferredScenarioId") as LineEdit
	preferred.text = "0"
	preferred.text_changed.emit("0")
	preferred.text = ""
	preferred.text_changed.emit("")
	assert(not view.has_unapplied_changes(), "Clearing an absent preferred number made the draft dirty")
	preferred.text = "40"
	preferred.text_changed.emit("40")
	assert(view.has_unapplied_changes() and hint.text == "Apply to see the number a copy receives", "An unapplied preferred number did not ask for Apply: " + hint.text)
	var applied: Dictionary = await route.commit_selected()
	assert(applied.ok and not view.has_unapplied_changes(), "Applying the preferred number failed")
	assert(hint.text == "Copies as Monster 40", "Apply left a stale copy target: " + hint.text)
	var after_apply: Array = bridge.calls.slice(bridge.calls.rfind("monster-library.draft.apply"))
	assert(after_apply.has("monster-library.population-plan") and not operations.busy, "The copy target was not read inside the Apply operation")
	bridge.stop()
	route.free()
	operations.free()
