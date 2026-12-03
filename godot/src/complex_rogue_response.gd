extends RefCounted


static func render(document: Dictionary, enabled: CheckBox, choice: Button, open: Button, summary: Label) -> void:
	var id := int(document.get("thiefSuccess", -1))
	var preview: Dictionary = document.get("roguePreview") if document.get("roguePreview") is Dictionary else {}
	var stored := id >= 0 and (enabled.button_pressed or not preview.is_empty())
	choice.text = "Rogue Encounter %d" % id if stored else ("Choose Rogue Encounter…" if enabled.button_pressed else "None")
	open.disabled = not enabled.button_pressed or id < 0 or preview.is_empty()
	open.tooltip_text = "Turn on Offer a Rogue action to open its Rogue Encounter." if not enabled.button_pressed else ("Choose an existing Rogue Encounter first." if open.disabled else "Open Rogue Encounter %d" % id)
	summary.remove_theme_color_override("font_color")
	if not enabled.button_pressed:
		summary.text = "Off · turn on Offer a Rogue action to choose or open a Rogue Encounter"
		summary.add_theme_color_override("font_color", ProvidenceEncounterChrome.MUTED)
	elif preview.is_empty(): summary.text = "Rogue Encounter %d is unavailable; choose a target." % id
	else:
		summary.text = str(preview.get("summary", offered_text(int(preview.get("enabledActions", 0)), preview.get("returnedResults", []))))


## "3 actions offered · returns Results 1, 4", or "· no results set" when no
## action leads back to a result of the calling encounter.
static func offered_text(actions: int, returned: Array) -> String:
	var results: Array[String] = []
	for result in returned: results.append(str(int(result)))
	var routes := "no results set" if results.is_empty() else "returns Result%s %s" % ["" if results.size() == 1 else "s", ", ".join(results)]
	return "%d action%s offered · %s" % [actions, "" if actions == 1 else "s", routes]
