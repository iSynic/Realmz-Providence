extends Window

signal accepted
signal canceled

var _origin: WeakRef
var _can_apply := false


func _ready() -> void:
	%AcceptPlacement.pressed.connect(accepted.emit)
	%CancelPlacement.pressed.connect(cancel)
	close_requested.connect(cancel)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not %CancelPlacement.disabled:
		cancel()
		get_viewport().set_input_as_handled()


func open_review(result: Dictionary, origin: Control) -> void:
	_origin = weakref(origin)
	var placement: Dictionary = result.placement
	var target: Dictionary = placement.target if placement.target is Dictionary else {}
	%PlacementHeading.text = "Clear this layout cell" if target.is_empty() else "Place %s" % occupant_label(target)
	%PlacementDestination.text = "World layout · Row %d · Column %d" % [int(placement.row) + 1, int(placement.column) + 1]
	var replaced: Dictionary = placement.replaced if placement.replaced is Dictionary else {}
	# Only a replacement needs a caution; placing into a blank cell reads as plain fact.
	%Replacement.visible = not replaced.is_empty()
	%Replacement.text = "" if replaced.is_empty() else "Replaces %s%s." % [occupant_label(replaced), " (missing map)" if replaced.missing else ""]
	%ChangedLocations.clear()
	for change: Dictionary in placement.changes:
		var destination := int(change.row) == int(placement.row) and int(change.column) == int(placement.column)
		%ChangedLocations.add_item("Row %d · Column %d · %s" % [int(change.row) + 1, int(change.column) + 1,
			("Clear selected cell" if target.is_empty() else "Place selected map") if destination else "Clear previous placement"])
	# Short lists size to their rows; longer ones scroll after eight.
	# A single change is already the destination line; only moves list their cells.
	%ChangedLocations.visible = placement.changes.size() > 1
	%ChangedLocations.auto_height = placement.changes.size() <= 8
	%ChangedLocations.custom_minimum_size.y = 0.0 if placement.changes.size() <= 8 else 8 * 26.0
	%PlacementSummary.text = _summary(target, replaced, placement.changes.size())
	_can_apply = bool(result.get("canApply", false))
	if not _can_apply: %PlacementSummary.text = "This cell already matches. No changes are needed."
	%PlacementStatus.text = ""
	%PlacementStatus.hide()
	set_loading(false)
	popup_centered(Vector2i(720, 200))
	_fit_height.call_deferred()
	%CancelPlacement.grab_focus()


static func occupant_label(occupant: Dictionary) -> String:
	return str(occupant.name) if occupant.get("nativeIndex") == null else "Land %d · %s" % [int(occupant.nativeIndex), occupant.name]


static func _summary(target: Dictionary, replaced: Dictionary, changes: int) -> String:
	var moved := " and clears its previous cell" if changes > 1 else ""
	if target.is_empty(): return "Clears 1 cell."
	var land := "Land %d" % int(target.nativeIndex) if target.get("nativeIndex") != null else str(target.name)
	return "Places %s in 1 %scell%s." % [land, "blank " if replaced.is_empty() else "", moved]


# Wrapped labels only know their height once laid out at the window width, so the
# review shrinks to its content after the first layout: 16 px margins around the body.
func _fit_height() -> void:
	if not visible: return
	var height := int($Margin/Body.get_combined_minimum_size().y) + 32
	position.y += (size.y - height) / 2
	size.y = height


func set_loading(value: bool) -> void:
	%AcceptPlacement.disabled = value or not _can_apply
	%CancelPlacement.disabled = value


func show_failure(message: String, recovery: bool) -> void:
	%PlacementStatus.text = message
	%PlacementStatus.show()
	%AcceptPlacement.disabled = recovery or not _can_apply
	%CancelPlacement.disabled = false


func cancel() -> void:
	hide()
	canceled.emit()
	restore_focus()


func complete() -> void:
	hide()
	restore_focus()


func restore_focus() -> void:
	if _origin == null: return
	var control: Control = _origin.get_ref()
	if control != null and control.is_inside_tree() and control.is_visible_in_tree(): control.grab_focus()
