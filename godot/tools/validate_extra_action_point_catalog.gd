extends SceneTree

# The Extra Action Point list hides blank numbered slots until asked, shows only
# filter chips that select something, and names settings-only rows the same way
# in rows and chips, Classic or Rebuilt Enhanced. Counts mirror an imported scenario with 70 records,
# 69 of them unused padding and one residue row. With unused slots hidden the
# adapter counts only visible rows, so no chip can exceed All scripts.

const COUNTS := {"all": 70, "macro": 0, "battle": 0, "monster": 0, "noKnownCaller": 69, "padding": 69,
	"residue": 1, "authoredWithoutKnownCaller": 0, "trace": 0, "errors": 0, "warnings": 2, "information": 0}
const VISIBLE_COUNTS := {"all": 1, "macro": 0, "battle": 0, "monster": 0, "noKnownCaller": 1, "padding": 69,
	"residue": 1, "authoredWithoutKnownCaller": 0, "trace": 0, "errors": 0, "warnings": 1, "information": 0}

var _queries: Array = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var editor: Control = load("res://src/extra_action_point_editor.tscn").instantiate()
	root.add_child(editor)
	editor.size = Vector2(1220, 820)
	await process_frame
	editor.catalog_query_requested.connect(func(_preferred): _queries.append(editor.list_query()))
	_check(editor.list_query().hidePadding == true, "The default query hides unused slots from page and counts")
	editor.set_summaries({"items": _rows().slice(69), "total": 1, "offset": 0, "limit": 128, "counts": VISIBLE_COUNTS}, 4)
	var list := editor.get_node("%ExtraActionPointCollection") as ItemList
	_check(list.item_count == 1 and list.get_item_text(0) == "069  ·  settings only", "Unused slots are hidden by default: %s" % [list.get_item_text(0) if list.item_count > 0 else ""])
	_check(_not_called(list) == int(VISIBLE_COUNTS.authoredWithoutKnownCaller), "Rows reading not called match the chip")
	var unused := editor.get_node("%ShowUnusedSlots") as CheckBox
	_check(unused.visible and unused.text == "Show unused slots (69)", "Unused toggle names its count: " + unused.text)
	_check(_chips(editor, "%KindChips") == ["All scripts  1"], "Zero-count content chips are hidden: %s" % [_chips(editor, "%KindChips")])
	_check(_chips(editor, "%AttentionChips") == ["Warnings  1", "Settings but no steps  1"], "Attention chips: %s" % [_chips(editor, "%AttentionChips")])
	unused.button_pressed = true
	_check(_queries.size() == 1 and _queries[0].hidePadding == false, "Showing unused slots requeries with them")
	editor.set_summaries({"items": _rows(), "total": 70, "offset": 0, "limit": 128, "counts": COUNTS}, 4)
	_check(list.item_count == 70 and _chips(editor, "%KindChips") == ["All scripts  70"], "Unused slots join the list and the All count")
	editor.set_enhanced_timeline_context("rebuilt-enhanced", [])
	_check(_chips(editor, "%AttentionChips") == ["Warnings  2", "Settings but no steps  1"], "Settings-only rows keep their chip in Enhanced projects")
	var warnings := editor.get_node("%AttentionChips").get_child(0) as Button
	warnings.pressed.emit()
	_check(_queries.back().filter == "warnings" and _queries.back().offset == 0, "A chip selects its native filter")
	_check_authored_and_filtered(editor, list)
	_check_legacy_slots()
	editor.set_summaries({"items": [], "total": 0, "offset": 0, "limit": 128, "counts": {"all": 0}}, 5)
	_check(editor.get_node("%ExtraActionPointEmptyState").visible and editor.get_node("%EmptyOpenScenarioActions").visible, "Enhanced empty state offers creation and Scenario Actions")
	_check(not unused.visible and not editor.get_node("%AttentionCaption").visible, "Empty catalog shows no filter noise")
	print("PROVIDENCE_EXTRA_ACTION_POINT_CATALOG_OK hiddenUnused=69 zeroChips=hidden enhancedResidue=shown")
	quit(0)


# An authored row nothing calls reads "not called" and is what the chip counts;
# an open record a filter no longer matches stays listed rather than closing.
func _check_authored_and_filtered(editor: Control, list: ItemList) -> void:
	var authored := {"identity": "extra-action-point:70", "nativeId": 70, "descriptor": "", "usedBy": 0, "problems": 0,
		"populatedActions": 2, "authoredWithoutKnownCaller": true}
	var counts := VISIBLE_COUNTS.duplicate()
	counts.all = 2
	counts.authoredWithoutKnownCaller = 1
	editor.set_summaries({"items": _rows().slice(69) + [authored], "total": 2, "offset": 0, "limit": 128, "counts": counts}, 6)
	_check(_not_called(list) == 1 and list.get_item_text(1) == "070  ·  2 steps  ·  not called", "Rows reading not called match the chip: %s" % list.get_item_text(1))
	editor.set_document({"extraActionPoint": {"identity": "extra-action-point:70", "nativeId": 70, "actions": []}, "revision": 6})
	editor.set_summaries({"items": _rows().slice(69), "total": 1, "offset": 0, "limit": 128, "counts": VISIBLE_COUNTS}, 7, "extra-action-point:70")
	_check(editor.selected_identity() == "extra-action-point:70" and not editor.get_node("%ExtraActionPointEmptyState").visible, "The open record stays open when a filter hides it")
	var marked := range(list.item_count).map(func(row): return list.get_item_text(row)).filter(func(text): return text.begins_with("070"))
	_check(marked == ["070  ·  open · filtered out"], "The open record is listed as filtered out: %s" % str(marked))
	editor.set_summaries({"items": _rows().slice(69) + [authored], "total": 1, "offset": 0, "limit": 128, "counts": VISIBLE_COUNTS}, 7, "extra-action-point:70")


# Adapter numbers arrive as floats; slot 00 still finds its action.
func _check_legacy_slots() -> void:
	var tree := Tree.new()
	tree.columns = 4
	var tree_root := tree.create_item()
	var actions := [{"slot": 0.0, "rawOpcode": 1.0, "targetNativeId": 3.0}]
	var references := [{"field": "actions[0].target", "resolution": "resolved", "targetKind": "message"}]
	preload("res://src/legacy_action_tree.gd").render(tree, tree_root, actions, references, 0)
	var first := tree_root.get_child(0)
	_check(first.get_text(1) == "1 · Show Message" and first.get_text(2) == "Message 3" and int(first.get_metadata(0).rawOpcode) == 1, "Slot 00 renders its action: %s" % first.get_text(1))
	tree.free()


func _not_called(list: ItemList) -> int:
	return range(list.item_count).filter(func(row): return list.get_item_text(row).contains("not called")).size()


func _rows() -> Array:
	var rows := []
	for id in range(70):
		var padding := id != 69
		rows.append({"identity": "extra-action-point:%d" % id, "nativeId": id, "descriptor": "", "label": "Extra Action Point %d" % id,
			"usedBy": 0, "problems": 0, "likelyPadding": padding, "runtimeResidue": not padding})
	return rows


func _chips(editor: Control, path: String) -> Array:
	var labels := []
	for chip in editor.get_node(path).get_children():
		if not chip.is_queued_for_deletion(): labels.append((chip as Button).text)
	return labels


func _check(condition: bool, message: String) -> void:
	if condition: return
	push_error("PROVIDENCE_EXTRA_ACTION_POINT_CATALOG_FAILED " + message)
	quit(1)
