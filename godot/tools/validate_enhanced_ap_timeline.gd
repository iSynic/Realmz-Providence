extends SceneTree
## End-to-end headless validation of `enhanced_timeline_panel.tscn` and
## `action_point_editor.tscn` Rebuilt Enhanced (>8 steps + Call Scenario Action)
## integration against the real `providence-native-adapter`.

const PanelScene = preload("res://src/enhanced_timeline_panel.tscn")
const PanelScript = preload("res://src/enhanced_timeline_panel.gd")
const Steps = preload("res://src/enhanced_timeline_steps.gd")
const ApScene = preload("res://src/action_point_editor.tscn")

var _bridge := ProvidenceNativeBridge.new("user://validate-enhanced-ap-unused.cfg")
var _revision := 0
# Message 9 exists only once the project has moved on to a later revision.
var _late_message := false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for key in ["providence/application_library_root", "providence/reference_catalog_root"]:
		var val := str(ProjectSettings.get_setting(key, ""))
		if not val.is_empty() and not DirAccess.dir_exists_absolute(val):
			ProjectSettings.set_setting(key, "")
	var started := _bridge.start_demo()
	assert(bool(started.get("ok", false)), "Adapter failed to start: " + str(started))
	_revision = int((started.get("result", {}) as Dictionary).get("revision", 0))

	# 1. Switch target to Rebuilt Enhanced
	var sw := _bridge.request("authoring-target.set", {"expectedRevision": _revision, "target": "rebuilt-enhanced"})
	assert(bool(sw.get("ok", false)), "authoring-target.set failed: " + str(sw))
	_revision = int((sw.result as Dictionary).revision)

	# 2. Author a parameterized public Scenario Action with int + Party Target parameters
	var code := "func shrine_toll_gate(toll: int, recipient: String) -> void:\n    var paid: bool = take_gold(toll)\n    if paid:\n        show_text(recipient)\n"
	var applied := _bridge.request("scenario-action.apply-code", {"expectedRevision": _revision, "code": code})
	if not bool(applied.get("ok", false)) or not bool((applied.result as Dictionary).get("applied", false)):
		push_error("apply-code failed: " + str(applied))
		_bridge.stop()
		quit(1)
		return
	_revision = int((applied.result as Dictionary).revision)

	var listed := _bridge.request("scenario-action.list", {"offset": 0, "limit": 32})
	assert(bool(listed.get("ok", false)))
	var summaries: Array = (listed.result as Dictionary).get("items", []) as Array
	assert(summaries.size() == 1 and str((summaries[0] as Dictionary).get("id", "")) == "shrine_toll_gate", "Got summaries: " + str(summaries))

	# 3. Verify EnhancedTimelinePanel builds a 10-step (>8!) timeline with Call Scenario Action
	var panel: PanelScript = PanelScene.instantiate()
	root.add_child(panel)
	await process_frame
	var owner_id := "action-point:land:0:63"
	panel.set_authoring_target("rebuilt-enhanced")
	panel.set_available_actions([])
	panel.set_timeline(owner_id, null, [])
	assert(panel.get_node("%AddCallStepButton").disabled, "A call step needs an existing Scenario Action")
	panel.get_node("%AddCallStepButton").pressed.emit()
	assert(panel.step_count() == 0, "No call step may name an invented Scenario Action")
	panel.set_available_actions(summaries)
	assert(not panel.get_node("%AddCallStepButton").disabled)
	assert(panel.visible)

	for _i in 8:
		panel.get_node("%AddClassicStepButton").pressed.emit()
	panel.get_node("%AddCallStepButton").pressed.emit()
	panel.get_node("%AddClassicStepButton").pressed.emit()
	assert(panel.step_count() == 10, "Expected 10 steps (>8 Classic ceiling)")
	assert(panel.has_unapplied_changes())
	# A new call step seeds no value; each parameter waits for the author.
	assert((panel.current_timeline_payload().steps[8].get("arguments", {}) as Dictionary).is_empty(), "A new call step seeds no arguments")
	var unset := panel.draft_issues().filter(func(issue): return int(issue.index) == 8)
	assert(unset.size() == 1 and str(unset[0].problem) == "Toll needs a value", str(unset))
	panel._select_step(8)
	panel._set_arg_literal("toll", "int", 5)
	panel._set_arg_literal("recipient", "string", "lead")

	# Select step 9 (Call Scenario Action) and confirm typed controls including Party Target dropdown
	panel._select_step(8)
	await process_frame
	var args_box: VBoxContainer = panel.get_node("%ArgumentsBox")
	assert(args_box.get_child_count() == 2, "Expected 2 generated parameter rows (toll, recipient)")
	var recipient_row: HBoxContainer = args_box.get_child(1) as HBoxContainer
	assert((recipient_row.get_child(0) as Label).text.contains("party member"))
	assert((args_box.get_child(0).get_child(0) as Label).text == "toll (number)", "Types read as words")
	_check_bool_argument()
	assert(recipient_row.get_child(1) is OptionButton, "Party Target must render as typed OptionButton")

	# An empty record opened after a populated one shows no stale step preview,
	# and its heading and status agree on the step count.
	assert(panel.get_node("%PreviewCard").visible)
	var authored := panel.current_timeline_payload()
	panel.set_timeline("action-point:land:0:64", null, [])
	assert(panel.get_node("%Title").text == "STEPS · 0")
	assert(not panel.get_node("%PreviewCard").visible, "Empty timeline kept the previous step preview")
	assert(panel.get_node("%StatusLabel").text.begins_with("No steps"), panel.get_node("%StatusLabel").text)
	panel.set_timeline(owner_id, authored, [])
	assert(panel.step_count() == 10)

	# A record host owns Apply; the picker shows the chosen action, and a step
	# naming a missing action is an issue the host footer counts and focuses.
	panel.set_hosted_apply(true)
	assert(not panel.get_node("%ApplyTimelineButton").visible, "Hosted timelines hide their own Apply")
	panel._select_step(8)
	var picker: OptionButton = panel.get_node("%ActionOption")
	assert(str(picker.get_item_metadata(picker.selected)) == "shrine_toll_gate", "Picker must show the step's action")
	# New Classic steps start without a target, so each is an issue until chosen.
	assert(panel.draft_issues().size() == 9 and str(panel.draft_issues()[0].message) == "Step 1: Message needs a value", str(panel.draft_issues()))
	_check_unchosen_message(panel)
	var unsupplied := authored.duplicate(true)
	((unsupplied.steps as Array)[8]["arguments"] as Dictionary).erase("toll")
	panel.set_timeline(owner_id, unsupplied, [])
	var argument_issues := panel.draft_issues().filter(func(issue): return int(issue.index) == 8)
	assert(argument_issues.size() == 1 and str(argument_issues[0].message) == "Step 9: Toll needs a value", str(argument_issues))
	assert(str(argument_issues[0].problem) == "Toll needs a value", "Hosts read the issue without the step prefix")
	var card: PanelContainer = panel._steps_cards.get_child(8)
	assert((card.get_theme_stylebox("panel") as StyleBoxFlat).border_color == panel.get_theme_color("issue", "TimelineCard"), "A missing argument marks its step card")
	_check_unset_argument(panel)
	var broken := authored.duplicate(true)
	(broken.steps as Array)[8]["action_id"] = "vanished_action"
	panel.set_timeline(owner_id, broken, [])
	var issues := panel.draft_issues().filter(func(issue): return int(issue.index) == 8)
	assert(issues.size() == 1 and str(issues[0].message).contains("Missing action vanished_action"), str(issues))
	panel._select_step(8)
	assert(picker.get_item_text(picker.selected) == "Missing action vanished_action", picker.get_item_text(picker.selected))
	assert(picker.is_item_disabled(picker.selected))
	panel.get_node("%AddClassicStepButton").pressed.emit()
	assert(panel.has_unapplied_changes())
	panel.discard_changes()
	assert(not panel.has_unapplied_changes() and panel.step_count() == 10, "Revert returns the applied steps")
	panel.set_timeline(owner_id, authored, [])
	await _check_hosted_panel(panel, owner_id, authored)
	panel.set_timeline(owner_id, authored, [])

	# 4. Round-trip 10-step enhanced timeline through real Rust adapter
	var payload := panel.current_timeline_payload()
	var up := _bridge.request("enhanced-timeline.upsert", {"expectedRevision": _revision, "timeline": payload})
	assert(bool(up.get("ok", false)), "enhanced-timeline.upsert failed: " + str(up))
	_revision = int((up.result as Dictionary).revision)

	var opened := _bridge.request("enhanced-timeline.open", {"ownerId": owner_id})
	assert(bool(opened.get("ok", false)))
	var restored: Dictionary = (opened.result as Dictionary).get("timeline", {}) as Dictionary
	assert((restored.get("steps", []) as Array).size() == 10)
	assert(str(((restored.steps as Array)[8] as Dictionary).get("kind", "")) == "call-scenario-action")

	# 5. Verify ActionPointEditor mounts EnhancedTimelinePanel cleanly & hides it in Classic mode
	var ap: ProvidenceActionPointEditor = ApScene.instantiate()
	root.add_child(ap)
	await process_frame
	await _check_action_point_mount(ap, owner_id, restored, summaries)

	# 6. Clear enhanced timeline via real adapter
	var cleared := _bridge.request("enhanced-timeline.clear", {"expectedRevision": _revision, "ownerId": owner_id})
	assert(bool(cleared.get("ok", false)), "enhanced-timeline.clear failed: " + str(cleared))
	var reopened := _bridge.request("enhanced-timeline.open", {"ownerId": owner_id})
	assert((reopened.result as Dictionary).get("timeline", null) == null)

	ap.free()
	panel.free()
	_bridge.stop()
	print("PROVIDENCE_ENHANCED_AP_TIMELINE_OK steps=10 call-scenario-action party-target-picker upsert-open-clear")
	quit()


# The Action Point editor hides its timeline in Classic mode, reveals it in Rebuilt
# Enhanced, and focuses + Call Action once an attached timeline loads.
func _check_action_point_mount(ap: ProvidenceActionPointEditor, owner_id: String, restored: Dictionary, summaries: Array) -> void:
	ap.set_enhanced_timeline_context("classic-compatible", summaries)
	ap.set_enhanced_timeline(owner_id, restored)
	assert(not ap.get_node("%EnhancedTimelinePanel").visible, "Classic mode must keep EnhancedTimelinePanel hidden")
	ap.set_enhanced_timeline_context("rebuilt-enhanced", summaries)
	assert(ap.get_node("%EnhancedTimelinePanel").visible, "Rebuilt Enhanced mode must reveal EnhancedTimelinePanel")
	# Attach a Scenario Action waits for the timeline the open request loads, then focuses + Call Action.
	var ap_timeline: ProvidenceEnhancedTimelinePanel = ap.get_node("%EnhancedTimelinePanel")
	var serial := ap_timeline.presented_serial
	ap.set_enhanced_timeline.call_deferred(owner_id, restored)
	assert(await ap_timeline.focus_add_call_step(serial), "Attach must focus + Call Action after the timeline loads")
	assert(ap_timeline.presented_serial > serial and ap.get_viewport().gui_get_focus_owner() == ap_timeline.get_node("%AddCallStepButton"))
	await _call_focus_follows_the_requested_action_point(ap, ap_timeline)


# Create Action Point here… asks the view to focus + Call Action on the Action Point it creates.
# Focus moves only after a Create for that cell presents an Action Point there; re-presenting
# another owner, a failed create, or a Create for another cell leaves focus alone.
func _call_focus_follows_the_requested_action_point(ap: ProvidenceActionPointEditor, timeline: ProvidenceEnhancedTimelinePanel) -> void:
	var create_button: Button = ap.get_node("%CreateActionPoint")
	var add_call: Button = timeline.get_node("%AddCallStepButton")
	var created := {"actionPoint": {"identity": "action-point:land:0:64", "recordIndex": 64, "coordinate": {"x": 7, "y": 9}, "actions": []}}
	ap.set_creation_destination(7, 9, true)
	ap.set_enhanced_timeline("action-point:other", null)
	await _frames(4)
	assert(ap.get_viewport().gui_get_focus_owner() == create_button, "Re-presenting another owner must not move focus")
	_press_create(ap, 7, 9)
	ap.set_enhanced_timeline("action-point:other", null)
	await _frames(4)
	assert(ap.get_viewport().gui_get_focus_owner() == create_button, "A failed create must not move focus")
	ap.set_document(created)
	ap.set_enhanced_timeline.call_deferred("action-point:land:0:64", null)
	await _frames(4)
	assert(ap.get_viewport().gui_get_focus_owner() == add_call, "The created Action Point must focus + Call Action")
	ap.set_creation_destination(7, 9, true)
	_press_create(ap, 8, 9)
	ap.set_enhanced_timeline("action-point:land:0:64", null)
	await _frames(4)
	assert(ap.get_viewport().gui_get_focus_owner() == create_button, "A Create for another cell cancels the request")
	var other := {"actionPoint": {"identity": "action-point:land:0:3", "recordIndex": 3, "coordinate": {"x": 1, "y": 1}, "actions": []}}
	ap.set_creation_destination(7, 9, true)
	_press_create(ap, 7, 9)
	ap.create_finished("")
	await _present(ap, created)
	assert(ap.get_viewport().gui_get_focus_owner() == create_button, "A rejected Create must disarm the request")
	ap.set_creation_destination(7, 9, true)
	ap.set_document(other)
	_press_create(ap, 7, 9)
	await _present(ap, created)
	assert(ap.get_viewport().gui_get_focus_owner() == create_button, "Another document before Create must disarm the request")
	# On a map that already has Action Points, the write's refresh re-presents the previous one
	# before the created Action Point opens; focus still follows the reported identity.
	ap.set_creation_destination(7, 9, true)
	_press_create(ap, 7, 9)
	await _present(ap, other)
	ap.create_finished("action-point:land:0:64")
	await _present(ap, created)
	assert(ap.get_viewport().gui_get_focus_owner() == add_call, "Create must focus + Call Action after the previous Action Point is re-presented")
	await _pending_create_lifetime(ap, created, other, create_button, add_call)
	await _attach_focus_follows_the_identity(ap, created, other, create_button, add_call)


# A handler that rejects Create synchronously still finds it pending, so nothing stays armed;
# a rejected repeat Create leaves the first one's focus request in place.
func _pending_create_lifetime(ap: ProvidenceActionPointEditor, created: Dictionary, other: Dictionary, create_button: Button, add_call: Button) -> void:
	var reject := func(_map: String, _x: int, _y: int): ap.create_finished("")
	ap.create_requested.connect(reject)
	ap.set_creation_destination(7, 9, true)
	_press_create(ap, 7, 9)
	ap.create_requested.disconnect(reject)
	await _present(ap, other)
	await _present(ap, created)
	assert(ap.get_viewport().gui_get_focus_owner() == create_button, "A synchronously rejected Create must not stay pending")
	ap.set_creation_destination(7, 9, true)
	_press_create(ap, 7, 9); _press_create(ap, 7, 9)
	ap.create_finished("")
	await _present(ap, other)
	ap.create_finished("action-point:land:0:64")
	await _present(ap, created)
	assert(ap.get_viewport().gui_get_focus_owner() == add_call, "A rejected second Create must not cancel the first")


func _press_create(ap: ProvidenceActionPointEditor, x: int, y: int) -> void:
	ap.get_node("%NewActionPointX").value = x; ap.get_node("%NewActionPointY").value = y
	ap.get_node("%CreateActionPoint").pressed.emit()


# Attach a Scenario Action… asks the view to focus + Call Action when that exact Action Point
# opens; any other document first cancels it.
func _attach_focus_follows_the_identity(ap: ProvidenceActionPointEditor, created: Dictionary, other: Dictionary, create_button: Button, add_call: Button) -> void:
	create_button.grab_focus()
	ap.focus_call_step_on_open("action-point:land:0:64")
	ap.set_document(other)
	await _present(ap, created)
	assert(ap.get_viewport().gui_get_focus_owner() == create_button, "Attach must not focus after another document opened")
	ap.focus_call_step_on_open("action-point:land:0:64")
	await _present(ap, created)
	assert(ap.get_viewport().gui_get_focus_owner() == add_call, "Attach must focus + Call Action on its Action Point")


func _present(ap: ProvidenceActionPointEditor, document: Dictionary) -> void:
	ap.set_document(document)
	ap.set_enhanced_timeline.call_deferred(str(document.actionPoint.identity), null)
	await _frames(4)


func _frames(count: int) -> void:
	for _frame in count: await process_frame


# Hosted: the host scrolls, Go to first brings the issue card into view, the
# selection survives a reopen, targets are named and checked, and an apply
# names its base.
func _check_hosted_panel(panel: PanelScript, owner_id: String, authored: Dictionary) -> void:
	assert(not panel.get_node("%StatusCard").visible, "A hosted panel leaves status to the footer")
	assert(panel.get_node("%StepsScroll").vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED)
	assert(panel.get_node("%InspectorScroll").vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED)
	var picker: OptionButton = panel.get_node("%ActionOption")
	for index in picker.item_count:
		var parts := picker.get_item_text(index).split(" — ")
		assert(parts.size() < 2 or parts[0] != parts[1], "An action whose description repeats its name shows it once")
	panel._select_step(6)
	panel.set_timeline(owner_id, authored, [])
	assert(panel._selected_index == 6, "Reopening the same record keeps the selected step")
	var host := ScrollContainer.new()
	host.size = Vector2(900, 240)
	panel.get_parent().remove_child(panel)
	host.add_child(panel)
	root.add_child(host)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var long := authored.duplicate(true)
	for _i in 30: (long.steps as Array).push_front({"kind": "classic", "action": {"slot": 0, "rawOpcode": 1, "targetNativeId": 3}})
	((long.steps as Array)[39] as Dictionary)["action"] = {"slot": 9, "rawOpcode": 1, "targetNativeId": 9}
	panel.set_timeline("action-point:land:0:65", long, [])
	var revision := [1]
	panel.set_target_source(func(kind: String, search: String, _cursor := ""): return _target_page(kind, search), func(): return revision[0])
	for _i in 4: await process_frame
	assert(panel.draft_issues().size() == 1 and int(panel.draft_issues()[0].index) == 39, str(panel.draft_issues()))
	panel.select_first_issue()
	for _i in 3: await process_frame
	var card: Control = panel._steps_cards.get_child(39)
	var top := card.get_global_rect().position.y - host.get_global_rect().position.y
	assert(host.scroll_vertical > 0 and top >= -1 and top + card.size.y <= host.size.y + 1, "Go to first scrolls the host to the issue card (top %s)" % top)
	_assert_no_straddle(panel, host)
	# The Action Point detail at 1600x900 is about this size.
	host.size = Vector2(1240, 640)
	panel._select_step(37)
	for _i in 3: await process_frame
	_assert_no_straddle(panel, host)
	panel._select_step(1)
	for _i in 3: await process_frame
	assert(host.scroll_vertical == 0, "An early step shows the STEPS section from its top")
	host.size = Vector2(900, 240)
	var first: PanelContainer = panel._steps_cards.get_child(0)
	assert(first.find_children("*", "Label", true, false).any(func(label): return label.text == "Message 3 · The gate opens"), "Cards show the target text")
	panel._select_step(0)
	var classic_box: VBoxContainer = panel.get_node("%ClassicStepBox")
	var named := classic_box.find_children("*", "Button", true, false).filter(func(button): return button.text == "3 · The gate opens")
	assert(named.size() == 1 and named[0].has_signal("chosen"), "A message target is picked by name in a searchable picker")
	await _check_picker(named[0])
	var settings := preload("res://src/enhanced_timeline_targets.gd").new()
	settings.set_definitions([{"opcode": 33, "label": "Take Gold Or Gems", "storage": "extra-code-row"}])
	assert(Steps.target_text({"rawOpcode": 33, "targetNativeId": 12}, settings) == "Settings row 12 (edit in Classic step editor)", "A settings row says where it is edited")
	var steps := [{"kind": "classic", "action": {"slot": 0, "rawOpcode": 39, "targetNativeId": 0}},
		{"kind": "classic", "action": {"slot": 1, "rawOpcode": 1, "targetNativeId": 9}},
		{"kind": "classic", "action": {"slot": 2, "rawOpcode": 1, "targetNativeId": 4}}]
	panel.set_timeline("action-point:land:0:66", {"steps": steps}, [])
	for _i in 4: await process_frame
	var issues := panel.draft_issues().map(func(issue): return str(issue.message))
	assert(issues == ["Step 2: Missing message 9: choose a message", "Step 3: Message 4 is empty: choose another message"], "Extra Action Point 0 exists; message 9 does not and message 4 is empty: %s" % str(issues))
	panel._select_step(1)
	var line := classic_box.find_children("*", "Label", true, false).filter(func(label): return label.theme_type_variation == &"ScriptIssue")
	assert(line.size() == 1, "A missing target shows one line under its field")
	assert(panel.apply_params().baseTimeline.steps.size() == 3, "An apply names the steps it opened as its base")
	_late_message = true
	revision[0] = 2
	panel._render_steps()
	for _i in 4: await process_frame
	assert(panel.draft_issues().size() == 1, "A new revision forgets what was read, so a message written since is found")
	await _check_applied_draft(panel)
	await _check_no_messages(panel, classic_box)
	host.remove_child(panel)
	root.add_child(panel)
	host.free()
	panel.set_target_source(Callable())


# A yes/no argument starts with neither chosen and marked Required.
func _check_bool_argument() -> void:
	var box := VBoxContainer.new()
	root.add_child(box)
	var chosen := []
	preload("res://src/enhanced_timeline_inspector.gd").parameter_row(box, {"name": "armed", "valueType": "bool"}, {}, func(_name, _kind, value): chosen.append(value))
	var choice: OptionButton = box.find_children("*", "OptionButton", true, false)[0]
	assert(choice.selected == -1 and choice.text == "Required", "An unset yes/no is not No")
	choice.item_selected.emit(1)
	assert(chosen == [false], str(chosen))
	box.free()


# Near the window's bottom edge the popup flips above its button and shortens to
# the room there; near the right edge it slides left to stay inside.
func _check_picker_placement(picker: Button) -> void:
	var window := Rect2(0, 0, 1600, 900)
	var low: Rect2i = picker.placement(Rect2(1500, 860, 200, 30), window, Vector2i(320, 360))
	assert(low.end.y == 858 and low.size.y == 360 and low.position.x == 1280, "Flips above and clamps: %s" % low)
	var cramped: Rect2i = picker.placement(Rect2(40, 80, 200, 30), Rect2(0, 0, 1600, 200), Vector2i(320, 360))
	assert(cramped.position.y == 112 and cramped.size.y == 140, "Keeps the larger side, never under MIN_HEIGHT: %s" % cramped)
	var high: Rect2i = picker.placement(Rect2(40, 100, 200, 30), window, Vector2i(320, 200))
	assert(high.position == Vector2i(40, 132) and high.size.y == 200, "Opens below when it fits: %s" % high)


# Native message 0 is "none chosen", even once the adapter reports no record 0:
# the field asks for a message, the card and preview say none is chosen, and
# the step stays an issue.
func _check_unchosen_message(panel) -> void:
	panel._targets._missing[panel._targets.kind_for(1) + "|0"] = true
	panel._select_step(0)
	var field: Button = panel._classic_box.find_children("*", "Button", true, false).filter(func(b): return b.has_signal("chosen"))[0]
	assert(field.text == "Choose a message", field.text)
	var card_text := (panel._steps_cards.get_child(0) as Control).find_children("*", "Label", true, false).map(func(l): return l.text)
	assert(card_text.has("No message chosen"), str(card_text))
	assert(panel._preview_label.text.begins_with("Show Message · No message chosen"), panel._preview_label.text)
	assert(str(panel.draft_issues()[0].problem) == "Message needs a value", str(panel.draft_issues()[0]))


# Nothing straddles the host's top edge, where a pinned header would cut it.
func _assert_no_straddle(panel: PanelScript, host: ScrollContainer) -> void:
	var edge := host.get_global_rect().position.y
	for card in panel._steps_cards.get_children():
		var rect := (card as Control).get_global_rect()
		assert(not (rect.position.y < edge - 1 and rect.end.y > edge + 1), "A card straddles the scroll's top edge at %s" % rect)


# An argument with no value shows blank and marked, not as a zero the author never chose.
func _check_unset_argument(panel: PanelScript) -> void:
	panel._select_step(8)
	var args: VBoxContainer = panel.get_node("%ArgumentsBox")
	var blank := args.find_children("*", "LineEdit", true, false).filter(func(edit): return edit.placeholder_text == "Required" and edit.text.is_empty())
	assert(blank.size() == 1, "An unset int argument shows blank with Required")
	assert((blank[0].get_theme_stylebox("normal") as StyleBoxFlat).border_color == blank[0].get_theme_color("font_color", "ScriptIssue"), "An unset argument is marked")
	var lines := args.find_children("*", "Label", true, false).filter(func(label): return label.text == "Toll needs a value")
	assert(lines.size() == 1, "One line under the unset argument names it")
	blank[0].text_changed.emit("5")
	assert(panel.draft_issues().filter(func(issue): return int(issue.index) == 8).is_empty(), "Entering a value settles the argument")
	panel.set_header_prefix("RESULT 1")
	var one := panel.current_timeline_payload().duplicate(true)
	one.steps = [{"kind": "classic", "action": {"slot": 0, "rawOpcode": 24, "targetNativeId": 0}}]
	panel.set_timeline("action-point:land:0:70", one, [])
	assert(panel.get_node("%Title").text == "RESULT 1 · 1 STEP", panel.get_node("%Title").text)
	var card: PanelContainer = panel._steps_cards.get_child(0)
	assert(card.find_children("*", "Label", true, false).any(func(label): return label.text == "Continue to the next step"), "Continue steps reads as what it does")
	assert(card.find_children("*", "Label", true, false).any(func(label): return label.text == "Code 24"), "A Classic card ends with its code")
	panel.set_header_prefix("")
	assert(Steps.with_article("Extra Action Point") == "an Extra Action Point" and Steps.with_article("message") == "a message")


# Edits made while an apply ran stay unapplied once the sent steps are stored,
# and a reopen that brings back those steps keeps the draft.
func _check_applied_draft(panel: PanelScript) -> void:
	var sent: Dictionary = panel.apply_params().enhancedTimeline
	panel.get_node("%AddClassicStepButton").pressed.emit()
	panel.accept_applied()
	assert(panel.has_unapplied_changes() and panel.step_count() == 4, "An edit made during Apply stays a draft")
	assert((panel.base_timeline().steps as Array).size() == 3, "The sent steps become the base")
	panel.set_timeline(panel.owner_identity(), sent, [])
	assert(panel.has_unapplied_changes() and panel.step_count() == 4, "A reopen with the same steps keeps the draft")
	panel.discard_changes()
	assert(panel.step_count() == 3)
	# The same holds through the bridge a record host calls after its Apply.
	var bridge := ProvidenceEnhancedTimelineBridge.new()
	panel.get_node("%AddClassicStepButton").pressed.emit()
	await bridge.timeline_applied(panel, {"ok": true}, sent)
	assert(panel.has_unapplied_changes() and panel.step_count() == 4, "The bridge keeps an edit made during Apply")
	await bridge.timeline_applied(panel, {"ok": false}, panel.current_timeline_payload())
	assert(panel.has_unapplied_changes(), "A refused Apply moves no base")
	panel.discard_changes()
	assert(panel.step_count() == 3)


# A scenario with no messages says so at the field and offers Strings.
func _check_no_messages(panel: PanelScript, classic_box: VBoxContainer) -> void:
	panel.set_target_source(func(_kind: String, _search: String, _cursor := ""): return {"items": [], "nextCursor": null})
	panel.set_timeline("action-point:land:0:67", {"steps": [{"kind": "classic", "action": {"slot": 0, "rawOpcode": 1, "targetNativeId": 0}},
		{"kind": "classic", "action": {"slot": 1, "rawOpcode": 9, "targetNativeId": 0}}]}, [])
	for _i in 4: await process_frame
	panel._select_step(0)
	assert(classic_box.find_children("*", "Label", true, false).any(func(label): return label.text == "This scenario has no messages yet"))
	var unrouted := classic_box.find_children("*", "Button", true, false).filter(func(button): return button.text == "Open Strings")
	assert(unrouted.is_empty(), "A host that cannot change routes offers no Open button")
	var routes := []
	panel.route_requested.connect(func(route): routes.append(route))
	panel._select_step(0)
	var open := classic_box.find_children("*", "Button", true, false).filter(func(button): return button.text == "Open Strings" and not button.is_queued_for_deletion())
	assert(open.size() == 1)
	open[0].pressed.emit()
	assert(routes == ["text.messages"], str(routes))
	panel._select_step(1)
	var sounds := classic_box.find_children("*", "Button", true, false).filter(func(button): return button.text == "Open Scenario Sounds")
	assert(sounds.size() == 1, "Every empty record kind offers the workbench that makes one")
	sounds[0].pressed.emit()
	assert(routes == ["text.messages", "assets.sounds"], str(routes))


# The picker fits its few rows, Enter takes the selected match, and only a left click chooses.
func _check_picker(picker: Button) -> void:
	_check_picker_placement(picker)
	var picks := []
	picker.chosen.connect(func(id): picks.append(id), CONNECT_ONE_SHOT)
	picker.pressed.emit()
	for _i in 4: await process_frame
	assert(picker.is_open() and picker._list.item_count == 3, "The picker lists the messages")
	assert(picker._popup.size.y < picker.MAX_HEIGHT, "Three rows do not need the full height: %s" % picker._popup.size.y)
	picker._list.item_clicked.emit(0, Vector2.ZERO, MOUSE_BUTTON_RIGHT)
	assert(picks.is_empty() and picker.is_open(), "A right click does not choose")
	picker._search.text_submitted.emit(picker._search.text)
	assert(picks == [3] and not picker.is_open(), "Enter takes the selected row: %s" % str(picks))


func _target_page(kind: String, search: String) -> Dictionary:
	var rows := []
	if kind == "message":
		rows = [{"value": 0, "label": "String 0", "detail": "Nothing"}, {"value": 3, "label": "String 3", "detail": "The gate opens\nsecond line"},
			{"value": 4, "label": "String 4", "detail": "", "blank": true}]
		if _late_message: rows.append({"value": 9, "label": "String 9", "detail": "A late message"})
	elif kind == "extra-action-point":
		rows = [{"value": 0, "label": "Extra Action Point 0", "detail": "2 populated steps"}]
	return {"items": rows.filter(func(row): return search.is_empty() or str(row.value) == search), "nextCursor": null}
