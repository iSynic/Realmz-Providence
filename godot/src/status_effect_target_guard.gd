extends RefCounted
## The Classic Compatible explanation shown in place of Status Effect authoring:
## what each authoring target allows, and the reversible switch to Rebuilt Enhanced.

const CLASSIC := [
	"✓  Exports to original Classic Realmz folders and Rebuilt",
	"✓  Uses built-in Classic conditions, spells, items, and monsters",
	"×  Custom Status Effects & Shapeshift Forms stay locked",
	"×  Spell, Item, and Monster Script Hooks stay hidden",
]
const ENHANCED := [
	"✓  Author custom Buffs, Debuffs, Forms & Inherited Traits",
	"✓  Attach Script Hooks to Spells, Items, and Monsters (incl. Boss AI)",
	"✓  Unlock all 34 Scenario Action commands (Actors, Effects, Companions)",
	"!  Classic folder export pauses while targeting Rebuilt Enhanced (publishes to .realmz2)",
	"✓  Reversible: undo immediately or switch back after clearing records",
]


static func build(keep_classic: Callable, switch_target: Callable) -> PanelContainer:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(780, 0)
	card.theme_type_variation = &"ItemEquipmentPanel"
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	card.add_child(body)
	body.add_child(_label("CLASSIC COMPATIBLE PROJECT", &"ItemEquipmentHeading"))
	body.add_child(_label("Status Effects, Forms & Script Hooks require Rebuilt Enhanced", &"ItemTitle"))
	body.add_child(_label("This scenario targets Classic Compatible so it can export back to original Realmz scenario folders without changes.", &"RuleMuted"))
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 14)
	body.add_child(columns)
	columns.add_child(_column("Classic Compatible · current target", CLASSIC))
	columns.add_child(_column("Rebuilt Enhanced", ENHANCED))
	var actions := HBoxContainer.new()
	body.add_child(actions)
	var note := _label("Imported Classic scenario data is never modified or deleted.", &"RuleMuted")
	note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(note)
	var keep := Button.new()
	keep.text = "Keep Classic Compatible"
	keep.pressed.connect(keep_classic)
	actions.add_child(keep)
	var switch := Button.new()
	switch.text = "Switch to Rebuilt Enhanced…"
	switch.theme_type_variation = &"RulePrimary"
	switch.pressed.connect(switch_target)
	actions.add_child(switch)
	return card


static func _column(heading: String, lines: Array) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.theme_type_variation = &"ItemThumbnail"
	var column := VBoxContainer.new()
	panel.add_child(column)
	column.add_child(_label(heading, &"ItemHeading"))
	column.add_child(HSeparator.new())
	for line in lines: column.add_child(_label(str(line), &"RuleNotice" if str(line).begins_with("!") else &""))
	return panel


static func _label(text: String, variation: StringName) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.theme_type_variation = variation
	return label
