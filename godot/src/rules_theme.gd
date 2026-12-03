@tool
extends "res://src/item_theme.gd"

# Characters & Magic workbenches follow workbench grammar v2: sans labels and
# values, an 18 px document title, 12 px semibold section headings, and
# monospace only for identifiers. Colours and surfaces stay the item palette's.

const SANS := ["Source Sans 3", "Segoe UI Variable Text", "Segoe UI", "Arial"]
const MONO := ["JetBrains Mono", "Cascadia Mono", "Consolas"]


func _rebuild() -> void:
	super._rebuild()
	if not ITEM_COLORS.has(mode): return
	set_block_signals(true)
	var c: Array = ITEM_COLORS[mode].map(func(hex: String): return Color(hex))
	var fonts := preload("res://theme/control_fonts.gd")
	var sans := fonts.get_font(PackedStringArray(SANS))
	var semibold := fonts.get_font(PackedStringArray(SANS), 600)
	default_font = sans
	default_font_size = 13
	set_font("font", "ItemFieldLabel", sans)
	set_font_size("font_size", "ItemFieldLabel", 13)
	set_color("font_color", "ItemFieldLabel", c[4])
	set_font("font", "ItemTitle", semibold)
	set_font_size("font_size", "ItemTitle", 18)
	set_font("font", "ItemHeading", semibold)
	set_font_size("font_size", "ItemHeading", 12)
	set_font_size("font_size", "ItemContext", 12)
	set_font("font", "ItemId", fonts.get_font(PackedStringArray(MONO)))
	set_font_size("font_size", "ItemId", 13)
	set_type_variation("RuleChip", "Label")
	set_font("font", "RuleChip", semibold)
	set_font_size("font_size", "RuleChip", 12)
	set_color("font_color", "RuleChip", c[4])
	set_stylebox("normal", "RuleChip", make_panel_style(c[2], c[5], 1, 2, 9, 10))
	set_type_variation("RuleNotice", "Label")
	set_font_size("font_size", "RuleNotice", 12)
	set_color("font_color", "RuleNotice", c[8])
	set_stylebox("normal", "RuleNotice", make_panel_style(c[1], c[8].darkened(0.55) if mode == "dark" else c[8], 1, 5, 10))
	set_type_variation("RuleEnhancedTag", "Label")
	set_font("font", "RuleEnhancedTag", semibold)
	set_font_size("font_size", "RuleEnhancedTag", 11)
	set_color("font_color", "RuleEnhancedTag", Color("5eead4") if mode == "dark" else c[9])
	set_type_variation("RuleFooterStatus", "Label")
	set_font_size("font_size", "RuleFooterStatus", 12)
	set_color("font_color", "RuleFooterStatus", c[4])
	set_type_variation("RuleFooter", "PanelContainer")
	set_stylebox("panel", "RuleFooter", make_panel_style(c[1], c[5], 1, 5, 12))
	_rule_controls(c)
	set_block_signals(false)
	emit_changed()


func _rule_controls(c: Array) -> void:
	# One section heading accent and one panel surface across the family.
	for role in ["Equipment", "Damage", "Special", "Restrictions", "Uses"]:
		set_color("font_color", "Item" + role + "Heading", c[6])
		set_stylebox("panel", "Item" + role + "Panel", make_panel_style(c[0], c[5], 1, 6 if density == "compact" else 10, 10))
	# Read-only values read as text, not as inputs waiting for an edit.
	var bare := make_panel_style(Color.TRANSPARENT, Color.TRANSPARENT, 0, 5, 7)
	for type in ["LineEdit", "TextEdit"]:
		set_stylebox("read_only", type, bare)
	set_stylebox("disabled", "Button", make_panel_style(Color.TRANSPARENT, c[5].darkened(0.25), 1, 5, 8))
	set_color("font_disabled_color", "Button", c[4].darkened(0.2) if mode == "dark" else c[4])
	set_color("font_disabled_color", "CheckBox", c[4])
	# Booleans are a bare box and label in every state, never a framed button.
	for state in ["normal", "pressed", "hover", "hover_pressed", "disabled"]:
		set_stylebox(state, "CheckBox", StyleBoxEmpty.new())
	set_color("font_pressed_color", "CheckBox", c[3])
	set_color("font_hover_pressed_color", "CheckBox", c[3])
	# A read-only choice reads as its value, without a control frame.
	set_stylebox("disabled", "OptionButton", StyleBoxEmpty.new())
	# The stock unchecked box vanishes on dark surfaces; an outline keeps each boolean legible.
	set_icon("unchecked", "CheckBox", _box_outline(c[4]))
	set_icon("unchecked_disabled", "CheckBox", _box_outline(c[5]))
	# A read-only number shows only its value: no step arrows. Editable spins keep
	# the base theme's dimmed arrow at a limit, so the variation is applied only
	# where the record cannot be edited.
	set_type_variation("RuleReadOnlySpin", "SpinBox")
	for part in ["up", "down"]:
		set_color(part + "_disabled_icon_modulate", "RuleReadOnlySpin", Color.TRANSPARENT)
		set_stylebox(part + "_background_disabled", "RuleReadOnlySpin", StyleBoxEmpty.new())
	set_type_variation("RulePrimary", "Button")
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		set_stylebox(state, "RulePrimary", make_panel_style(c[7], c[6], 2 if state != "normal" else 1, 5, 12))
	set_color("font_color", "RulePrimary", c[6] if mode != "high-contrast" else c[3])
	# Field validation: a warm border on the control and one line beneath it.
	set_type_variation("RuleInvalid", "LineEdit")
	set_stylebox("normal", "RuleInvalid", make_panel_style(c[1], c[10], 2, 5, 7))
	set_stylebox("focus", "RuleInvalid", make_panel_style(Color.TRANSPARENT, c[10], 2, 5, 7))
	set_type_variation("RuleFieldError", "Label")
	set_font_size("font_size", "RuleFieldError", 12)
	set_color("font_color", "RuleFieldError", c[10])
	set_type_variation("RuleMuted", "Label")
	set_font_size("font_size", "RuleMuted", 12)
	set_color("font_color", "RuleMuted", c[4])
	# A fixed identifier a script names: monospace, muted, never an input.
	set_type_variation("RuleSlug", "Label")
	set_font("font", "RuleSlug", preload("res://theme/control_fonts.gd").get_font(PackedStringArray(MONO)))
	set_font_size("font_size", "RuleSlug", 12)
	set_color("font_color", "RuleSlug", c[4])
	# Every record list in the family uses 30 px rows (24 px icon plus spacing).
	set_constant("v_separation", "ItemList", 6)
	set_constant("icon_margin", "ItemList", 8)


static func _box_outline(color: Color) -> ImageTexture:
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	for i in range(1, 15):
		for p in [Vector2i(i, 1), Vector2i(i, 14), Vector2i(1, i), Vector2i(14, i)]: image.set_pixelv(p, color)
	return ImageTexture.create_from_image(image)
