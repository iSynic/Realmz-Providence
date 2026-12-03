@tool
extends "res://theme/scenario_control_theme.gd"

# Maps workbenches follow the workbench grammar: sans body text, an 18 px sans
# document title, 12 px accent section headings, and monospace only for codes.
const SANS := ["Source Sans 3", "Segoe UI Variable Text", "Segoe UI", "Arial"]
const SECTION_COLORS := {
	"dark": ["8cc4f2", "edf4fb"],
	"light": ["005fa8", "1a211f"],
	"high-contrast": ["7ad7ff", "ffffff"],
}
const FONTS := preload("res://theme/control_fonts.gd")


func _rebuild() -> void:
	if not SECTION_COLORS.has(mode): return
	set_block_signals(true)
	super._rebuild()
	default_font = FONTS.get_font(PackedStringArray(SANS))
	var section := Color(SECTION_COLORS[mode][0])
	for variation in ["WorldHeading", "WorldUsesHeading"]:
		set_type_variation(variation, "Label")
		set_font("font", variation, FONTS.get_font(PackedStringArray(SANS), 600))
		set_color("font_color", variation, section)
		set_font_size("font_size", variation, 12)
	set_type_variation("WorldTitle", "Label")
	set_font("font", "WorldTitle", FONTS.get_font(PackedStringArray(SANS), 600))
	set_color("font_color", "WorldTitle", Color(SECTION_COLORS[mode][1]))
	set_font_size("font_size", "WorldTitle", 18)
	set_type_variation("WorldHint", "Label")
	set_color("font_color", "WorldHint", Color(PALETTES[mode][4]))
	set_font_size("font_size", "WorldHint", 12)
	set_type_variation("WorldCode", "Label")
	set_font("font", "WorldCode", FONTS.get_font(PackedStringArray(["JetBrains Mono", "Cascadia Mono", "Consolas"])))
	set_type_variation("WorldSection", "PanelContainer")
	var palette: Array = PALETTES[mode].map(func(value): return Color(value))
	set_stylebox("panel", "WorldSection", make_panel_style(palette[0], palette[2], 1, 8.5, 12))
	set_stylebox("panel", "PopupPanel", make_panel_style(palette[0], palette[2], 1, 0, 0))
	# A checked box reads as on at a glance: accent row and mark; only disabled dims.
	set_stylebox("pressed", "CheckBox", make_panel_style(palette[8], palette[6], 1, 5.5))
	set_stylebox("hover_pressed", "CheckBox", make_panel_style(palette[8], palette[6], 1, 5.5))
	set_color("checkbox_checked_color", "CheckBox", palette[6])
	set_color("checkbox_unchecked_color", "CheckBox", palette[4])
	# An unchecked box keeps a visible outline on dark rows; the stock icon is a faint fill.
	for state in ["unchecked", "unchecked_disabled"]: set_icon(state, "CheckBox", _outlined_box())
	set_color("font_pressed_color", "CheckBox", palette[3])
	_add_primary_and_readout(palette)
	set_block_signals(false)
	emit_changed()


# WorldPrimary marks the one action that applies a route's draft, in the shared primary
# action palette. WorldReadout is a borderless filled value, such as the zoom level, that
# cannot read as a button.
func _add_primary_and_readout(palette: Array) -> void:
	var padding := 5.5 if density == "compact" else 8.5
	add_primary_action("WorldPrimary", padding)
	set_type_variation("WorldReadout", "Label")
	set_stylebox("normal", "WorldReadout", make_panel_style(palette[1], palette[1], 0, padding - 2.5, 6))


static func _outlined_box() -> ImageTexture:
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	image.fill(Color(1, 1, 1, 0))
	image.fill_rect(Rect2i(2, 2, 12, 12), Color(1, 1, 1, 0.08))
	for index in range(2, 14):
		for point: Vector2i in [Vector2i(index, 2), Vector2i(index, 13), Vector2i(2, index), Vector2i(13, index)]: image.set_pixelv(point, Color.WHITE)
	return ImageTexture.create_from_image(image)
