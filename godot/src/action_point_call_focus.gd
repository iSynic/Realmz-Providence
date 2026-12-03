extends RefCounted

# Map actions ask the Action Points view to focus + Call Action on one Action Point:
# "Create Action Point here…" names a map cell, "Attach a Scenario Action…" an existing
# Action Point identity. Focus moves only when that exact Action Point is presented.
# A cell request also needs a Create for that cell first. Any other document, a Create
# for another cell, a failed Create or open, or a new request cancels it, so re-presenting
# some other owner never steals focus. The view reports each Create before it is handled,
# so a synchronous rejection always finds it pending; each Create finishes once.

var _cell := {}
var _identity := ""
var _pending := 0


func arm_cell(map_identity: String, x: int, y: int, focus_call_step: bool) -> void:
	disarm()
	if focus_call_step: _cell = {"map": map_identity, "x": x, "y": y}


func arm_identity(identity: String) -> void:
	disarm()
	_identity = identity


func disarm() -> void:
	_cell = {}; _identity = ""; _pending = 0


func requested_cell() -> Dictionary: return _cell.duplicate()
func requested_identity() -> String: return _identity


func create_started(map_identity: String, x: int, y: int) -> void:
	if not _cell.is_empty() and _cell == {"map": map_identity, "x": x, "y": y}: _pending += 1
	else: disarm()


# Called whenever the view shows a document: any other document cancels the request. While
# a requested Create is pending, the record refresh may re-present the previous Action Point,
# so documents wait for its outcome.
func document_changed(map_identity: String, document: Dictionary) -> void:
	if _pending > 0: return
	if (not _identity.is_empty() or not _cell.is_empty()) and not _matches(map_identity, document): disarm()


# A requested Create that succeeded focuses the Action Point it reports. A rejected repeat
# leaves an earlier pending Create waiting; the last rejection cancels.
func create_finished(created_identity: String) -> void:
	if _pending == 0: return
	_pending -= 1
	if not created_identity.is_empty(): arm_identity(created_identity)
	elif _pending == 0: disarm()


# Called after the view presents an owner's timeline.
func presented(map_identity: String, document: Dictionary, timeline: ProvidenceEnhancedTimelinePanel) -> bool:
	if (_identity.is_empty() and _pending == 0) or not _matches(map_identity, document): return false
	disarm()
	return await timeline.focus_add_call_step(timeline.presented_serial - 1)


func _matches(map_identity: String, document: Dictionary) -> bool:
	if not _identity.is_empty(): return str(document.get("identity", "")) == _identity
	var coordinate: Variant = document.get("coordinate", {})
	if not coordinate is Dictionary or (coordinate as Dictionary).is_empty(): return false
	return _cell == {"map": map_identity, "x": int(coordinate.x), "y": int(coordinate.y)}
