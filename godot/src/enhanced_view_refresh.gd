extends RefCounted
## Keeps a script view's Rebuilt Enhanced timeline and, for encounters, its
## result tab counts in step with the project. A view reloads only when its
## owner, the project revision or the authoring target changes, so typing in a
## record never rereads timelines, and unapplied steps are never replaced.
## Encounter hosts also get Copy From's source preview here.

var _bridge: RefCounted
var _operations: ProvidenceEditorOperation
var _timelines: RefCounted
var _read_context: Callable
var _authoring_target: Callable
## View instance id -> the "owner@revision@target" it last showed.
var _shown: Dictionary = {}


func initialize(operations: ProvidenceEditorOperation, timelines: RefCounted, read_context: Callable, authoring_target: Callable) -> void:
	_authoring_target = authoring_target
	_operations = operations
	_timelines = timelines
	_read_context = read_context


func attach_session(bridge: RefCounted) -> void:
	_bridge = bridge
	_shown.clear()


func bind_encounter(view: Control) -> void:
	var results: Control = view.enhanced_results()
	results.copy_reader = _read_copy_source


## `force` rereads even an unchanged owner, as after a tab click or a Revert.
func refresh(view: Control, owner_id: String, force := false) -> void:
	if view.has_method("timeline_dirty") and view.timeline_dirty(): return
	var target := str(_authoring_target.call())
	var key := "%s@%d@%s" % [owner_id, int(_read_context.call().revision), target]
	var id := view.get_instance_id()
	if not force and _shown.get(id, "") == key: return
	# Remembered only once read, so a refused or interrupted read is retried.
	_shown.erase(id)
	await _timelines.refresh_timeline(view, owner_id)
	if not _still_current(view, key): return
	if not view.has_method("enhanced_results") or target != "rebuilt-enhanced" or owner_id.is_empty():
		_shown[id] = key
		return
	var encounter := owner_id.get_slice(":result:", 0)
	var counts := await _read_counts(encounter)
	if not _still_current(view, key): return
	var results: Control = view.enhanced_results()
	if counts.is_empty() or results.encounter_identity() != encounter or view.timeline_dirty(): return
	results.set_step_counts(counts)
	_shown[id] = key


## The project, revision and target `key` names are still the view's.
func _still_current(view: Control, key: String) -> bool:
	if _bridge == null or not is_instance_valid(view): return false
	return key.get_slice("@", 1) == str(int(_read_context.call().revision)) and key.get_slice("@", 2) == str(_authoring_target.call())


func forget(view: Control) -> void:
	_shown.erase(view.get_instance_id())


## Each result's step count, -1 for a result without a timeline; empty when the
## project is gone or refused the read, so callers show no count.
func _read_counts(encounter: String) -> Array:
	if not await _idle(): return []
	var response: Dictionary = _bridge.request("enhanced-timeline.counts", {"encounter": encounter})
	if not bool(response.get("ok", false)): return []
	var counts: Array = []
	for value in (response.result as Dictionary).get("counts", []) as Array:
		counts.append(-1 if value == null else int(value))
	return counts


## Copy From's preview of `source`: the selected result's timeline and every count.
func _read_copy_source(source: String, result: int) -> Dictionary:
	var counts := await _read_counts(source)
	if counts.is_empty(): return {}
	var opened: Dictionary = _bridge.request("enhanced-timeline.open", {"ownerId": "%s:result:%d" % [source, result]})
	if not bool(opened.get("ok", false)): return {}
	return {"counts": counts, "timeline": (opened.result as Dictionary).get("timeline")}


## Waits out any operation so a direct read never races a write; false once
## the project is gone.
func _idle() -> bool:
	while _bridge != null and (_operations.busy or _bridge.operation_busy()):
		if _operations.busy: await _operations.wait_until_idle()
		else: await _operations.get_tree().process_frame
	return _bridge != null
