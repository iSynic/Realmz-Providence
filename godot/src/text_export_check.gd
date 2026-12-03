extends VBoxContainer

var _operations: ProvidenceEditorOperation
var _read_bridge: Callable
var _navigation
var _accept: Callable
var _applied: Callable
var _rows: Array = []
var _selected: Dictionary = {}
var _generation := 0
var _offset := 0
var _matched := 0
var _reading := false
var _enhanced := false
const FAMILY_CHIPS := ["AllFamilies", "StringsFamily", "OptionLabelsFamily", "ScrollingFamily"]
# Author-facing names for the adapter's export states.
const STATE_NAMES := {"clean": "Ready", "replacement-risk": "Can't show", "blocked": "Too long"}

func configure_navigation(navigation, accept: Callable, applied: Callable) -> Control:
	_navigation = navigation
	%TextRepair.configure_link_actions(navigation.open_script_source if navigation != null and navigation.has_method("open_script_source") else Callable(),Callable())
	_accept = accept
	_applied = applied
	return self

func configure_operations(operations: ProvidenceEditorOperation, read_bridge: Callable) -> void:
	_operations = operations
	_read_bridge = read_bridge
	%TextRepair.configure_operations(operations)

func _ready() -> void:
	%IssueSearch.text_changed.connect(func(_text): _changed())
	%IssueFamily.item_selected.connect(func(_index): _changed())
	%IncludeClean.toggled.connect(func(_pressed): _changed())
	%Refresh.pressed.connect(refresh_workbench)
	%FilterTimer.timeout.connect(refresh_workbench)
	%Previous.pressed.connect(func(): _offset = maxi(0,_offset-64); refresh_workbench())
	%Next.pressed.connect(func(): _offset += 64; refresh_workbench())
	%ExportIssueTable.item_selected.connect(_select_row)
	%ExportIssueTable.item_activated.connect(func(index): _select_row(index); open_owner())
	%OpenOwner.pressed.connect(open_owner)
	%IssueIndex.value_changed.connect(func(_value): _show_details())
	%ProblemList.item_selected.connect(func(index): %IssueIndex.value = index + 1)
	%ShowClean.pressed.connect(func(): %IncludeClean.button_pressed = true)
	%CheckAgainEmpty.pressed.connect(refresh_workbench)
	%OpenStringEditor.pressed.connect(_open_route.bind("text.messages"))
	%OpenScenarioActions.pressed.connect(_open_route.bind("scripts.scenario-actions"))
	for index in FAMILY_CHIPS.size():
		find_child(FAMILY_CHIPS[index], true, false).pressed.connect(func(): %IssueFamily.select(index); _render_family_chips({}); _changed())
	var cap: Control = %DetailSpacer.get_parent()
	cap.resized.connect(func(): preload("res://src/width_cap.gd").fit(%DetailSpacer, cap.size.x, 1100.0))
	%TextRepair.applied.connect(func(projection, _identity): _accept.call(projection); _applied.call(projection); refresh_workbench())
	_clear("Check this scenario's text for anything Classic can't store.")

func route_identity() -> String: return "text.spell-check"
func owns_apply_action() -> bool: return true
func workbench_title() -> String: return "Export Check"
func apply_label() -> String: return "Refresh"
func command_state(command: String) -> String: return "working" if command in ["text.export-check","message.open","option-label.open","text-resource.open"] else "visible-disabled"
func has_unapplied_changes() -> bool: return %TextRepair.has_unapplied_changes()
func discard_draft() -> void: %TextRepair.discard_draft()

func teardown_session() -> void:
	_generation += 1
	%FilterTimer.stop()
	%TextRepair.discard_draft()
	_clear("Open a scenario to check its text.")
	%Refresh.text = "Check"
	%CheckAgainEmpty.text = "Check"

func _changed() -> void:
	_generation += 1
	_offset = 0
	_clear("Checking updated filters…")
	%FilterTimer.start()

func refresh_workbench(borrowed: ProvidenceEditorOperation = null) -> Dictionary:
	if not _read_bridge.is_valid(): return {"ok":false,"error":"Open a scenario first."}
	var generation := _generation
	if borrowed == null:
		while _reading or _operations.busy:
			await get_tree().process_frame
			if generation != _generation: return {"ok":false,"discarded":true}
	_reading = true
	_clear("Checking text…")
	var params := {"query":%IssueSearch.text,"family":["all","message","option-label","text-resource"][%IssueFamily.selected],"includeReady":%IncludeClean.button_pressed,"offset":_offset,"limit":64}
	var response: Dictionary = await _operations.run_workflow(_read_bridge.call(),"Check Text Export",func(operation): return await operation.request("text.export-check",params),borrowed)
	_reading = false
	if generation != _generation: return {"ok":false,"discarded":true}
	if not response.get("ok",false):
		_clear("Could not check text. Your project is unchanged. " + str(response.get("error","Choose Check Again to retry.")))
		return response
	_present(response.result)
	return response

func _present(result: Dictionary) -> void:
	_rows = result.get("items",[])
	_offset = int(result.get("offset",0))
	_matched = int(result.get("matched",0))
	var summary: Dictionary = result.get("summary",{})
	var checked := int(summary.get("ready",0)) + int(summary.get("issues",0))
	%ExportSummary.text = "%d need review · %d clean" % [int(summary.get("issues",0)),int(summary.get("ready",0))]
	%Refresh.text = "Check Again"
	%CheckAgainEmpty.text = "Check Again"
	%ExportSummary.tooltip_text = "%d Strings · %d Option labels · %d scrolling texts" % [int(summary.get("messages",0)),int(summary.get("optionLabels",0)),int(summary.get("textResources",0))]
	_render_family_chips(result.get("searchSummary", summary))
	# With nothing to check, the empty state owns the page instead of an empty list and filters.
	%SidebarPanel.visible = checked > 0
	%ExportIssueTable.clear()
	for row in _rows:
		var problems: int = row.get("issues",[]).size()
		var state := _state_name(row) + (" · %d %s" % [problems,"problem" if problems == 1 else "problems"] if problems > 0 else "")
		# Two-line rows: which text and how it starts, then its state in the problem colour.
		var index: int = %ExportIssueTable.add_item("%s · %s\n%s" % [_identity(row),str(row.preview).replace("\n"," ").left(80),state])
		%ExportIssueTable.set_item_tooltip(index,str(row.preview))
		%ExportIssueTable.set_item_problem(index,problems > 0)
	%IssueCount.text = "%d of %d shown" % [_rows.size(),_matched]
	%Previous.disabled = _offset <= 0
	%Next.disabled = not bool(result.get("truncated",false))
	%Refresh.disabled = false
	if not _rows.is_empty(): %ExportIssueTable.select(0); _select_row(0)
	elif checked == 0: _show_empty("Nothing to check yet","This scenario has no Strings, Option labels or scrolling text yet." + (" Most Rebuilt Enhanced story text lives in Scenario Actions, which this check does not cover." if _enhanced else " Add text in the String Editor, then Check."),false)
	elif not %IssueSearch.text.is_empty() or %IssueFamily.selected != 0: _show_empty("No matching text needs review","Clear the filter, or show clean text to browse everything this check covered.",not %IncludeClean.button_pressed)
	else: _show_empty("Nothing needs review","All %d texts can be written as Classic text. Show clean text to browse them." % checked,not %IncludeClean.button_pressed)

func _show_empty(title: String, help: String, offer_clean: bool) -> void:
	%EmptyTitle.text = title
	%EmptyHelp.text = help
	%ShowClean.visible = offer_clean
	%CheckAgainEmpty.visible = not %SidebarPanel.visible
	%OpenScenarioActions.visible = _enhanced
	_set_detail_visible(false)

func _set_detail_visible(visible_detail: bool) -> void:
	%EmptyState.visible = not visible_detail
	for node in [%PreviewCaption,%MessagePreview,%ProblemsCard,%OpenOwner,%IssueBytes]: node.visible = visible_detail
	%RepairExplanation.visible = visible_detail

func _clear(message: String) -> void:
	_rows.clear()
	_selected.clear()
	%ExportIssueTable.clear()
	%ExportSummary.text = ""
	%IssueCount.text = message
	%IssueIdentity.text = "Export Check"
	%MessagePreview.text = ""
	%IssueDetails.text = ""
	%IssueBytes.text = ""
	%ProblemList.clear()
	_show_empty("Classic text check",message,false)
	%IssueIndex.set_value_no_signal(1)
	%IssueIndex.editable = false
	%OpenOwner.disabled = true
	%Previous.disabled = true
	%Next.disabled = true
	%Refresh.disabled = _reading

func _select_row(index: int) -> void:
	if index < 0 or index >= _rows.size(): return
	_selected = _rows[index].duplicate(true)
	var label := str(_selected.get("label",""))
	%IssueIdentity.text = _identity(_selected) + (" · " + label if not label.is_empty() else "")
	%MessagePreview.text = str(_selected.preview) + ("\n\nOpen the owning field for the complete text." if _selected.get("previewTruncated",false) else "")
	var issues: Array = _selected.get("issues",[])
	%IssueIndex.max_value = maxi(1,issues.size())
	%IssueIndex.set_value_no_signal(1)
	%IssueIndex.editable = not issues.is_empty()
	_style_preview()
	%OpenOwner.disabled = _selected.has("readError")
	%OpenOwner.text = ("Open %s to Fix →" if not issues.is_empty() else "Open %s →") % _family_name(_selected.family)
	%ProblemList.clear()
	for issue: Dictionary in issues:
		%ProblemList.add_item("Line %d, col %d · %s" % [int(issue.line),int(issue.column),_issue_reason(issue)])
	%ProblemList.visible = not issues.is_empty()
	%ProblemsHeading.text = "PROBLEMS (%d)" % issues.size()
	if not issues.is_empty(): %ProblemList.select(0)
	_set_detail_visible(true)
	_show_details()

func _show_details() -> void:
	if _selected.is_empty(): return
	var maximum = _selected.get("classicMaximumBytes")
	%IssueBytes.text = "%s · %d%s characters%s" % [_state_name(_selected),int(_selected.encodedBytes)," / %d" % int(maximum) if maximum != null else "",
		"" if maximum != null else " · no fixed-row limit"]
	var issues: Array = _selected.get("issues",[])
	%IssueDetails.text = "No problems. This text can be written as Classic text." if issues.is_empty() else ""
	if not issues.is_empty():
		var index := mini(int(%IssueIndex.value)-1,issues.size()-1)
		var issue: Dictionary = issues[index]
		if not %ProblemList.is_selected(index): %ProblemList.select(index)
		if issue.has("context"): %IssueDetails.text = _excerpt(issue)
		if _selected.get("feedback",{}).get("issuesTruncated",false): %IssueDetails.text += "\nFirst 128 unsupported characters shown. Check Again after repair for the rest."
	if _selected.has("readError"): %IssueDetails.text += "\n" + str(_selected.readError)

func open_owner() -> void:
	if _selected.is_empty() or %OpenOwner.disabled: return
	var row := _selected.duplicate(true)
	var generation := _generation
	var issue_index := int(%IssueIndex.value)
	var issue: Dictionary = row.issues[mini(issue_index-1,row.issues.size()-1)].duplicate(true) if not row.get("issues",[]).is_empty() else {}
	if row.family == "text-resource":
		var response: Dictionary = await %TextRepair.open_text(_read_bridge.call(),row.identity)
		if generation != _generation or _selected.get("identity") != row.identity or issue_index != int(%IssueIndex.value):
			%TextRepair.discard_draft(); return
		if response.get("ok",false): _highlight(%TextRepair.editor,issue)
		else: %IssueDetails.text = str(response.get("error","Could not open this text."))
	elif _navigation != null:
		if await _navigation.open_script_target(row.family,int(row.nativeId),row.identity,{}):
			var view: Control = _navigation.current_view()
			if view.has_method("highlight_occurrence"):
				if generation != _generation or _selected.get("identity") != row.identity or issue_index != int(%IssueIndex.value): return
				view.highlight_occurrence({"characterIndex":int(issue.get("characterIndex",0)),"characterLength":1 if issue.has("characterIndex") else 0})

func _highlight(edit: TextEdit, issue: Dictionary) -> void:
	if issue.is_empty(): return
	var prefix := edit.text.left(int(issue.characterIndex))
	var line := prefix.count("\n")
	var column := prefix.length()-prefix.rfind("\n")-1
	edit.set_caret_line(line)
	edit.set_caret_column(column)
	edit.select(line,column,line,mini(column+1,edit.get_line(line).length()))
	edit.grab_focus()

# "String 002": the same three-digit numbering the String Editor uses.
func _identity(row: Dictionary) -> String:
	return "%s %03d" % [_family_name(row.family),int(row.nativeId)]


# The adapter sends up to 24 characters either side of the problem; start and end on whole
# words and bracket the character so it can be found at a glance.
func _excerpt(issue: Dictionary) -> String:
	var context := str(issue.context).replace("\n"," ")
	var at := mini(int(issue.get("characterIndex",0)),24)
	if not issue.has("character"): return context
	var before := context.left(at)
	var after := context.substr(at+1)
	if int(issue.characterIndex) > 24 and before.contains(" "): before = "…" + before.substr(before.find(" ")+1)
	if after.length() >= 24 and after.contains(" "): after = after.left(after.rfind(" ")) + "…"
	return "%s[%s]%s" % [before,str(issue.character),after]


func _family_name(family: String) -> String:
	return {"message":"String","option-label":"Option Label","text-resource":"Text"}.get(family,family)

func read_navigation_state() -> Dictionary:
	return {"query":%IssueSearch.text,"family":%IssueFamily.selected,"includeClean":%IncludeClean.button_pressed,"offset":_offset,"identity":str(_selected.get("identity","")),"issueIndex":int(%IssueIndex.value),"scroll":%ExportIssueTable.get_v_scroll_bar().value,"focus":str(get_path_to(get_viewport().gui_get_focus_owner())) if get_viewport().gui_get_focus_owner()!=null and is_ancestor_of(get_viewport().gui_get_focus_owner()) else ""}

func restore_navigation_state(state: Dictionary) -> bool:
	_generation += 1
	%IssueSearch.text = str(state.get("query",""))
	%IssueFamily.select(int(state.get("family",0)))
	_render_family_chips({})
	%IncludeClean.set_pressed_no_signal(bool(state.get("includeClean",false)))
	_offset = int(state.get("offset",0))
	var response := await refresh_workbench()
	if not response.get("ok",false): return false
	for index in _rows.size():
		if str(_rows[index].identity)==str(state.get("identity","")): %ExportIssueTable.select(index); _select_row(index); break
	%IssueIndex.value = mini(int(state.get("issueIndex",1)),int(%IssueIndex.max_value))
	%ExportIssueTable.get_v_scroll_bar().value = float(state.get("scroll",0))
	var focus := get_node_or_null(str(state.get("focus",""))) as Control
	if focus != null: focus.grab_focus()
	return true

func configure_text_preview(preview_opener: Callable) -> void:
	%TextRepair.configure_link_actions(_navigation.open_script_source if _navigation != null else Callable(),preview_opener)

func set_authoring_target(target: String) -> void:
	_enhanced = target == "rebuilt-enhanced"
	if is_node_ready(): %OpenScenarioActions.visible = _enhanced and %EmptyState.visible

func _open_route(identity: String) -> void:
	if _navigation != null and _navigation.has_method("select_route"): await _navigation.select_route(identity)

func _state_name(row: Dictionary) -> String:
	if row.has("readError"): return "Can't read"
	if str(row.get("status","")) == "blocked" and row.get("classicMaximumBytes") != null:
		return "Too long by %d" % (int(row.get("encodedBytes",0)) - int(row.classicMaximumBytes))
	return str(STATE_NAMES.get(str(row.get("status","")),str(row.get("status","")).capitalize()))

func _issue_reason(issue: Dictionary) -> String:
	if issue.has("reason"): return "Too long: text from here is cut" if str(issue.reason).contains("limit") else str(issue.reason)
	return "Can't show \"%s\"" % str(issue.get("character",""))

# The preview is not an input: it reads as bounded text, without the field fill an editor has.
func _style_preview() -> void:
	var preview: TextEdit = %MessagePreview
	preview.remove_theme_stylebox_override("read_only")
	var box := preview.get_theme_stylebox("read_only").duplicate() as StyleBoxFlat
	if box == null: return
	box.draw_center = false
	preview.add_theme_stylebox_override("read_only", box)

# Chip counts describe the list they select: problems only, or every text when clean text is shown.
func _render_family_chips(summary: Dictionary) -> void:
	if not summary.is_empty():
		var keys := ["messages","optionLabels","textResources"] if %IncludeClean.button_pressed else ["messageIssues","optionLabelIssues","textResourceIssues"]
		var counts := [0, int(summary.get(keys[0],0)), int(summary.get(keys[1],0)), int(summary.get(keys[2],0))]
		counts[0] = counts[1] + counts[2] + counts[3]
		var labels := ["All", "Strings", "Option labels", "Scrolling text"]
		for index in FAMILY_CHIPS.size():
			var chip: Button = find_child(FAMILY_CHIPS[index], true, false)
			chip.text = "%s %d" % [labels[index], counts[index]]
			chip.visible = index == 0 or counts[index] > 0 or %IssueFamily.selected == index
	for index in FAMILY_CHIPS.size(): find_child(FAMILY_CHIPS[index], true, false).set_pressed_no_signal(%IssueFamily.selected == index)
