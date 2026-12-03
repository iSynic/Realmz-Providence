@tool
extends "res://src/story_text_theme.gd"


func _rebuild() -> void:
	if not ITEM_COLORS.has(mode):
		return
	set_block_signals(true)
	super._rebuild()
	var palette: Array = ITEM_COLORS[mode].map(func(hex: String): return Color(hex))
	var app: Color = palette[0]
	var selected: Color = palette[7]
	var gold := Color({"dark": "f2c94c", "light": "805a00", "high-contrast": "ffff00"}[mode])
	var selected_problem := Color("ff80ff") if mode == "high-contrast" else palette[10] as Color
	set_color("app", "Issues", app)
	set_color("panel", "Issues", palette[0])
	set_color("problem", "Issues", palette[10])
	set_color("selected_problem", "Issues", selected_problem)
	set_color("secondary", "Issues", palette[4])
	set_color("gold", "Issues", gold)
	# Links take the accent of each mode, so light and high contrast keep a readable link cue.
	set_color("font_color", "LinkButton", palette[6])
	set_color("font_hover_color", "LinkButton", palette[6].lightened(0.25) if mode == "dark" else palette[6].darkened(0.25) if mode == "light" else palette[6])
	set_color("font_pressed_color", "LinkButton", palette[6])
	for name in ["IssuesRoot", "IssuesPanel"]:
		set_type_variation(name, "PanelContainer")
	set_stylebox("panel", "IssuesRoot", make_panel_style(app, Color.TRANSPARENT, 0, 0, 0, 0))
	set_stylebox("panel", "IssuesPanel", make_panel_style(palette[0], palette[5], 1, 12, 12, 0))
	for name in ["IssuesHeading", "IssuesPrimary", "IssuesRow"]:
		set_type_variation(name, "Button")
	for type in ["Button", "LineEdit"]:
		set_font_size("font_size", type, 12)
		set_stylebox("normal", type, make_panel_style(palette[1] if type == "Button" else app, palette[5], 1, 7, 14 if type == "Button" else 8))
		set_stylebox("focus", type, make_panel_style(Color.TRANSPARENT, palette[6], 2, 7, 8))
	set_stylebox("pressed", "Button", make_panel_style(selected, palette[6], 1, 7, 14))
	# Reserve the same label area while hovering, pressing and disabling actions.
	for state in ["hover", "disabled", "hover_pressed"]:
		var box := get_stylebox(state, "Button").duplicate() as StyleBoxFlat
		box.content_margin_left = 14
		box.content_margin_right = 14
		box.content_margin_top = 7
		box.content_margin_bottom = 7
		set_stylebox(state, "Button", box)
	set_stylebox("normal", "IssuesPrimary", make_panel_style(selected, palette[6], 1, 8, 14))
	set_stylebox("hover", "IssuesPrimary", make_panel_style(selected.lightened(0.06), palette[6], 1, 8, 14))
	var row := make_panel_style(palette[0], palette[5], 0, 5, 8, 0)
	row.border_width_bottom = 1
	set_stylebox("normal", "IssuesRow", row)
	set_stylebox("pressed", "IssuesRow", make_panel_style(selected, palette[5], 0, 5, 8, 0))
	set_stylebox("hover_pressed", "IssuesRow", make_panel_style(selected, palette[6], 1, 5, 8, 0))
	set_stylebox("hover", "IssuesRow", make_panel_style(palette[1], palette[6], 1, 5, 8, 0))
	set_stylebox("focus", "IssuesRow", make_panel_style(Color.TRANSPARENT, palette[6], 2, 5, 8, 0))
	# Issues reads like the rest of Validate & Publish: sans text; section headings
	# come from the base theme and the page title from the shared page_title.tscn.
	default_font = preload("res://theme/control_fonts.gd").get_font(PackedStringArray(["Source Sans 3", "Segoe UI"]), 400)
	set_color("font_color", "SectionHeading", palette[6])
	set_block_signals(false)
	emit_changed()
