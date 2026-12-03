class_name ProvidenceRogueActionLayout
extends Container
## Lays out one Rogue action row, or the matching column headings, from eight
## children in stored order: action, modifier, success result, failure result,
## success message, failure message, success sound, failure sound. An optional
## ninth child labels the wrapped failure line in the empty modifier cell.
## A wide row is one line, success group then failure group. Narrower than
## WIDE_MIN, the failure group wraps under the success group, so message and
## sound names keep room instead of truncating.

const WIDE_MIN := 1600.0
const GAP := 4.0
const ACTION := 160.0
const MODIFIER := 84.0
const RESULT := 104.0
const MESSAGE_SHARE := 1.6
const FLEX_MIN := 300.0

var compact := true
## Shades the row lightly so each action's success and failure lines read as a pair.
var band := false


func _notification(what: int) -> void:
	if what == NOTIFICATION_SORT_CHILDREN: _arrange()
	elif what == NOTIFICATION_DRAW and band: draw_rect(Rect2(Vector2(-4, -2), size + Vector2(8, 4)), Color(1, 1, 1, 0.04))


func _get_minimum_size() -> Vector2:
	var line := _line_height()
	return Vector2(_lead() + RESULT + GAP + FLEX_MIN, line * 2.0 + GAP if compact else line)


func _arrange() -> void:
	var parts := get_children().filter(func(node): return node is Control)
	if parts.size() < 8: return
	var next := size.x < WIDE_MIN
	if next != compact: compact = next; update_minimum_size()
	var line := _line_height()
	fit_child_in_rect(parts[0], Rect2(0, 0, ACTION, line))
	fit_child_in_rect(parts[1], Rect2(ACTION + GAP, 0, MODIFIER, line))
	if parts.size() > 8:
		if (parts[8] as Control).visible != compact: (parts[8] as Control).visible = compact
		fit_child_in_rect(parts[8], Rect2(ACTION + GAP, line + GAP, MODIFIER, line))
	var flex := size.x - _lead() - RESULT - 2.0 * GAP if compact else (size.x - _lead() - 2.0 * RESULT - 5.0 * GAP) / 2.0
	flex = maxf(flex, 0.0)
	var message := flex * MESSAGE_SHARE / (MESSAGE_SHARE + 1.0)
	var x := _lead()
	for side in 2:
		var y := (line + GAP) * side if compact else 0.0
		if compact: x = _lead()
		fit_child_in_rect(parts[2 + side], Rect2(x, y, RESULT, line)); x += RESULT + GAP
		fit_child_in_rect(parts[4 + side], Rect2(x, y, message, line)); x += message + GAP
		fit_child_in_rect(parts[6 + side], Rect2(x, y, flex - message, line)); x += flex - message + GAP


func _lead() -> float: return ACTION + MODIFIER + 2.0 * GAP


func _line_height() -> float:
	var line := 0.0
	for child in get_children():
		if child is Control: line = maxf(line, (child as Control).get_combined_minimum_size().y)
	return line
