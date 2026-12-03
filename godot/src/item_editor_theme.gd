@tool
extends "res://src/item_theme.gd"

# Items-only grammar type system: sans labels and titles, mono reserved for typed values.
# Races and Castes keep the shared item_theme.gd.

const SANS := ["Source Sans 3", "Segoe UI Variable Text", "Segoe UI", "Arial"]
const MONO := ["JetBrains Mono", "Cascadia Mono", "Consolas"]
const SECTION_ROLES := ["Equipment", "Damage", "Special", "Restrictions", "Uses"]


func _rebuild() -> void:
	if not ITEM_COLORS.has(mode): return
	super._rebuild()
	set_block_signals(true)
	var fonts := preload("res://theme/control_fonts.gd")
	var c: Array = ITEM_COLORS[mode].map(func(hex: String): return Color(hex))
	var sans := fonts.get_font(PackedStringArray(SANS))
	var semibold := fonts.get_font(PackedStringArray(SANS), 600)
	var mono := fonts.get_font(PackedStringArray(MONO))
	default_font = sans
	# Text values are sans; numeric spin values use ItemNumber (mono).
	for type in ["LineEdit", "TextEdit"]:
		set_font("font", type, sans)
	set_type_variation("ItemNumber", "LineEdit")
	set_font("font", "ItemNumber", mono)
	for type in ["LineEdit", "TextEdit"]:
		set_stylebox("read_only", type, make_panel_style(Color(c[1], 0.35), Color(c[5], 0.55), 1, 5, 7))
		set_color("font_uneditable_color" if type == "LineEdit" else "font_readonly_color", type, Color(c[3], 0.58))
	set_color("font_uneditable_color", "ItemNumber", Color(c[3], 0.58))
	for variation in ["ItemHeading", "ItemTitle", "ItemName", "ItemFieldLabel"]:
		set_font("font", variation, semibold)
	set_font_size("font_size", "ItemHeading", 12)
	set_font_size("font_size", "ItemTitle", 18)
	set_font_size("font_size", "ItemFieldLabel", 12)
	set_font_size("font_size", "ItemContext", 12)
	set_color("font_color", "ItemFieldLabel", c[4])
	# Items keeps one heading style; section panels still carry their tint.
	for role in SECTION_ROLES:
		set_color("font_color", "Item%sHeading" % role, get_color("font_color", "ItemHeading"))
	set_font("font", "ItemId", mono)
	# Read-only stock records: disabled buttons drop their fill so they cannot pass for actions.
	set_stylebox("disabled", "Button", make_panel_style(c[0], c[5], 1, 5, 8))
	set_color("font_disabled_color", "Button", Color(c[4], 0.55))
	var flat := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		set_stylebox(state, "CheckBox", flat)
	for state in ["checked", "unchecked"]:
		var icon: Texture2D = load("res://theme/policy_%s.svg" % state)
		set_icon(state, "CheckBox", icon)
		set_icon(state + "_disabled", "CheckBox", icon)
	set_color("checkbox_checked_color", "CheckBox", c[6])
	set_color("checkbox_unchecked_color", "CheckBox", c[4])
	set_color("icon_disabled_color", "CheckBox", c[4])
	set_type_variation("ItemPrimary", "Button")
	set_font("font", "ItemPrimary", semibold)
	set_stylebox("normal", "ItemPrimary", make_panel_style(c[7], c[6], 1, 5, 8))
	set_stylebox("hover", "ItemPrimary", make_panel_style(c[7].lightened(0.08), c[6], 1, 5, 8))
	set_stylebox("pressed", "ItemPrimary", make_panel_style(c[7].lightened(0.08), c[6], 1, 5, 8))
	set_color("font_color", "ItemPrimary", c[3])
	_selected_row_style(c)
	set_block_signals(false)
	emit_changed()


# The family's one selected-row grammar: a filled background with a 2 px left accent.
func _selected_row_style(c: Array) -> void:
	var selected := StyleBoxFlat.new()
	selected.bg_color = c[7]
	selected.border_color = c[6]
	selected.border_width_left = 2
	selected.set_content_margin_all(4)
	set_stylebox("pressed", "ItemRow", selected)
	set_stylebox("hover_pressed", "ItemRow", selected)
