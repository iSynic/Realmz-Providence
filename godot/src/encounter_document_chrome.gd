class_name ProvidenceEncounterChrome
extends RefCounted
## Chrome shared by the Simple and Complex Encounter workbenches, which own the
## nodes it presents. The footer shows draft state and the first issue on the
## left, Revert and the primary Apply on the right: Apply needs an open, changed
## and valid draft; Revert needs a changed one. The sidebar always states its
## count, and with no records at all only the document's empty state remains.

const DIRTY := Color("e7b964")
const CLEAN := Color("9eb6ce")
const PROBLEM := Color("f09a82")
const MUTED := Color("8d98a6")
## A stored reference the project lacks: a warning, quieter than a blocking problem.
const MISSING := Color("c48b80")


## A `warning`, such as a test naming a missing spell, is shown and reachable
## with Go to first when there is no problem, but it never blocks Apply. With
## `reopen` the problem is a refusal only a fresh read resolves: it wraps instead
## of ellipsizing, and Reopen takes Go to first's place.
static func present(view: Node, open: bool, dirty: bool, problem: String, busy := false, warning := "", reopen := false) -> void:
	var state := view.get_node("%DraftState") as Label
	state.text = "Select or create an encounter." if not open else ("Applying…" if busy else "● Unapplied changes" if dirty else "No unapplied changes")
	state.add_theme_color_override("font_color", DIRTY if dirty else CLEAN)
	var issue := view.get_node("%EncounterDraftValidation") as Label
	issue.text = problem if not problem.is_empty() else warning
	issue.add_theme_color_override("font_color", PROBLEM if not problem.is_empty() else DIRTY)
	issue.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if reopen else TextServer.AUTOWRAP_OFF
	issue.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING if reopen else TextServer.OVERRUN_TRIM_ELLIPSIS
	(view.get_node("%GoToIssue") as Button).visible = open and not issue.text.is_empty() and not reopen
	var reopen_button := view.get_node_or_null("%ReopenEncounter") as Button
	if reopen_button != null: reopen_button.visible = open and reopen
	(view.get_node("%RevertEncounter") as Button).disabled = busy or not open or not dirty
	(view.get_node("%ApplyEncounter") as Button).disabled = busy or not open or not dirty or not problem.is_empty()
	(view.get_node("%DuplicateEncounter") as Button).disabled = busy or not open
	var compile := view.get_node_or_null("%CompileEncounterSlice") as Button
	if compile != null: compile.disabled = busy or not bool(compile.get_meta(&"available", true))


## The footer of a Simple or Complex encounter: a stale-steps refusal from
## `results` replaces every other problem and warning until Reopen.
static func present_with_results(view: Node, open: bool, dirty: bool, draft_problem: String, results: ProvidenceEncounterEnhancedResults, warning: String) -> void:
	var stale := results.stale
	present(view, open, dirty, results.commit_problem if stale else draft_problem, results.applying, "" if stale else warning, stale)


## Every encounter footer's issue line: "1 issue · <first>", "3 issues · first: <first>".
static func issue_count_text(count: int, first: String) -> String:
	return "1 issue · " + first if count == 1 else "%d issues · first: %s" % [count, first]


## Gives a response field a visible border; mark_invalid restores it.
static func bordered(control: Control) -> void:
	var box := StyleBoxFlat.new()
	box.bg_color = Color("0a1219"); box.border_color = Color("4d6378")
	box.set_border_width_all(1); box.set_corner_radius_all(4); box.set_content_margin_all(6)
	control.set_meta(&"field_style", box)
	control.add_theme_stylebox_override("normal", box)
	# The shared theme fills TextEdit with an opaque background colour drawn over the box.
	if control is TextEdit: control.add_theme_color_override("background_color", Color(0, 0, 0, 0))


## Marks `control` as the field holding the draft's problem, or clears every mark.
static func mark_invalid(control: Control, invalid: bool) -> void:
	if control == null: return
	if not invalid:
		if control.has_meta(&"field_style"): control.add_theme_stylebox_override("normal", control.get_meta(&"field_style"))
		else: control.remove_theme_stylebox_override("normal")
		return
	var box := StyleBoxFlat.new()
	box.bg_color = Color("1a1418"); box.border_color = PROBLEM
	box.set_border_width_all(1); box.set_corner_radius_all(4); box.set_content_margin_all(6)
	control.add_theme_stylebox_override("normal", box)


static func present_list(view: Node, total: int, shown: int) -> void:
	var count := view.get_node("%CollectionCount") as Label
	count.text = ("%d encounter%s" % [total, "" if total == 1 else "s"]) if shown == total else "%d of %d match" % [shown, total]
	(view.get_node("%EncounterSearch") as Control).visible = total > 0
	(view.get_node("%EncounterCollection") as Control).visible = total > 0


static func prompt_label(native_id: int, preview: String) -> String:
	if not preview.strip_edges().is_empty(): return "%d · %s" % [native_id, preview]
	return "No prompt chosen · use Find… to pick a message" if native_id == 0 else "%d · (empty message)" % native_id


static func text_or_empty(value: Variant) -> String: return "" if value == null else str(value)


## Text as the author sees it: imported labels are padded to their field width
## with trailing spaces or NULs, which must neither count nor show.
static func visible_text(value: String) -> String:
	var end := value.length()
	while end > 0 and (value.unicode_at(end - 1) == 32 or value.unicode_at(end - 1) == 0): end -= 1
	return value.substr(0, end)


## The stored text for a field showing `shown`: the exact stored text while the
## author has not changed what is visible, otherwise the edited text.
static func stored_text(stored: String, shown: String) -> String:
	return stored if shown == visible_text(stored) else shown


## Shows `text` instead of the number while `spin` holds `special`, a value
## Classic gives a meaning (Any, No limit). Typing a number still works.
static func special_value(spin: SpinBox, special: float, text: String) -> void:
	if not spin.has_meta(&"special_text"):
		spin.value_changed.connect(func(_v): _show_special.call_deferred(spin))
		spin.get_line_edit().focus_exited.connect(func(): _show_special.call_deferred(spin))
	spin.set_meta(&"special_value", special); spin.set_meta(&"special_text", text)
	_show_special.call_deferred(spin)


static func _show_special(spin: SpinBox) -> void:
	if not is_instance_valid(spin) or spin.get_line_edit().has_focus(): return
	if is_equal_approx(spin.value, float(spin.get_meta(&"special_value"))):
		spin.get_line_edit().text = spin.prefix + str(spin.get_meta(&"special_text"))
