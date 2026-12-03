extends VBoxContainer

signal source_requested(source: String)
signal configure_requested
const SOURCES := ["authoring", "selected", "scenario", "application"]
const SUMMARIES := ["Custom records replace standard ones.", "The table Castle selects.", "This scenario's retained table.", "Application reference, read-only."]
var _source := "authoring"

func _ready() -> void:
	# Short labels fit the sidebar; each option explains itself on hover.
	var options := [["Standard + custom", "The standard table with this scenario's custom records"],
		["Castle selection", "The rule table Castle selects for this scenario"],
		["Scenario table", "The rule table retained in this scenario's files"],
		["Application", "The application's reference rule table"]]
	for option in options:
		%SourceChoice.add_item(option[0])
		%SourceChoice.set_item_tooltip(%SourceChoice.item_count - 1, option[1])
	%SourceChoice.item_selected.connect(func(index: int):
		%SourceChoice.select(SOURCES.find(_source))
		if SOURCES[index] != _source: source_requested.emit(SOURCES[index]))
	%ConfigureSources.pressed.connect(configure_requested.emit)

func set_source(source: String) -> void:
	_source = source if source in SOURCES else "selected"
	%SourceChoice.select(SOURCES.find(_source))

func show_context(context: Dictionary) -> void:
	# One complete short phrase in the sidebar; the full explanation stays one hover away.
	# A prominent notice (a switch the author did not choose) is shown whole.
	var notice := str(context.get("notice", ""))
	var prominent := bool(context.get("prominent", false))
	%SourceNotice.text = notice if prominent else SUMMARIES[SOURCES.find(_source)] if not notice.is_empty() else ""
	%SourceNotice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if prominent else TextServer.AUTOWRAP_OFF
	%SourceNotice.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING if prominent else TextServer.OVERRUN_TRIM_ELLIPSIS
	%SourceNotice.theme_type_variation = &"RuleNotice" if prominent else &"RuleMuted"
	%SourceNotice.tooltip_text = notice
	%SourceChoice.tooltip_text = "Which rule table this list shows" + ("\n\n" + notice if not notice.is_empty() else "")
	%SourceNotice.visible = not notice.is_empty()

func set_locked(locked: bool) -> void:
	%SourceChoice.disabled = locked
	%ConfigureSources.disabled = locked
