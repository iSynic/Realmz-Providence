class_name ProvidencePublishWorkbench
extends VBoxContainer

signal target_changed(target: String)
signal recheck_requested
signal cancel_check_requested
signal page_requested(offset: int)
signal publish_requested(target: String)
signal destination_selected(target: String, path: String)
signal benchmark_requested
signal route_requested(identity: String)
signal recovery_requested(action: String)
signal source_open_requested(reference: Dictionary)

const Language = preload("res://src/publish_blocker_language.gd")

var _target := "classic"
var _offset := 0
var _total := 0
var _checked_revision := -1
var _required_directory_name := "scenario-classic"
var _output_paths := {"classic": "", "rebuilt": ""}
var _connected := false
var _plan_ready := false
var _check_failed := false
var _busy := false
var _checking := false
var _recovery_action := ""
var _secondary_action := ""
var _manifest_sha256 := ""
var _trim_bytes := 0
var _trim_acknowledged := false
var _authoring_target := ""
var _target_chosen := false
## Files per plan page; the publish controller requests pages of this size.
var page_size := 24

@onready var trim_option: CheckBox = %TrimExtraCodeTail
@onready var trim_notice: Label = %TrimNotice
@onready var trim_confirmation: ConfirmationDialog = %TrimConfirmation

@onready var target_selector: OptionButton = %TargetSelector
@onready var export_button: Button = %ExportTarget
@onready var summary: Label = %PublishSummary
@onready var readiness_status: Label = %ReadinessStatus
@onready var readiness_revision: Label = %ReadinessRevision
@onready var blocker_groups: RichTextLabel = %BlockerGroups
@onready var recheck_button: Button = %Recheck
@onready var files_heading: Label = %FilesHeading
@onready var files_notice: Label = %FilesNotice
@onready var files_meta: Label = %FilesMeta
@onready var files: ItemList = %Files
@onready var selected_path: LineEdit = %SelectedPath
@onready var previous_page: Button = %PreviousPage
@onready var page_number: LineEdit = %PageNumber
@onready var page_count: Label = %PageCount
@onready var go_to_page: Button = %GoToPage
@onready var next_page: Button = %NextPage
@onready var diagnostics: RichTextLabel = %ExportDiagnostics
@onready var repair_issue: Button = %RepairIssue
@onready var secondary_recovery: Button = %SecondaryRecovery
@onready var open_output: Button = %OpenOutput
@onready var run_benchmark: Button = %RunBenchmark
@onready var benchmark_metrics: Label = %BenchmarkMetrics
@onready var benchmark_status: Label = %BenchmarkStatus
@onready var classic_parent_picker: FileDialog = %ClassicParentPicker
@onready var rebuilt_package_picker: FileDialog = %RebuiltPackagePicker
@onready var stuffit_archive_picker: FileDialog = %StuffItArchivePicker


func _ready() -> void:
	target_selector.add_item("Legacy Realmz scenario (7.1.2 and later)")
	target_selector.add_item("Rebuilt package")
	target_selector.add_item("Legacy Realmz archive (.sit)")
	_update_target_labels()
	target_selector.item_selected.connect(func(index: int):
		_target_chosen = true
		_select_target(index))
	%DeveloperToggle.toggled.connect(set_developer_details_visible)
	export_button.pressed.connect(_request_export)
	trim_option.toggled.connect(func(_selected):
		_trim_acknowledged = false
		invalidate("Export options changed · Check again before publishing.")
		target_changed.emit(_target))
	trim_confirmation.confirmed.connect(func():
		trim_confirmation.hide()
		_trim_acknowledged = true
		publish_requested.emit(_target))
	recheck_button.pressed.connect(func():
		if _checking: cancel_check_requested.emit()
		else: recheck_requested.emit())
	previous_page.pressed.connect(func(): page_requested.emit(maxi(0, _offset - page_size)))
	next_page.pressed.connect(func(): page_requested.emit(_offset + page_size))
	go_to_page.pressed.connect(_request_page_number)
	page_number.text_submitted.connect(func(_text): _request_page_number())
	files.item_selected.connect(_select_file)
	run_benchmark.pressed.connect(benchmark_requested.emit)
	open_output.pressed.connect(_open_output)
	repair_issue.pressed.connect(func(): _request_recovery(_recovery_action))
	secondary_recovery.pressed.connect(func(): _request_recovery(_secondary_action))
	classic_parent_picker.dir_selected.connect(_classic_parent_selected)
	rebuilt_package_picker.file_selected.connect(_rebuilt_path_selected)
	stuffit_archive_picker.file_selected.connect(_stuffit_path_selected)
	%BlockerRecords.record_requested.connect(source_open_requested.emit)
	%OpenReadiness.pressed.connect(func(): route_requested.emit("linter.readiness"))
	%GoToPlan.pressed.connect(func(): route_requested.emit("export.export-plan"))
	show_unavailable("Open a persistent project to inspect publishing readiness.")
	if not _authoring_target.is_empty(): set_authoring_target(_authoring_target)
	apply_route_mode(route_identity())


func route_identity() -> String:
	return str(get_meta("route_identity", "export.export-plan"))


## Readiness, Export Plan and Benchmark share one check but answer different
## questions: what blocks publishing, which files publish, and how long checks take.
func apply_route_mode(identity: String) -> void:
	set_meta("route_identity", identity)
	var plan := identity == "export.export-plan"
	var benchmark := identity == "export.benchmark"
	%Title.text = {"linter.readiness": "Readiness", "export.benchmark": "Benchmark"}.get(identity, "Export Plan")
	export_button.visible = plan
	%ReadinessHeading.visible = plan
	for node: Control in [%PublishPanel, summary, %ReadinessPanel, recheck_button]: node.visible = not benchmark
	%BenchmarkPanel.visible = benchmark
	%Right.visible = plan and files.visible
	_present_route_result()


# Export Plan answers a blocked check with one line that points at Readiness;
# Readiness lists the records and, once ready, points on to the plan.
func _present_route_result() -> void:
	var plan := route_identity() == "export.export-plan"
	var blocked := _checked_revision >= 0 and not _plan_ready
	%DiagnosticsPanel.visible = plan and not blocked or _check_failed
	%BlockerRecords.visible = (not plan or blocked) and %BlockerRecords.count() > 0
	# Named record rows (a blocked plan lists them too) already say what the group bullet would repeat.
	blocker_groups.visible = (not plan or not blocked) and not %BlockerRecords.visible
	%OpenReadiness.visible = plan and blocked
	%GoToPlan.visible = route_identity() == "linter.readiness" and _plan_ready
	%ReadinessActions.visible = %OpenReadiness.visible or %GoToPlan.visible


func target() -> String:
	return _target


func checked_revision() -> int:
	return _checked_revision


func manifest_sha256() -> String:
	return _manifest_sha256


## A Rebuilt Enhanced scenario cannot run in Legacy Realmz, so Publish opens on
## the Rebuilt package until the author picks a target themselves.
func set_authoring_target(authoring_target: String) -> void:
	_authoring_target = authoring_target
	if not is_node_ready(): return
	var preferred := 1 if authoring_target == "rebuilt-enhanced" else 0
	if not _target_chosen and target_selector.selected != preferred:
		target_selector.select(preferred)
		_select_target(preferred, false)
	_update_target_note()


func set_developer_details_visible(open: bool) -> void:
	%DeveloperToggle.set_pressed_no_signal(open)
	%DeveloperToggle.text = ("▾" if open else "▸") + "  Developer details"
	%DeveloperBody.visible = open


func set_project_context(connected: bool, project_id: String, revision: int, library_root: String) -> void:
	_connected = connected
	%ProjectContext.text = "Project " + project_id if connected else "No project open"
	%ApplicationLibraryStatus.visible = library_root.strip_edges().is_empty()
	%ApplicationLibraryStatus.text = "Stock media library not configured · set it in Preferences"
	if not connected:
		show_unavailable("Open a persistent project to inspect publishing readiness.")
	else:
		target_selector.disabled = false
		recheck_button.disabled = false
		run_benchmark.disabled = false
		if _checked_revision >= 0 and revision != _checked_revision:
			invalidate("Project changed · Check again before publishing.")


func begin_check() -> void:
	_set_repair()
	_set_busy(true)
	_checking = true
	_check_failed = false
	recheck_button.text = "Cancel check"
	recheck_button.disabled = false
	_checked_revision = -1
	summary.text = "Checking the current %s plan…" % _target_label()
	readiness_status.text = "Checking %s readiness…" % _target_label()
	readiness_status.add_theme_color_override("font_color", Color("e5b567"))
	readiness_revision.text = "Waiting for the compiler plan."
	blocker_groups.text = ""
	%BlockerRecords.present([])
	_clear_files()
	diagnostics.text = "Checking the current project. No output is written."


func present_check(readiness: Dictionary, plan: Dictionary, _compiler: Dictionary) -> void:
	_checked_revision = int(readiness.get("revision", -1))
	_plan_ready = ProvidencePublishReadiness.is_ready(readiness) and not plan.is_empty()
	_set_busy(false)
	readiness_status.text = "%s is ready to publish." % _target_label() if _plan_ready else "%s cannot be published yet." % _target_label()
	if _plan_ready and ProvidencePublishReadiness.has_warnings(readiness): readiness_status.text = "%s is ready with %d warnings." % [_target_label(),int(readiness.get("warningCount",0))]
	readiness_status.add_theme_color_override("font_color", Color("e5b567") if _plan_ready and ProvidencePublishReadiness.has_warnings(readiness) else (Color("7dcaa2") if _plan_ready else Color("e58b7b")))
	readiness_revision.text = "Checked revision %d" % _checked_revision
	blocker_groups.text = _format_groups(readiness)
	var records: Array = [] if _plan_ready else Language.blocking_records(readiness)
	%BlockerRecords.present(records)
	if not _plan_ready and not records.is_empty():
		readiness_status.text = "%s is blocked by %d record%s." % [_target_label(), records.size(), "" if records.size() == 1 else "s"]
	if _plan_ready:
		present_page(plan)
		summary.text = "%s · ready" % _target_label()
		var previous := _target_output()
		diagnostics.text = (
			"Nothing published yet. Choose a new folder; existing output is never replaced."
			if previous.is_empty() else
			"[color=#7dcaa2]Previous successful output remains available.[/color]\n%s\nChoose a new destination to publish again." % previous
		)
		open_output.disabled = previous.is_empty()
		if _target == "stuffit":
			for warning: Variant in plan.get("warnings", []): diagnostics.text += "\n" + str(warning)
	else:
		summary.text = "%s · blocked" % _target_label()
		_clear_files()
		if Language.blocks_enhanced(readiness.get("groups", [])):
			diagnostics.text = "Choose Rebuilt package as the target to publish this scenario."
			_set_recovery("Publish Rebuilt Package Instead", "target:rebuilt")
		else:
			diagnostics.text = "Open each record listed under Readiness, fix it, then check again."
			_set_repair("linter.issues", "Open Issues")
	_present_route_result()


func present_page(plan: Dictionary) -> void:
	_trim_bytes = int(plan.get("trim", {}).get("preview", {}).get("removableBytes", 0))
	trim_notice.visible = trim_option.button_pressed and _target != "rebuilt"
	trim_notice.text = "Export will remove %d trailing Data EDCD bytes. Original bytes remain in the project." % _trim_bytes
	var page := plan.get("files", {}) as Dictionary
	_offset = int(page.get("offset", 0))
	_total = int(page.get("total", 0))
	if _target != "rebuilt":
		_required_directory_name = str(plan.get("requiredDirectoryName", "scenario-classic"))
		if _required_directory_name.is_empty(): _required_directory_name = "scenario-classic"
	_manifest_sha256 = str(plan.get("manifestSha256", ""))
	files.clear()
	_show_files(true)
	for value: Variant in page.get("items", []):
		var row := value as Dictionary
		var kind := str(row.get("family", "Preserved")) if _target == "classic" else str(row.get("kind", "document")).capitalize()
		files.add_item("%-34s  %-18s  %s" % [_abbreviate(str(row.get("path", ""))), kind, _format_bytes(int(row.get("bytes", 0)))])
		files.set_item_metadata(files.item_count - 1, str(row.get("path", "")))
	files_notice.text = "Native Realmz scenario files." if _target == "classic" else "Deterministic package contents."
	if _target == "stuffit": files_notice.text = "Native files with paired data and resource forks."
	files_meta.text = "%d files · %s" % [_total, _range_label()]
	_update_paging()
	if files.item_count > 0:
		files.select(0)
		_select_file(0)


func present_failure(message: String) -> void:
	_plan_ready = false
	_set_busy(false)
	readiness_status.text = "The %s check failed." % _target_label()
	readiness_revision.text = "No current plan · Check failed."
	summary.text = "The current export plan could not be checked."
	readiness_status.add_theme_color_override("font_color", Color("e58b7b"))
	diagnostics.text = "[color=#e58b7b]%s[/color]\nNo output was reported as created." % message
	_set_repair("linter.issues", "Open Issues")
	_check_failed = true
	_present_route_result()


func begin_publish() -> void:
	_set_repair()
	_set_busy(true)
	summary.text = "Publishing %s without replacing existing output…" % _target_label()
	diagnostics.text = "Publishing %s… The destination will not be overwritten." % _target_label()


func present_published(result: Dictionary) -> void:
	_set_recovery()
	_plan_ready = false
	_set_busy(false)
	_output_paths[_target] = str(result.get("directory", result.get("path", "")))
	var count := (result.get("files", []) as Array).size() if _target == "classic" else int(result.get("fileCount", 0))
	var warnings := result.get("warnings", []) as Array
	var warning_text := ""
	if not warnings.is_empty():
		var warning_lines: Array[String] = []
		for value: Variant in warnings.slice(0, 4): warning_lines.append(str(value.get("message", "Review this warning in Issues.")) if value is Dictionary else str(value))
		warning_text = "\n[color=#e5b567]Published with %d warning%s.[/color]\n%s" % [
			warnings.size(), "" if warnings.size() == 1 else "s", "\n".join(warning_lines)]
		_set_recovery("Review Warning", "route:linter.issues")
	for built: Variant in result.get("builtNativeFiles", []):
		if built is Dictionary: warning_text += "\n" + str(built.get("message", ""))
	diagnostics.text = "[color=#7dcaa2]Published %s successfully.[/color]%s\n%d files · revision %d\n%s" % [
		_target_label(), warning_text, count, int(result.get("revision", _checked_revision)), _target_output()]
	summary.text = "Published %s successfully." % _target_label()
	open_output.disabled = _target_output().is_empty()


func present_publish_failure(message: String, outcome_unknown: bool, repair_route := "", repair_label := "") -> void:
	_set_recovery()
	_plan_ready = not outcome_unknown and _checked_revision >= 0
	_set_busy(false)
	var consequence := " Reopen the project and inspect the destination before trying again." if outcome_unknown else " No successful output was reported."
	diagnostics.text = "[color=#e58b7b]Publish failed.[/color]\n%s%s" % [message, consequence]
	summary.text = "Publication could not be completed."
	open_output.disabled = _target_output().is_empty()
	if not outcome_unknown:
		if repair_route.is_empty(): _set_recovery("Choose Another Location…", "choose-location")
		else: _set_recovery(repair_label if not repair_label.is_empty() else "Open Issues", "route:" + repair_route)


func begin_page_load() -> void:
	_set_busy(true)
	files_meta.text = "%d files · Loading page…" % _total


func present_page_failure(message: String) -> void:
	_set_busy(false)
	files_meta.text = "%d files · %s" % [_total, _range_label()]
	diagnostics.text = "[color=#e58b7b]The file page could not be loaded.[/color]\n%s" % message


func begin_benchmark() -> void:
	_set_busy(true)
	benchmark_status.text = "Measuring the current revision…"


## Counts list only what the scenario has; a Rebuilt Enhanced scenario scripts
## through scenario actions, so it can honestly have no Classic Action Points.
func present_benchmark(result: Dictionary) -> void:
	_set_busy(false)
	var counts := result.get("counts", {}) as Dictionary
	var parts: Array[String] = []
	for entry in [["maps", "map"], ["mapTiles", "tile"], ["actionPoints", "Action Point"], ["extraActionPoints", "Extra Action Point"], ["extraCodes", "Extra Code"], ["references", "reference"]]:
		var value := int(counts.get(entry[0], 0))
		if value > 0: parts.append("%s %s%s" % [_format_count(value), entry[1], "" if value == 1 else "s"])
	benchmark_metrics.text = " · ".join(parts)
	benchmark_metrics.visible = not parts.is_empty()
	var milliseconds := int((result.get("timing", {}) as Dictionary).get("validationMs", 0))
	var errors := int(counts.get("errors", 0))
	benchmark_status.text = ("Passed · checks took %d ms" % milliseconds) if bool(result.get("ok", false)) else (
		"Failed: %d validation error%s · checks took %d ms" % [errors, "" if errors == 1 else "s", milliseconds] if errors > 0 else "Failed · checks took %d ms" % milliseconds)


func present_benchmark_failure(message: String) -> void:
	_set_busy(false)
	benchmark_status.text = "Failed: " + message


func invalidate(message: String) -> void:
	_set_repair()
	_checked_revision = -1
	_manifest_sha256 = ""
	_plan_ready = false
	_set_busy(false)
	open_output.disabled = _target_output().is_empty()
	readiness_status.text = message
	readiness_status.add_theme_color_override("font_color", Color("e5b567"))
	readiness_revision.text = "No current plan."
	_clear_files()
	_present_route_result()


func show_unavailable(message: String) -> void:
	_set_repair()
	_connected = false
	_output_paths = {"classic": "", "rebuilt": ""}
	summary.text = "No project open."
	invalidate(message)
	recheck_button.disabled = true
	run_benchmark.disabled = true
	_set_recovery("Open Project…", "open-project", "Import Scenario…", "import-scenario")


func show_unsaved() -> void:
	show_unavailable("Save this project before publishing Classic output.")
	summary.text = "Save required before export."
	_set_recovery("Save Project As…", "save-as", "Cancel", "cancel")


func show_unapplied() -> void:
	invalidate("Apply or discard editor changes before publishing.")
	summary.text = "One editor has unapplied changes."
	_set_recovery("Return to Editor", "return-editor", "Cancel", "cancel")


func focus_route(identity: String) -> void:
	match identity:
		"linter.readiness": recheck_button.grab_focus()
		"export.benchmark": run_benchmark.grab_focus()
		_: (target_selector if export_button.disabled else export_button).grab_focus()


func choose_destination() -> void:
	if _target == "classic":
		classic_parent_picker.popup_centered_ratio(0.72)
	elif _target == "stuffit":
		stuffit_archive_picker.current_file = _required_directory_name + ".sit"
		stuffit_archive_picker.popup_centered_ratio(0.72)
	else:
		rebuilt_package_picker.popup_centered_ratio(0.72)


# An authoring-target change switches quietly: the route's own reload checks the
# new target, so three publish pages never start concurrent checks.
func _select_target(index: int, announce := true) -> void:
	_target = ["classic", "rebuilt", "stuffit"][index]
	reset_trim()
	trim_option.visible = _target != "rebuilt"
	_update_target_labels()
	_offset = 0
	invalidate("Target changed · Check %s again." % _target_label())
	_update_target_note()
	if announce: target_changed.emit(_target)


func _update_target_note() -> void:
	var classic := _target != "rebuilt"
	%TargetNote.visible = classic and _authoring_target == "rebuilt-enhanced"
	%TargetNote.text = "Legacy Realmz is not available for this scenario. " + Language.ENHANCED_FEATURES + " Choose Rebuilt package to publish it."


func _set_busy(busy: bool) -> void:
	_checking = false
	recheck_button.text = "Check again"
	_busy = busy
	trim_option.disabled = busy or not _connected
	target_selector.disabled = busy or not _connected
	recheck_button.disabled = busy or not _connected
	run_benchmark.disabled = busy or not _connected
	export_button.disabled = busy or not _plan_ready
	previous_page.disabled = busy or _offset <= 0
	next_page.disabled = busy or _offset + page_size >= _total
	go_to_page.disabled = busy or _total <= page_size


func reset_trim() -> void:
	trim_option.set_pressed_no_signal(false)
	_trim_acknowledged = false
	trim_notice.hide()
	trim_confirmation.hide()


func trim_parameters(publishing := false) -> Dictionary:
	if _target == "rebuilt" or not trim_option.button_pressed: return {}
	var params := {"trimExtraCodeTail": true}
	if publishing:
		params.merge({"acknowledgeTrim": _trim_acknowledged, "manifestSha256": _manifest_sha256})
	return params


func _request_export() -> void:
	if _target != "rebuilt" and trim_option.button_pressed:
		trim_confirmation.dialog_text = "Remove %d trailing bytes from Data EDCD in the exported copy?\n\nThe export will no longer preserve every original byte. The project and retained source remain unchanged. No interior records will move." % _trim_bytes
		trim_confirmation.popup_centered(Vector2i(640, 210))
	else:
		publish_requested.emit(_target)


func _clear_files() -> void:
	_offset = 0
	_total = 0
	files.clear()
	files_notice.text = "Files appear here once %s passes its check." % _target_label()
	selected_path.text = ""
	_show_files(false)
	_update_paging()


# Without a plan the panel holds one sentence instead of an empty list and pager.
func _show_files(shown: bool) -> void:
	for control: Control in [files_meta, files, selected_path]: control.visible = shown
	files_notice.visible = not shown or _target == "stuffit"
	# The plan column appears only once a plan lists files; until then Readiness owns the width.
	%Right.visible = shown and route_identity() == "export.export-plan"


func _update_paging() -> void:
	var pages := maxi(1, ceili(float(_total) / page_size))
	var current := mini(pages, _offset / page_size + 1)
	page_number.text = str(current)
	page_count.text = "of %d" % pages
	previous_page.disabled = _busy or _offset <= 0
	next_page.disabled = _busy or _offset + page_size >= _total
	go_to_page.disabled = _busy or _total <= page_size
	%Paging.visible = _total > page_size


func _request_page_number() -> void:
	var pages := maxi(1, ceili(float(_total) / page_size))
	var requested := int(page_number.text)
	if requested < 1 or requested > pages:
		page_number.text = str(mini(pages, _offset / page_size + 1))
		return
	page_requested.emit((requested - 1) * page_size)


func _select_file(index: int) -> void:
	selected_path.text = str(files.get_item_metadata(index)) if index >= 0 and index < files.item_count else ""


func _classic_parent_selected(parent: String) -> void:
	destination_selected.emit("classic", parent.path_join(_required_directory_name))


func _rebuilt_path_selected(path: String) -> void:
	var output := path if path.to_lower().ends_with(".realmz2") else path + ".realmz2"
	destination_selected.emit("rebuilt", output)


func _stuffit_path_selected(path: String) -> void:
	var output := path if path.to_lower().ends_with(".sit") else path + ".sit"
	destination_selected.emit("stuffit", output)


func _open_output() -> void:
	if not _target_output().is_empty(): OS.shell_show_in_file_manager(_target_output())


func _set_repair(route := "", label := "") -> void:
	if route.is_empty(): _set_recovery()
	else: _set_recovery(label if not label.is_empty() else "Open Issues", "route:" + route)


func _set_recovery(primary_label := "", primary_action := "", secondary_label := "", secondary_action := "") -> void:
	_recovery_action = primary_action
	_secondary_action = secondary_action
	repair_issue.visible = not primary_action.is_empty()
	secondary_recovery.visible = not secondary_action.is_empty()
	if not primary_label.is_empty(): repair_issue.text = primary_label
	if not secondary_label.is_empty(): secondary_recovery.text = secondary_label


func _request_recovery(action: String) -> void:
	if action.begins_with("route:"): route_requested.emit(action.trim_prefix("route:"))
	elif action == "target:rebuilt":
		_target_chosen = true
		target_selector.select(1)
		_select_target(1)
	elif not action.is_empty(): recovery_requested.emit(action)


func _target_output() -> String:
	return str(_output_paths.get(_target, ""))


func _update_target_labels() -> void:
	export_button.text = "Publish Legacy Realmz Folder…" if _target == "classic" else "Publish Rebuilt Package…"
	if _target == "stuffit": export_button.text = "Publish StuffIt Archive…"


func _target_label() -> String:
	if _target == "stuffit": return "Legacy Realmz archive"
	return "Legacy Realmz" if _target == "classic" else "Rebuilt"


func _format_groups(readiness: Dictionary) -> String:
	var groups := readiness.get("groups", []) as Array
	%BlockerCodes.text = Language.codes_text(groups)
	var blockers := "No blockers." if groups.is_empty() else Language.plain_text(groups)
	var warnings := ProvidencePublishReadiness.warning_text(readiness)
	return blockers + ("\n\n" + warnings if not warnings.is_empty() else "")


func _range_label() -> String:
	if _total == 0: return "All files shown"
	return "%d–%d shown" % [_offset + 1, mini(_total, _offset + page_size)]


func _abbreviate(path: String) -> String:
	return path if path.length() <= 34 else path.left(15) + "…" + path.right(16)


func _format_bytes(value: int) -> String:
	return "%s bytes" % _format_count(value)


func _format_count(value: int) -> String:
	var source := str(value)
	var output := ""
	while source.length() > 3:
		output = ",%s%s" % [source.right(3), output]
		source = source.left(source.length() - 3)
	return source + output
