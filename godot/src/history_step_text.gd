extends RefCounted
## Wording for the next shared history step. Steps come from the native
## session, described for this editor: `label`, `origin` and `own`.


static func origin_phrase(step: Dictionary) -> String:
	match str(step.get("origin", "")):
		"other-client": return "made by another client"
		"earlier-session": return "made in an earlier session"
	return "made by this client"


## Tooltip and menu hint, such as "Undo Apply Action Point 2". A step this
## editor did not make also says where it came from.
static func hint(direction: String, step: Variant, fallback: String) -> String:
	if not step is Dictionary or str(step.get("label", "")).is_empty(): return fallback
	var text := "%s %s" % [direction.capitalize(), step.label]
	if not bool(step.get("own", false)): text += " (%s)" % origin_phrase(step)
	return text


static func question(direction: String, step: Dictionary) -> String:
	return "%s '%s' %s?" % [direction.capitalize(), str(step.get("label", "this change")), origin_phrase(step)]


static func applied(direction: String, step: Variant, revision: int) -> String:
	if step is Dictionary and not str(step.get("label", "")).is_empty():
		return "%s: %s" % ["Undid" if direction == "undo" else "Redid", step.label]
	return "%s applied · revision %d" % [direction.capitalize(), revision]


static func confirmation_step(response: Dictionary) -> Dictionary:
	var detail: Variant = response.get("errorDetail")
	if detail is Dictionary and detail.get("code") == "history-confirmation-required" and detail.get("step") is Dictionary:
		return detail.step
	return {}
