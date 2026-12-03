class_name ProvidenceEncounterEmptyState
extends PanelContainer
## Replaces an encounter document while no record is open. It says what the
## record type is for, offers its create action, and in a Rebuilt Enhanced
## project points to Scenario Actions, where that project's story logic lives.
## `covers` names the document controls (header, body, footer) it stands in for.

signal create_requested
signal scenario_actions_requested

const PURPOSE := {
	"simple": "A Simple Encounter shows a prompt and up to four responses. Each response runs one of four result programs of up to eight steps.",
	"complex": "A Complex Encounter tests what the party does: physical actions, spells, items, a typed word or a Rogue action. Each test runs one of four result programs.",
	"rogue": "A Rogue Encounter offers Thief actions such as Detect Trap and Pick Lock from a Complex Encounter, with trap and lock settings. Each outcome returns a result number to the calling Complex Encounter.",
	"timed": "A Timed Encounter is checked at midnight. When its day, chance, item, quest and location requirements are met it runs an Extra Action Point.",
}
const ENHANCED := {
	"simple": "Story logic in this project lives in Scenario Actions. Each Simple Encounter result can run a Scenario Actions timeline.",
	"complex": "Story logic in this project lives in Scenario Actions. Each Complex Encounter result can run a Scenario Actions timeline.",
	"rogue": "Results return to the calling Complex Encounter; open it to run Scenario Actions.",
	"timed": "Timed Encounters run an Extra Action Point at midnight; in this project, story logic lives in Scenario Actions.",
}

@export var kind := "simple"
@export var covers: Array[NodePath] = []
var enhanced := false:
	set(value):
		enhanced = value
		if is_node_ready(): %EnhancedRow.visible = value


func _ready() -> void:
	%CreateEncounter.pressed.connect(create_requested.emit)
	%OpenScenarioActions.pressed.connect(scenario_actions_requested.emit)
	%Purpose.text = PURPOSE.get(kind, "")
	%EnhancedText.text = ENHANCED.get(kind, "")
	%CreateEncounter.text = "New %s Encounter" % kind.capitalize()
	%EnhancedRow.visible = enhanced


## Shows the panel in place of `covers`. `total` counts every record of this kind;
## `query` is the active list filter, if any.
func present(total: int, query: String, session_available: bool) -> void:
	var label := kind.capitalize()
	if not session_available:
		%Title.text = "Open a project to author %s Encounters" % label
	elif total == 0:
		%Title.text = "No %s Encounters yet" % label
	elif not query.strip_edges().is_empty():
		%Title.text = "No %s Encounter matches \"%s\"" % [label, query.strip_edges()]
	else:
		%Title.text = "Select a %s Encounter from the list" % label
	%CreateEncounter.disabled = not session_available
	_set_shown(true)


func dismiss() -> void: _set_shown(false)


func _set_shown(shown: bool) -> void:
	visible = shown
	for path in covers:
		var target := get_node_or_null(path) as Control
		if target != null: target.visible = not shown
