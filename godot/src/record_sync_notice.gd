class_name ProvidenceRecordSyncNotice
extends PanelContainer
## The document footer shared by every record workbench for another client's
## change to the record it shows. A stale draft keeps a persistent warning with
## Reopen until it is discarded (the workbench's own Revert stays available); a
## clean record refreshed in place gets a brief note naming it. The record sync
## owns the state; this only presents it and reports the author's choice.
##
## A stale draft's own Apply would only be refused, so the Apply controls of
## every editor holding one stay disabled here, for every workbench at once.
## Workbenches re-evaluate their buttons freely; the hold is reasserted each
## frame and released with the draft, whose discard leaves nothing to apply.

signal reopen_requested

const NOTE_SECONDS := 6.0
const NOTE_COLOR := Color("9eb6ce")
const WARNING_COLOR := Color("e7b964")

var _sync: ProvidenceRecordSync
var _note_left := 0.0
var _elapsed := 0.0
var _held: Array = []


func _ready() -> void:
	%Reopen.pressed.connect(reopen_requested.emit)


func bind(sync: ProvidenceRecordSync) -> void:
	_sync = sync
	_sync.changed.connect(present)


## A quiet note for a clean record refreshed in place.
func note(text: String) -> void:
	_note_left = NOTE_SECONDS
	_show(text, NOTE_COLOR, false)


func present() -> void:
	_held = _apply_controls(_sync.stale_editors()) if _sync != null else []
	_hold_apply()
	if _sync != null and _sync.current_is_stale():
		_note_left = 0.0
		_show(ProvidenceRecordSync.WARNING, WARNING_COLOR, true)
	elif _note_left <= 0.0:
		visible = false


func is_warning() -> bool:
	return visible and %Reopen.visible


func _process(delta: float) -> void:
	# The current editor changes with tabs and windows; re-check it a few times a second.
	_hold_apply()
	_note_left = maxf(0.0, _note_left - delta)
	_elapsed += delta
	if _elapsed < 0.25: return
	_elapsed = 0.0
	present()


func _show(text: String, color: Color, warning: bool) -> void:
	%Message.text = text
	%Message.add_theme_color_override("font_color", color)
	%Reopen.visible = warning
	visible = true


func _hold_apply() -> void:
	for button: Variant in _held:
		if is_instance_valid(button): button.disabled = true


static func _apply_controls(editors: Array) -> Array:
	var controls: Array = []
	for editor: Control in editors:
		for button: Button in editor.find_children("*", "Button", true, false):
			if button.name.begins_with("Apply") or button.name.begins_with("Commit") or button.text.begins_with("Apply"): controls.append(button)
	return controls
