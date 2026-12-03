@tool
extends "res://src/player_scenario_theme.gd"

# Player Maps shares the Scenario control styling but follows the workbench
# grammar's sans body text; monospace stays for codes the scene asks for.
const SANS := ["Source Sans 3", "Segoe UI Variable Text", "Segoe UI", "Arial"]
const FONTS := preload("res://theme/control_fonts.gd")


func _rebuild() -> void:
	if not ITEM_COLORS.has(mode): return
	super._rebuild()
	set_block_signals(true)
	default_font = FONTS.get_font(PackedStringArray(SANS))
	var bold := FONTS.get_font(PackedStringArray(SANS), 600)
	for variation in ["ItemHeading", "ItemTitle", "ItemName", "ItemFieldLabel"]:
		set_font("font", variation, bold)
	set_font_size("font_size", "ItemTitle", 18)
	set_font_size("font_size", "ItemFieldLabel", 12)
	# One blue family accent for headings; the record title stays neutral.
	var c: Array = ITEM_COLORS[mode].map(func(hex: String): return Color(hex))
	set_color("font_color", "ScenarioTitle", c[3])
	set_color("font_color", "ScenarioHeading", c[6])
	add_primary_action("ScenarioPrimary", 5)
	set_block_signals(false)
	emit_changed()
