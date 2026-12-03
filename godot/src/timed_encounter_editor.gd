class_name ProvidenceTimedEncounterEditor
extends ProvidenceEncounterRecordEditor

## Asks the host to create an Extra Action Point; `adopt_extra_action_point`
## then links it from this draft, which stays open and unapplied.
signal extra_action_point_create_requested
## Revert, or a second + New, dropped the link to an Extra Action Point this
## draft created at `created_revision`; the host deletes it if it is still that
## blank point and unused, then calls `report_reverted_extra_action_point`.
signal extra_action_point_discard_requested(native_id: int, created_revision: int)

var cell_handler: Callable
## {identity, door, revision}: the point this draft created and links.
var _adopted := {}
## {identity, text}: what Revert did with the Extra Action Point it unlinked.
var _revert_note := {}

const FIELDS := {"Day": "day", "Increment": "increment", "Chance": "percent", "ExactX": "requiredX", "ExactY": "requiredY"}


func route_identity() -> String: return "encounters.timed"


func _ready() -> void:
	kind = "timed"
	super._ready()
	for node_name: String in FIELDS:
		var input := find_child(node_name, true, false) as SpinBox
		input.value_changed.connect(func(v): change(FIELDS[node_name], int(v)))
	for field in [%ExtraAP, %RequiredItem, %RequiredQuest, %RequiredLevel, %Rectangle]: bind_reference(field)
	%Position.item_selected.connect(_location_changed)
	%TechnicalDetails.toggled.connect(func(shown): %TechnicalText.visible = shown; %TechnicalDetails.text = ("▾" if shown else "▸") + "  Developer details")
	%PickCell.pressed.connect(_pick_cell)
	%NewExtraAP.pressed.connect(extra_action_point_create_requested.emit)
	%AcceptCell.pressed.connect(func():
		change("requiredX", int(%CellX.value)); change("requiredY", int(%CellY.value))
		updating = true; _present_form(); updating = false; _close_modal(%CellDialog))
	%CancelCell.pressed.connect(func(): _close_modal(%CellDialog))
	%CellCanvas.cell_selected.connect(func(x, y, _tile, _ap): %CellX.set_value_no_signal(x); %CellY.set_value_no_signal(y); %AcceptCell.disabled = false)
	%CellDialog.close_requested.connect(_close_modal.bind(%CellDialog))


func _present_form() -> void:
	if draft.is_empty(): return
	for node_name: String in FIELDS: (find_child(node_name, true, false) as SpinBox).set_value_no_signal(int(draft[FIELDS[node_name]]))
	for field in [%ExtraAP, %RequiredItem, %RequiredQuest, %RequiredLevel, %Rectangle]:
		field.set_value(int(draft[field.field_key]), targets.get(field.field_key, {}))
	%Position.select(["any", "land", "dungeon"].find(str(draft.locationKind)))
	_update_summary()


func _update_summary() -> void:
	if draft.is_empty(): return
	var anywhere := str(draft.locationKind) == "any"
	for field in [%RequiredLevel, %Rectangle]:
		field.get_node("Choose").disabled = anywhere
		field.get_node("Open").disabled = anywhere or field.target.is_empty()
	%ExactX.editable = not anywhere; %ExactY.editable = not anywhere
	for axis: SpinBox in [%ExactX, %ExactY]:
		axis.suffix = "· ignored" if anywhere and axis.value >= 0 else ""
		ProvidenceEncounterChrome.special_value(axis, -1, "Any")
	%Day.suffix = "· dormant" if int(draft.day) < -1 else ""
	ProvidenceEncounterChrome.special_value(%Day, -1, "Dormant")
	%PickCell.disabled = anywhere or int(draft.requiredLevel) < 0
	var place := "any location" if anywhere else "%s %d" % [str(draft.locationKind).capitalize(), int(draft.requiredLevel)]
	var coords: Array[String] = []
	if not anywhere:
		if int(draft.requiredX) >= 0: coords.append("X = %d" % int(draft.requiredX))
		if int(draft.requiredY) >= 0: coords.append("Y = %d" % int(draft.requiredY))
	%EncounterBadge.text = "Dormant" if int(draft.day) < 0 else ("Never fires" if int(draft.percent) <= 0 else "Scheduled")
	%EncounterBadge.visible = true
	%ScheduleSummary.text = ("Dormant" if int(draft.day) < 0 else "At midnight on day %d" % int(draft.day)) + " · %d%% chance · %s" % [int(draft.percent), place]
	if not coords.is_empty(): %ScheduleSummary.text += " · " + ", ".join(coords)
	var gates: Array[String] = []
	if int(draft.requiredItem) > 0: gates.append("item %d required" % int(draft.requiredItem))
	if int(draft.requiredQuest) >= 0: gates.append("quest %d must be set" % int(draft.requiredQuest))
	if not anywhere and int(draft.requiredRandomRect) >= 0: gates.append("inside rectangle %d" % int(draft.requiredRandomRect))
	%Eligibility.text = ("Requires " + ", ".join(gates) + ".") if not gates.is_empty() else "No item or quest requirement."
	# The footer names a missing point; source diagnostics are developer detail.
	var missing: bool = %ExtraAP.missing()
	%ChecksSummary.text = "" if missing else "Open Extra Action Point %d with ↗ to see what it does." % int(draft.door)
	%TechnicalText.text = "\n".join(diagnostics.map(func(item): return str(item.get("message", "")))) if not diagnostics.is_empty() else "No source diagnostics."
	%Eligibility.text += " Runs Extra Action Point %d%s. The day advances before chance and requirements are checked." % [int(draft.door), " (missing)" if missing else ""]
	%LocationHelp.text = "Any location bypasses level, rectangle and coordinates; stored values are retained." if anywhere else "X and Y are checked separately: Any (-1) matches every column or row; 0 is a real coordinate."
	%PreviewScope.text = "To preview, open its Extra Action Point or playtest the scenario."
	_show_runs_hints()


# RUNS shows one hint at a time: the creation note, else how to open and preview
# the point (one merged line in Rebuilt Enhanced); a missing point shows neither.
func _show_runs_hints() -> void:
	var quiet: bool = %ExtraAP.missing() or %NewExtraAPHint.visible
	%ChecksSummary.visible = not quiet and not is_enhanced()
	%PreviewScope.visible = not quiet and not is_enhanced()
	%EnhancedRow.visible = not quiet and is_enhanced()
	var has_steps := str(%ExtraAP.target.get("detail", "")).to_int() > 0
	%EnhancedNote.text = "Open it with ↗ to %s its Scenario Actions steps; to preview, playtest the scenario." % ("edit" if has_steps else "add")


## Links the Extra Action Point the edit producing `created_revision` made;
## Apply keeps the link. Revert, or another + New, drops it and removes that
## point while it is still blank and unused.
func adopt_extra_action_point(native_id: int, created_revision: int) -> void:
	if draft.is_empty(): return
	var replaced := _created_door()
	var replaced_revision := int(_adopted.get("revision", -1))
	_adopted = {"identity": selected_identity(), "door": native_id, "revision": created_revision}
	_revert_note = {}
	change("door", native_id)
	updating = true; _present_form(); updating = false
	if replaced >= 0 and replaced != native_id: extra_action_point_discard_requested.emit(replaced, replaced_revision)


func _update_commands() -> void:
	super()
	%NewExtraAP.disabled = operation_busy or draft.is_empty() or uncertain
	var adopted: bool = not draft.is_empty() and _adopted.get("identity") == selected_identity() and int(draft.door) == int(_adopted.get("door", -2)) and has_unapplied_changes()
	%NewExtraAPHint.text = "Wait for the current operation to finish before creating an Extra Action Point." if operation_busy and not draft.is_empty() else (
		"Created Extra Action Point %d and linked it here. Open it with ↗ to add its steps; Apply keeps the link." % int(draft.door) if adopted else str(_revert_note.get("text", "")) if _revert_note.get("identity") == selected_identity() else "")
	%NewExtraAPHint.visible = not %NewExtraAPHint.text.is_empty()
	if not draft.is_empty(): _show_runs_hints()


func discard_draft() -> void:
	var created := _created_door()
	var revision := int(_adopted.get("revision", -1))
	super.discard_draft()
	if created < 0: return
	_adopted = {}
	extra_action_point_discard_requested.emit(created, revision)


## The Extra Action Point this unapplied draft created and links, else -1.
func _created_door() -> int:
	if draft.is_empty() or _adopted.get("identity") != selected_identity() or int(draft.door) != int(_adopted.get("door", -2)): return -1
	return -1 if int(baseline.door) == int(draft.door) else int(draft.door)


## A note about a reverted point lasts only until the next edit.
func change(key: String, value: Variant) -> void:
	if not updating: _revert_note = {}
	super(key, value)


func report_reverted_extra_action_point(native_id: int, deleted: bool, reason: String) -> void:
	var kept := {"has-steps": " because it now has steps", "has-timeline": " because it now has Enhanced steps", "in-use": " because another record uses it", "edited": " because it changed after it was created"}
	_revert_note = {"identity": selected_identity(), "text": ("Removed Extra Action Point %d; it was still empty." % native_id) if deleted else (
		"Extra Action Point %d stays in Scripts%s." % [native_id, kept.get(reason, "")])}
	_update_commands()


func _clear_form() -> void:
	_adopted = {}
	_revert_note = {}
	%ScheduleSummary.text = "Open a project, then select or create a Timed Encounter."
	%Eligibility.text = ""; %LocationHelp.text = ""; %EncounterStatus.text = ""


func _pick_cell() -> void:
	%CellX.set_value_no_signal(maxi(0, int(draft.requiredX)))
	%CellY.set_value_no_signal(maxi(0, int(draft.requiredY)))
	%CellContext.text = "%s %d · choose an exact map cell" % [str(draft.locationKind).capitalize(), int(draft.requiredLevel)]
	_focus_origin = %PickCell
	%AcceptCell.disabled = true; %CellCanvas.set_document([], [])
	%CellDialog.popup_centered()
	if cell_handler.is_valid(): await cell_handler.call(str(targets.get("requiredLevel", {}).get("identity", "")))


func target_context(field: ProvidenceEncounterReferenceField) -> Dictionary:
	if field.field_key == "requiredLevel": return {"levelType": str(draft.get("locationKind", "land"))}
	if field.field_key == "requiredRandomRect": return {"mapIdentity": str(targets.get("requiredLevel", {}).get("identity", "")), "levelType": str(draft.locationKind)}
	return {}


func copy_groups() -> Array:
	return [["day", "increment", "percent", "door"], ["requiredItem", "requiredQuest"], ["locationKind", "requiredLevel", "requiredRandomRect", "requiredX", "requiredY"]]


func set_cell_map(document: Dictionary) -> void:
	if not %CellDialog.visible: return
	%CellCanvas.set_document(document.map.get("tiles", []), document.get("actionPoints", []))
	var has_art: bool = %CellCanvas.set_render_atlas(document.get("atlas", {}))
	%CellContext.text += " · click a cell or type coordinates" + (" · artwork unavailable" if not has_art else "")
	%AcceptCell.disabled = false


func draft_error() -> Dictionary:
	var problem := super.draft_error()
	if not problem.is_empty() or draft.is_empty(): return problem
	if draft.percent != baseline.percent and not int(draft.percent) in range(101): return {"error": "Chance must be between 0% and 100%.", "control": %Chance}
	if str(draft.locationKind) != "any":
		for axis in [["requiredX", %ExactX], ["requiredY", %ExactY]]:
			if draft[axis[0]] != baseline[axis[0]] and not int(draft[axis[0]]) in range(-1, 90): return {"error": "Each exact map axis must be -1 (Any) or 0–89.", "control": axis[1]}
	return {}


func _location_changed(index: int) -> void:
	change("locationKind", ["any", "land", "dungeon"][index])
	targets.erase("requiredLevel"); targets.erase("requiredRandomRect")
	updating = true; _present_form(); updating = false
	if reference_refresh_handler.is_valid(): await reference_refresh_handler.call()


func _reference_changed(key: String) -> void:
	if key != "requiredLevel": return
	targets.erase("requiredRandomRect")
	updating = true; _present_form(); updating = false
	if reference_refresh_handler.is_valid(): await reference_refresh_handler.call()


func failure_problem(response: Dictionary) -> Dictionary:
	var problem := draft_error()
	if not problem.is_empty(): return problem
	var error := str(response.get("error", "")).to_lower()
	for entry in [["day", %Day], ["chance", %Chance], ["extra action point", %ExtraAP.get_node("Choose")], ["rectangle", %Rectangle.get_node("Choose")], ["level", %RequiredLevel.get_node("Choose")]]:
		if error.contains(entry[0]): return {"control": entry[1]}
	return {}
