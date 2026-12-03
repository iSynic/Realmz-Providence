extends ProvidenceScenarioSectionEditor

var _unlocked := false
var _replacement_reviewed := false
var _repair_preview: Dictionary = {}
var _confirmation_context: Dictionary = {}
var _confirmation_kind := ""
var _generating := false
var _result_generation := 0
var _startup_source: Dictionary = {}
var _source_picker: Window


func _ready() -> void:
	_source_picker = $StartupSourcePicker
	find_child("ChooseOriginalSource", true, false).pressed.connect(func(): _source_picker.begin(self, find_child("ChooseOriginalSource", true, false)))
	find_child("UnlockEditing", true, false).pressed.connect(_change_lock)
	find_child("GenerateCodes", true, false).pressed.connect(_generate)
	for name in ["RegistrationName", "SerialNumber"]:
		text_field(name).text_changed.connect(func(_text: String): _invalidate_results())
	find_child("SecurityReview", true, false).confirmed.connect(_confirm_review)
	visibility_changed.connect(func(): if not is_visible_in_tree(): _invalidate_results(); _source_picker.cancel())
	super._ready()


func editing_nodes() -> Array:
	return [text_field("CodeSegment1"), text_field("CodeSegment2")]


func extra_draft_token() -> Dictionary:
	return {"repair": _repair_preview.duplicate(true), "startupSource": _startup_source.duplicate(true)}


func draft_params() -> Dictionary:
	if applied.get("sourceSelectionRequired", false) and _startup_source.is_empty(): return {"localError": "Choose the original startup file before editing Security."}
	if not applied.get("decodingAvailable", false) and not _replacement_reviewed:
		return {"localError": "Review explicit replacement of the preserved code segments first."}
	if applied.get("backupNeedsRepair", false) and _repair_preview.is_empty():
		return {"localError": "Review the incomplete backup allocation before Apply."}
	var params := {"segment1": text_field("CodeSegment1").text, "segment2": text_field("CodeSegment2").text}
	if not _repair_preview.is_empty(): params["repairPreview"] = _repair_preview.duplicate(true)
	if not _startup_source.is_empty(): params["startupSource"] = _startup_source.duplicate(true)
	return params


func text_limits() -> Dictionary:
	return {"CodeSegment1": 20, "CodeSegment2": 20}


# Segments must be plain characters; that stricter check below replaces the general Classic one.
func classic_text_fields() -> Array: return []


func extra_field_problems() -> Array:
	var problems: Array = []
	for name in ["CodeSegment1", "CodeSegment2"]:
		var value := text_field(name).text
		if value.to_ascii_buffer().size() != value.to_utf8_buffer().size():
			problems.append({"field": name, "message": "%s can use only plain letters, numbers and punctuation." % field_caption(name)})
	return problems


func render_projection(result: Dictionary) -> void:
	_startup_source.clear()
	_source_picker.cancel()
	_unlocked = false
	_replacement_reviewed = bool(result.get("decodingAvailable", false))
	_repair_preview.clear()
	for index in [1, 2]: text_field("CodeSegment%d" % index).text = str(result.get("segment%d" % index, ""))
	find_child("SecurityReason", true, false).text = str(result.get("reason", "") if result.get("reason") != null else "Locked so the saved codes are not changed by accident. Unlock Editing to change both segments as one edit.")
	var slot: Variant = result.get("scenarioSlot")
	find_child("GeneratorContext", true, false).text = "Runtime title: %s · %s · levels %s / %s" % [str(result.get("runtimeTitle", "")), "custom" if slot == null else "slot %s" % slot, result.get("recommendedLevel", 0), result.get("maximumLevel", 0)]
	find_child("SourceEvidence", true, false).text = "Backup: %s\nOriginal imported bytes are retained. Applying segments changes startup bytes 20–59; registration generation never saves player identity." % str(result.get("backupSource", "not present"))
	_invalidate_results()
	_update_counts()


func clear_extra_state() -> void:
	_startup_source.clear()
	_source_picker.cancel()
	_unlocked = false
	_replacement_reviewed = false
	_repair_preview.clear()
	_confirmation_context.clear()
	_result_generation += 1
	_generating = false
	for name in ["RegistrationName", "SerialNumber"]: text_field(name).text = ""
	for name in ["GeneratorContext", "SecurityReason", "SourceEvidence", "ReviewEvidence"]: find_child(name, true, false).text = ""
	find_child("SecurityReview", true, false).hide()
	_invalidate_results()
	_update_counts()


func set_extra_interaction(enabled: bool) -> void:
	for field: LineEdit in editing_nodes():
		field.editable = enabled and _unlocked
		field.placeholder_text = "" if field.editable else "Not set"
		_style_lock(field)
	# Character counts only help while the segments can be edited.
	for index in [1, 2]: find_child("Segment%dCount" % index, true, false).visible = enabled and _unlocked
	for name in ["RegistrationName", "SerialNumber"]: text_field(name).editable = enabled
	find_child("UnlockEditing", true, false).disabled = not enabled
	find_child("ChooseOriginalSource", true, false).visible = applied.get("sourceSelectionRequired", false)
	find_child("ChooseOriginalSource", true, false).disabled = not enabled
	if applied.get("sourceSelectionRequired", false) and _startup_source.is_empty(): find_child("UnlockEditing", true, false).disabled = true
	find_child("UnlockEditing", true, false).text = "Lock Editing" if _unlocked else "Repair backup…" if applied.get("backupNeedsRepair", false) and _repair_preview.is_empty() else "Enter replacements…" if not _replacement_reviewed else "Unlock Editing"
	_refresh_generate(enabled)


# A locked segment reads as text, not as an empty box waiting for input.
func _style_lock(field: LineEdit) -> void:
	field.remove_theme_stylebox_override("read_only")
	if field.editable: return
	var box := field.get_theme_stylebox("read_only").duplicate() as StyleBoxFlat
	if box == null: return
	box.draw_center = false
	box.set_border_width_all(0)
	box.border_width_bottom = 1
	field.add_theme_stylebox_override("read_only", box)


func draft_changed() -> void:
	_invalidate_results()
	_update_counts()
	super.draft_changed()


func _update_counts() -> void:
	for index in [1, 2]:
		var value := text_field("CodeSegment%d" % index).text
		find_child("Segment%dCount" % index, true, false).text = "%d / 20 characters" % value.length()


func _change_lock() -> void:
	if not can_edit(): return
	if _unlocked:
		_unlocked = false
		set_extra_interaction(true)
		return
	_confirmation_context = {"revision": applied_revision(), "token": draft_token()}
	if applied.get("backupNeedsRepair", false) and _repair_preview.is_empty():
		var response := await controller.query("scenario-security.repair-preview", {"expectedRevision": applied_revision()})
		if not _review_is_current(): return
		if not response.get("ok", false): status(str(response.get("error", "Backup preview unavailable."))); return
		_confirmation_context["receipt"] = response.result
		_confirmation_kind = "repair"
		find_child("ReviewEvidence", true, false).text = "Backup repair: Data CS %d → %d bytes. %s Apply replaces startup bytes 20–59." % [response.result.beforeBytes, response.result.afterBytes, response.result.description]
		_review("Repair security backup", "The saved backup copy of the security codes is incomplete. Continuing lets you edit both segments; Apply then saves them and rebuilds the backup.\nNothing changes until you Apply. Technical details are under Show developer details.")
	elif not _replacement_reviewed:
		_confirmation_kind = "replacement"
		find_child("ReviewEvidence", true, false).text = "Replacement: Apply replaces startup bytes 20–59. Existing Data CS bytes remain unchanged; an absent backup is created as a 316-byte zero record. The original source remains retained."
		_review("Replace security segments", "The saved code segments can't be read reliably, so they can't be shown. Continue to type both segments again.\nApply saves them; the imported original stays in the project. Technical details are under Show developer details.")
	else:
		_unlocked = true
		set_extra_interaction(true)
		text_field("CodeSegment1").grab_focus()


func _review(title: String, message: String) -> void:
	var dialog := find_child("SecurityReview", true, false) as ConfirmationDialog
	dialog.title = title
	dialog.dialog_text = message
	dialog.popup_centered(Vector2i(700, 260))


func _review_is_current() -> bool:
	return can_edit() and _confirmation_context.get("revision") == applied_revision() and _confirmation_context.get("token") == draft_token()


func _confirm_review() -> void:
	if not _review_is_current(): return
	if _confirmation_kind == "repair": _repair_preview = _confirmation_context.receipt.duplicate(true)
	_replacement_reviewed = true
	_unlocked = true
	set_extra_interaction(true)
	text_field("CodeSegment1").grab_focus()
	draft_changed()


func _generator_token() -> Dictionary:
	return {"draft": draft_token(), "name": text_field("RegistrationName").text, "serial": text_field("SerialNumber").text, "revision": applied_revision()}


func _invalidate_results() -> void:
	_result_generation += 1
	find_child("RegistrationResults", true, false).clear_results(_generator_prompt())
	_refresh_generate(can_edit())


# Explains what the generator still needs; the core remains the authority for the codes themselves.
func _generator_prompt() -> String:
	var name := text_field("RegistrationName").text
	var serial := text_field("SerialNumber").text.strip_edges()
	if not _replacement_reviewed and not applied.is_empty(): return "The saved code segments could not be read. Choose Enter replacements… before generating codes."
	if name.is_empty() and serial.is_empty(): return "Enter a player name and serial, then Generate codes."
	if name.is_empty() or serial.is_empty(): return "Enter both a player name and a serial, then Generate codes."
	if not _generator_inputs_valid(): return "Generate codes needs a name of up to 26 plain characters and the serial exactly as the player's Realmz shows it."
	return "Generate codes to calculate the registration codes for this player."


func _generator_inputs_valid() -> bool:
	var name := text_field("RegistrationName").text
	var serial := text_field("SerialNumber").text.strip_edges()
	if name.is_empty() or name.length() > 26 or name.to_ascii_buffer().size() != name.to_utf8_buffer().size(): return false
	if not serial.is_valid_int(): return false
	var value := serial.to_int()
	return value >= -2147483648 and value <= 2147483647 and str(value) == serial.trim_prefix("+")


func _refresh_generate(enabled: bool) -> void:
	var generate := find_child("GenerateCodes", true, false) as Button
	generate.disabled = not enabled or _generating or not _replacement_reviewed or not _generator_inputs_valid()
	generate.tooltip_text = _generator_prompt() if generate.disabled else ""


func _generate() -> void:
	if not can_edit() or _generating or not _replacement_reviewed: return
	var token := _generator_token()
	var generation := _result_generation
	_generating = true
	_refresh_generate(true)
	var response := await controller.query("scenario-registration.generate", {"expectedRevision": applied_revision(), "segment1": text_field("CodeSegment1").text, "segment2": text_field("CodeSegment2").text, "registrationName": text_field("RegistrationName").text, "serialNumber": text_field("SerialNumber").text})
	_generating = false
	_refresh_generate(can_edit())
	if generation != _result_generation or token != _generator_token(): return
	if response.get("ok", false): find_child("RegistrationResults", true, false).set_results(response.result.variants)
	else: find_child("RegistrationResults", true, false).clear_results(str(response.get("error", "Generation unavailable.")))


func restore_extra_draft(token: Dictionary) -> void:
	_startup_source = token.get("startupSource", {}).duplicate(true)
	_repair_preview = token.get("repair", {}).duplicate(true)
	_unlocked = true
	_replacement_reviewed = true
	_update_counts()
	set_extra_interaction(can_edit())


func accept_original_source(source: Dictionary, preview: Dictionary) -> void:
	if not can_edit() or source == _startup_source: return
	var preserve_codes := not _startup_source.is_empty()
	_startup_source = source.duplicate(true)
	_replacement_reviewed = preview.get("decodingAvailable", false)
	if not preserve_codes:
		for index in [1, 2]: text_field("CodeSegment%d" % index).text = str(preview.get("segment%d" % index, ""))
	find_child("SecurityReason", true, false).text = "Original file: %s · %s" % [source.nativePath, preview.get("reason") if preview.get("reason") != null else "Segments decoded; unlock to edit."]
	if preserve_codes: find_child("SecurityReason", true, false).text += " Existing draft codes kept."
	draft_changed(); set_extra_interaction(true)
