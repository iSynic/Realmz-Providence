@tool
extends "res://src/item_theme.gd"

## The asset browsers share the media pages' type system: sans body text, an
## 18 px title and 12 px semibold section headings. Monospace stays for numbers
## in developer details only.


func _rebuild() -> void:
	super._rebuild()
	var fonts := preload("res://theme/control_fonts.gd")
	var sans := PackedStringArray(["Source Sans 3", "Segoe UI"])
	default_font = fonts.get_font(sans, 400)
	for variation in ["ItemHeading", "ItemTitle", "ItemName", "ItemFieldLabel"]:
		set_font("font", variation, fonts.get_font(sans, 600))
	for type in ["MediaHeading", "MediaTitle", "MediaCollectionHeading"]:
		set_type_variation(type, "Label")
		set_font("font", type, fonts.get_font(sans, 600))
		set_font_size("font_size", type, 18 if type == "MediaTitle" else 12)
		set_color("font_color", type, get_color("font_color", "Label" if type == "MediaTitle" else "ItemHeading"))
	# Sidebar rows are flat until hovered; the current row carries the accent fill.
	var c: Array = ITEM_COLORS[mode].map(func(hex: String): return Color(hex))
	set_type_variation("MediaNavRow", "Button")
	set_stylebox("normal", "MediaNavRow", make_panel_style(Color(c[0], 0.0), Color(c[0], 0.0), 0, 4, 10))
	set_stylebox("hover", "MediaNavRow", make_panel_style(c[2], c[2], 0, 4, 10))
	set_stylebox("disabled", "MediaNavRow", get_stylebox("normal", "MediaNavRow"))
	for state in ["pressed", "hover_pressed"]:
		set_stylebox(state, "MediaNavRow", make_panel_style(c[7], c[6], 1, 4, 10))
