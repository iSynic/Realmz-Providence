extends SceneTree

# Another native client edits records open in the real shell through a real
# shared host. A clean record refreshes in place with a note naming it; a dirty
# draft keeps a footer warning, its workbench Apply and the shell's stay
# disabled, and Reopen loads the other edit (Strings and Treasure). An edit to
# a different record leaves the draft alone and the draft still applies, both
# after the shell caught up and when the shell had not yet seen that edit.

var _shell: Control
var _other: ProvidenceNativeBridge
var _notice: ProvidenceRecordSyncNotice


func _initialize() -> void: _run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not args[0].get_base_dir().get_file().begins_with("providence-ui-"):
		push_error("Expected one isolated providence-ui-* project path")
		quit(1)
		return
	var project: String = args[0]
	var root_dir := project.get_base_dir()
	DirAccess.make_dir_recursive_absolute(root_dir)
	OS.set_environment("PROVIDENCE_PROJECT_PATH", "")
	OS.set_environment("PROVIDENCE_SHARED_SESSION", "1")
	root.gui_embed_subwindows = true
	_other = ProvidenceNativeBridge.new(root_dir.path_join("other.cfg"))
	_require(_other.create_project("record-sync", project), "Could not create the shared project")
	for id in [1, 2]:
		_require(_other.request("message.create", {"expectedRevision": _revision(), "nativeId": id, "text": "Message %d" % id}), "Could not seed a message")
	_require(_other.request("treasure.create", {"expectedRevision": _revision(), "nativeId": 1}), "Could not seed a treasure")
	await _open_shell(project, root_dir)
	await _check_clean_refresh()
	await _check_untouched_draft()
	await _check_unseen_change()
	await _check_stale_draft()
	await _check_stale_treasure()
	_shell._draft_apply.discard()
	_shell._close_project()
	_other.stop()
	_shell.queue_free()
	await process_frame
	print("PROVIDENCE_RECORD_SYNC_OK clean-refresh-note untouched-draft-applies unseen-change-applies stale-warning apply-disabled reopen treasure")
	quit()


func _open_shell(project: String, root_dir: String) -> void:
	_shell = load("res://src/editor_shell.tscn").instantiate()
	root.add_child(_shell)
	if not _shell.startup_presentable: await _shell.startup_completed
	_shell._bridge.stop()
	_shell._bridge = ProvidenceNativeBridge.new(root_dir.path_join("shell.cfg"))
	var opened: Dictionary = _shell._bridge.start_project(project)
	_require(opened, "The shell could not join the shared project")
	_require(await _shell._activate_session(opened), "The shell could not activate the session")
	await _idle()
	await _shell._navigation.select_route("text.messages")
	await _shell._strings.open_native(1)
	_notice = _shell.get_node("%RecordSyncNotice")
	_check(_shell._strings.selected_identity() == "message:1", "Message 1 did not open")


func _check_clean_refresh() -> void:
	_edit_elsewhere(1, "Changed elsewhere")
	_check(await _until(func(): return _shell._strings.draft_text() == "Changed elsewhere"), "A clean record did not refresh in place")
	_check(await _until(func(): return _notice.visible), "The refresh was not named")
	_check(not _notice.is_warning() and _notice.get_node("%Message").text.contains("Message 1"), "The refresh note did not name Message 1: " + _notice.get_node("%Message").text)


func _check_untouched_draft() -> void:
	_draft("Local edit to an untouched record")
	var revision := _edit_elsewhere(2, "Second message changed elsewhere")
	_check(await _until(func(): return _shell._collaboration._checked_revision == revision), "The draft never checked the other change")
	await _idle()
	_check(not _notice.is_warning() and not _shell._collaboration.record_sync.current_is_stale(), "A change to another record warned about this draft")
	_check(_shell._strings.draft_text() == "Local edit to an untouched record", "An unrelated change replaced the draft")
	_check(int(_shell._session_view.revision) == revision, "The editor kept an old revision while the draft stayed")
	_check(await _until(func(): return not _shell._strings.get_node("%ApplyString").disabled), "Apply was disabled for a current draft")
	await _apply_draft(true)
	_check(_text_elsewhere(1) == "Local edit to an untouched record", "The draft was not applied")
	_check(await _until(func(): return not _shell._collaboration._views_behind), "The views did not refresh after the draft applied")


## The shell has not polled when the other edit lands, so its draft is sent from
## an older revision; the session accepts it and the shell then checks the skipped change.
func _check_unseen_change() -> void:
	_draft("Draft sent before the shell saw another edit")
	_shell._collaboration.process_mode = Node.PROCESS_MODE_DISABLED
	var revision := _edit_elsewhere(2, "Unseen second message")
	await _apply_draft(true)
	_check(_text_elsewhere(1) == "Draft sent before the shell saw another edit" and _text_elsewhere(2) == "Unseen second message", "The draft and the other edit did not both land")
	_check(_shell._collaboration.record_sync.has_missed(), "The skipped change was not noticed")
	_shell._collaboration.process_mode = Node.PROCESS_MODE_INHERIT
	_check(await _until(func(): return not _shell._collaboration.record_sync.has_missed() and int(_shell._session_view.revision) == revision + 1), "The shell did not check the skipped change")
	await _idle()
	_check(not _notice.is_warning(), "The shell's own applied edit warned as another client's")


func _check_stale_draft() -> void:
	_draft("Local edit that would overwrite")
	_edit_elsewhere(1, "Changed again elsewhere")
	_check(await _until(func(): return _notice.is_warning()), "A stale draft showed no footer warning")
	_check(_notice.get_node("%Message").text == ProvidenceRecordSync.WARNING, "The warning text changed")
	_check(_shell._strings.draft_text() == "Local edit that would overwrite", "The stale draft was replaced")
	_shell._commands.refresh()
	_check(_shell._command_bar.commit_button.disabled, "Apply stayed enabled for a stale draft")
	await _check_held(_shell._strings.get_node("%ApplyString"), "Strings")
	var applied := await _apply_draft(false)
	_check(str(applied.get("error", "")).contains("changed by another client"), "A stale draft applied: " + str(applied))
	_check(_text_elsewhere(1) == "Changed again elsewhere", "The other client's edit was overwritten")
	await _shell._collaboration.reopen_current()
	await _idle()
	_check(_shell._strings.draft_text() == "Changed again elsewhere", "Reopen did not load the other edit")
	_check(not _shell._draft_apply.has_any_draft() and not _notice.is_warning(), "Reopen left the draft or warning")


func _check_stale_treasure() -> void:
	await _shell._navigation.select_route("economy.treasure")
	await _idle()
	var opened: Dictionary = await _shell._workbenches.treasure_commands.open_native_id(1)
	_check(opened.get("ok", false), "Treasure 1 did not open: " + str(opened))
	await _idle()
	var view: Control = _shell._workbenches.treasure
	var gold: LineEdit = view.get_node("%Gold")
	gold.text = "75"
	gold.text_changed.emit(gold.text)
	_check(_shell._draft_apply.has_any_draft(), "Typing did not create a Treasure draft")
	for frame in 20: await process_frame
	var current: Dictionary = _other.request("treasure.open", {"nativeId": 1}).get("result", {}).get("treasure", {})
	current.gold = 40
	_require(_other.request("treasure.update", {"expectedRevision": _revision(), "treasure": current}), "The other client could not edit the treasure")
	_check(await _until(func(): return _notice.is_warning()), "A stale Treasure draft showed no footer warning")
	await _check_held(view.find_child("ApplyTreasure", true, false), "Treasure")
	await _shell._collaboration.reopen_current()
	await _idle()
	_check(await _until(func(): return gold.text == "40"), "Reopen did not load the other Treasure edit: " + gold.text)
	_check(not _shell._draft_apply.has_any_draft() and not _notice.is_warning(), "Reopen left the Treasure draft or warning")


## A workbench re-evaluating its own Apply cannot enable it for a stale draft.
func _check_held(apply: Button, family: String) -> void:
	await process_frame
	_check(apply.disabled, "%s Apply stayed enabled for a stale draft" % family)
	apply.disabled = false
	await process_frame
	_check(apply.disabled, "%s Apply was enabled again for a stale draft" % family)


## Apply waits its turn while the shell checks the connected session.
func _apply_draft(expect_ok: bool) -> Dictionary:
	var applied: Dictionary = {"busy": true}
	while applied.get("busy", false):
		await _shell._operations.wait_until_idle()
		applied = await _shell._draft_apply.commit()
	_check(applied.get("ok", false) == expect_ok, "Apply returned " + str(applied))
	await _idle()
	return applied


func _draft(text: String) -> void:
	_shell._strings._message_editor.text = text
	_shell._strings._message_editor.text_changed.emit()
	_check(_shell._draft_apply.has_any_draft(), "Typing did not create a draft")
	# Let the shell sample the draft against the revision it shows.
	for frame in 20: await process_frame


func _edit_elsewhere(id: int, text: String) -> int:
	_require(_other.request("message.update", {"expectedRevision": _revision(), "identity": "message:%d" % id, "text": text}), "The other client could not edit")
	return _revision()


func _text_elsewhere(id: int) -> String:
	var opened := _other.request("message.open", {"nativeId": id})
	return str(opened.get("result", {}).get("message", {}).get("text", ""))


func _revision() -> int:
	return int(_other.request("session.describe").get("result", {}).get("revision", -1))


func _until(condition: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 20000
	while Time.get_ticks_msec() < deadline:
		if condition.call(): return true
		await process_frame
	return false


func _idle() -> void:
	for frame in 3: await process_frame
	await _shell._operations.wait_until_idle()


func _require(response: Dictionary, message: String) -> void:
	if not response.get("ok", false): _fail("%s: %s" % [message, response.get("error", "")])


func _check(condition: bool, message: String) -> void:
	if not condition: _fail(message)


func _fail(message: String) -> void:
	push_error(message)
	quit(1)
