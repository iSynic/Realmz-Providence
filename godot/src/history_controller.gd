extends RefCounted

signal projection_applied(projection: Dictionary)

const Operation = preload("res://src/editor_operation.gd")
const StepText = preload("res://src/history_step_text.gd")
var operations: Operation
var refresh_visible: Callable
var requires_reopen := false


## A step another client or an earlier session made is refused until the
## caller asks and retries with `confirm_other_client`.
func execute(bridge, revision: int, direction: String, confirm_other_client := false) -> Dictionary:
	if requires_reopen:
		return {"ok": false, "outcomeUnknown": true, "error": "Reopen the project before retrying."}
	var label := "Undo" if direction == "undo" else "Redo"
	if not operations.begin(bridge, label):
		return {"ok": false, "busy": true, "error": "Wait for the current operation to finish."}
	var params := {"expectedRevision": revision}
	if confirm_other_client: params["confirmOtherClient"] = true
	var response: Dictionary = await operations.request("history." + direction, params)
	if response.get("ok", false):
		projection_applied.emit(response.result)
		var refreshed: Dictionary = await refresh_visible.call(response.result)
		if not refreshed.get("ok", false):
			response["viewRefreshError"] = refreshed.get("error", "The visible document could not refresh.")
			requires_reopen = bool(refreshed.get("outcomeUnknown", false))
			if requires_reopen: response["outcomeUnknown"] = true
	else:
		requires_reopen = bool(response.get("outcomeUnknown", false))
	# A confirmation request is a question for the author, not a failure.
	operations.finish(response, false, StepText.confirmation_step(response).is_empty())
	return response


func reset() -> void:
	requires_reopen = false
	if operations != null: operations.reset_session()
