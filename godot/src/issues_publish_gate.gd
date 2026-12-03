extends RefCounted

## Editing checks and the publish check are separate native passes: a scenario can
## pass every editing check while its package still refuses a record. When Issues
## is clean, this asks the publish check for the project's authoring target so the
## page never announces "no problems" over a blocked package.

signal changed(status: String, blockers: Array, target: String)
signal _woke

const Language = preload("res://src/publish_blocker_language.gd")
## Open and Save end without a completion signal, so the gate waits on busy_changed,
## which every operation emits, and the deadline is only a backstop.
var wait_for_session_ms := 10000

var _job := ProvidenceReadinessJob.new()
var _generation := 0


func configure(operations: ProvidenceEditorOperation) -> void:
	_job.operations = operations


func cancel() -> void:
	_generation += 1
	_job.cancel()


func check(bridge) -> void:
	_generation += 1
	var generation := _generation
	if bridge == null or _job.operations == null:
		changed.emit("failed", [], "")
		return
	changed.emit("checking", [], "")
	_job.bridge = bridge
	# Another operation may still hold the session, or claim it between the wait and
	# the describe; the page stays "checking" until the session is free or the wait ends.
	var described := {"busy": true}
	var deadline := Time.get_ticks_msec() + wait_for_session_ms
	while described.get("busy", false):
		while _job.operations.busy:
			if Time.get_ticks_msec() >= deadline:
				changed.emit("busy", [], "")
				return
			await _wait_for_session(deadline - Time.get_ticks_msec())
			if generation != _generation: return
		described = await _job.operations.run_workflow(bridge, "", func(op): return await op.request("session.describe", {}))
		if generation != _generation: return
	if not described.get("ok", false):
		changed.emit("failed", [], "")
		return
	var result: Variant = described.get("result", {})
	var rebuilt := result is Dictionary and str(result.get("authoringTarget", "")) == "rebuilt-enhanced"
	var label := "Rebuilt" if rebuilt else "Legacy Realmz"
	var params := {"target": "rebuilt" if rebuilt else "classic", "offset": 0, "limit": 8}
	if rebuilt:
		if not bridge.has_method("current_application_library_root"):
			changed.emit("failed", [], label)
			return
		var support := ProvidenceRebuiltPackageContext.resolve(bridge.current_application_library_root())
		if not support.get("ok", false):
			changed.emit("failed", [], label)
			return
		params.merge(support.parameters)
	var response := await _job.run(params, func(): return generation == _generation)
	if generation != _generation: return
	if not response.get("ok", false):
		changed.emit("failed", [], label)
		return
	var page: Dictionary = response.result
	if str(page.get("status", "")) != "blocked":
		changed.emit("clear", [], label)
		return
	await _job.operations.run_workflow(bridge, "", func(op):
		await Language.name_sources(page, op.request)
		return {"ok": true})
	if generation != _generation: return
	var rows: Array = Language.blocking_records(page)
	if rows.is_empty():
		for group: Variant in page.get("groups", []):
			if group is Dictionary: rows.append({"text": Language.describe(str(group.get("code", "")), int(group.get("count", 0))), "source": "", "field": ""})
	changed.emit("blocked", rows, label)


# Wakes on the next busy change or when the remaining wait runs out, whichever is first.
func _wait_for_session(remaining_ms: int) -> void:
	var wake := func(): _woke.emit()
	var on_busy := wake.unbind(2)
	_job.operations.busy_changed.connect(on_busy, CONNECT_ONE_SHOT)
	var timer := (Engine.get_main_loop() as SceneTree).create_timer(maxf(0.0, remaining_ms / 1000.0))
	timer.timeout.connect(wake)
	await _woke
	if _job.operations.busy_changed.is_connected(on_busy): _job.operations.busy_changed.disconnect(on_busy)
	if timer.timeout.is_connected(wake): timer.timeout.disconnect(wake)
