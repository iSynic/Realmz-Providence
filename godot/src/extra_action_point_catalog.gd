class_name ProvidenceExtraActionPointCatalog
extends RefCounted

# The Extra Action Point record list: search, filter chips, the unused-slot
# toggle and paging. The native catalog filters are single-select and overlap
# (a script can start a battle and call another script), so chips are grouped
# under captions that say what they select instead of pretending to partition.
# Unused slots are blank numbered records; the adapter leaves them out of the
# page and out of every count until the author asks to see them, so each chip
# counts rows the author can actually see.

signal query_changed

const CONTENT := [
	["battle", "battle", "Starts a battle"],
	["macro", "macro", "Calls another script"],
	["monster", "monster", "Acts on monsters"],
]
const ATTENTION := [
	["authored-without-known-caller", "authoredWithoutKnownCaller", "Not called anywhere"],
	["errors", "errors", "Errors"],
	["warnings", "warnings", "Warnings"],
	["residue", "residue", "Settings but no steps"],
]

var filter := "all"
var show_unused := false
var offset := 0
var limit := 128
var classic_target := true
var counts := {}
var total := 0
var _locked := Callable()
var _kind: HFlowContainer
var _attention: HFlowContainer
var _attention_caption: Label
var _unused: CheckBox
var _status: Label
var _previous: Button
var _next: Button


func bind(owner: Control, locked: Callable) -> void:
	_locked = locked
	_kind = owner.get_node("%KindChips")
	_attention = owner.get_node("%AttentionChips")
	_attention_caption = owner.get_node("%AttentionCaption")
	_unused = owner.get_node("%ShowUnusedSlots")
	_status = owner.get_node("%ExtraActionPointPageStatus")
	_previous = owner.get_node("%ExtraActionPointPreviousPage")
	_next = owner.get_node("%ExtraActionPointNextPage")
	_unused.toggled.connect(_toggle_unused)
	_previous.pressed.connect(_page.bind(-1))
	_next.pressed.connect(_page.bind(1))


func query(search: String) -> Dictionary:
	return {"offset": offset, "limit": limit, "search": search, "filter": filter, "hidePadding": not show_unused}


func present(result: Dictionary) -> void:
	counts = (result.get("counts", {}) as Dictionary).duplicate(true)
	total = int(result.get("total", 0))
	offset = int(result.get("offset", 0))
	limit = int(result.get("limit", limit))
	render()


func visible_in_list(summary: Dictionary) -> bool:
	return show_unused or not bool(summary.get("likelyPadding", false))


static func row_text(summary: Dictionary) -> String:
	var number := "%03d" % int(summary.get("nativeId", 0))
	if bool(summary.get("likelyPadding", false)): return "%s  Unused slot" % number
	var descriptor := str(summary.get("descriptor", "")).strip_edges()
	if bool(summary.get("filteredOut", false)): return "  ·  ".join([number if descriptor.is_empty() else "%s  %s" % [number, descriptor], "open · filtered out"])
	var callers := int(summary.get("usedBy", 0))
	var steps := int(summary.get("populatedActions", 0))
	if summary.get("enhancedSteps") != null: steps = int(summary.get("enhancedSteps"))
	# Settings with no steps is its own case (the "Settings but no steps" chip),
	# not an authored script that nothing calls.
	var parts := [number] if descriptor.is_empty() else ["%s  %s" % [number, descriptor]]
	# A settings-only row whose settings are a new record's says so, so it does not
	# read as holding something the author chose.
	var residue := "default settings" if bool(summary.get("defaultSettings", false)) else "settings only"
	parts.append(residue if bool(summary.get("runtimeResidue", false)) else "%d step%s" % [steps, "" if steps == 1 else "s"])
	# "not called" names exactly the rows the "Not called anywhere" chip counts.
	if callers > 0: parts.append("%d caller%s" % [callers, "" if callers == 1 else "s"])
	elif bool(summary.get("authoredWithoutKnownCaller", false)): parts.append("not called")
	var problems := int(summary.get("problems", 0))
	if problems > 0: parts.append("%d problem%s" % [problems, "" if problems == 1 else "s"])
	return "  ·  ".join(parts)


func render() -> void:
	var unused := int(counts.get("padding", 0))
	var everything := int(counts.get("all", 0))
	var attention := ATTENTION
	if filter != "all" and _count_for(filter) == 0: filter = "all"
	var group := ButtonGroup.new()
	_rebuild(_kind, [["all", "", "All scripts"]] + CONTENT, group, everything)
	_attention_caption.visible = _rebuild(_attention, attention, group, everything) > 0
	_unused.visible = unused > 0
	_unused.set_pressed_no_signal(show_unused)
	_unused.text = "Show unused slots (%d)" % unused
	var paged := total > limit
	_previous.visible = paged
	_next.visible = paged
	_previous.disabled = offset <= 0
	_next.disabled = offset + limit >= total
	_status.text = "%d–%d of %d" % [offset + 1, mini(offset + limit, total), total] if paged else _count_line(everything)


func _count_line(everything: int) -> String:
	var noun := "Extra Action Point" if everything == 1 else "Extra Action Points"
	return "%d %s" % [everything, noun] if total == everything else "%d of %d shown" % [total, everything]


# Zero-count chips are hidden; returns how many chips the group shows.
func _rebuild(container: HFlowContainer, entries: Array, group: ButtonGroup, everything: int) -> int:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
	var shown := 0
	for entry in entries:
		var count := everything if entry[0] == "all" else _count_for(str(entry[0]))
		if count <= 0 and entry[0] != "all": continue
		var chip := Button.new()
		chip.name = "Filter_" + str(entry[0]).replace("-", "_")
		chip.text = "%s  %d" % [entry[2], count]
		chip.toggle_mode = true
		chip.button_group = group
		chip.set_pressed_no_signal(filter == entry[0])
		chip.pressed.connect(_select.bind(str(entry[0])))
		container.add_child(chip)
		shown += 1
	return shown


func _count_for(key: String) -> int:
	for entry in CONTENT + ATTENTION:
		if entry[0] == key: return int(counts.get(entry[1], 0))
	return int(counts.get("all", 0))


# Changing the list would leave an unapplied draft, so the controls snap back.
func _draft_active() -> bool:
	if not (_locked.is_valid() and _locked.call()): return false
	render()
	return true


func _toggle_unused(enabled: bool) -> void:
	if _draft_active(): return
	show_unused = enabled
	query_changed.emit()


func _select(value: String) -> void:
	if filter == value or _draft_active(): return
	filter = value
	offset = 0
	query_changed.emit()


func _page(direction: int) -> void:
	if _draft_active(): return
	offset = clampi(offset + direction * limit, 0, maxi(0, total - 1))
	query_changed.emit()
