extends RefCounted
## Workbench grammar v2 typography for the Text and Scenario workbenches: proportional sans
## for titles, headings, labels and values; monospace only for identifiers and numbers.
## Colours stay with the calling theme's palette so every theme axis keeps its contrast.

const SANS := ["Source Sans 3", "Segoe UI Variable Text", "Segoe UI", "Arial"]
const MONO := ["JetBrains Mono", "Cascadia Mono", "Consolas"]


static func apply(theme, palette: Array, compact: bool) -> void:
	var fonts := preload("res://theme/control_fonts.gd")
	var regular := fonts.get_font(PackedStringArray(SANS))
	var semibold := fonts.get_font(PackedStringArray(SANS), 600)
	theme.default_font = regular
	theme.default_font_size = 13 if compact else 14
	for pair in [["ItemTitle", 18], ["ItemHeading", 12], ["ItemFieldLabel", 12], ["ItemName", 14]]:
		theme.set_font("font", pair[0], semibold)
		theme.set_font_size("font_size", pair[0], pair[1])
	theme.set_font_size("font_size", "ItemContext", 12)
	_variation(theme, "DocumentTitle", semibold, 18, palette[3])
	_variation(theme, "SectionHeading", semibold, 12, palette[6])
	_variation(theme, "HelpText", regular, 12, palette[4])
	_variation(theme, "CodeText", fonts.get_font(PackedStringArray(MONO)), 13, palette[3])
	# Problems use the palette's warm warning colour so field errors read the same on every theme.
	_variation(theme, "ProblemText", regular, 12, palette[10])
	theme.set_color("problem", "Workbench", palette[10])
	theme.set_color("accent", "Workbench", palette[6])
	# Filter checkboxes share the Restrictions ban icons (player_scenario_theme.gd ScenarioBan),
	# whose box stays visible against every card background.
	theme.set_type_variation("WorkbenchCheck", "CheckBox")
	for state in ["checked", "unchecked"]:
		var icon: Texture2D = load("res://theme/policy_%s.svg" % state)
		theme.set_icon(state, "WorkbenchCheck", icon)
		theme.set_icon(state + "_disabled", "WorkbenchCheck", icon)
	theme.set_color("checkbox_checked_color", "WorkbenchCheck", palette[6])
	theme.set_color("checkbox_unchecked_color", "WorkbenchCheck", palette[4])
	theme.set_color("icon_disabled_color", "WorkbenchCheck", palette[4])
	# Group lists (Reference Strings) use 30 px rows: the default 4 px row gap plus 4.
	theme.set_type_variation("GroupList", "ItemList")
	theme.set_constant("v_separation", "GroupList", 8)
	var padding := 8.0 if compact else 12.0
	theme.set_type_variation("SectionCard", "PanelContainer")
	theme.set_stylebox("panel", "SectionCard", theme.make_panel_style(palette[1], palette[5], 1, padding, padding, 6))
	theme.set_type_variation("DocumentPanel", "PanelContainer")
	theme.set_stylebox("panel", "DocumentPanel", theme.make_panel_style(palette[0], palette[5], 1, padding, padding, 6))
	# Link and disclosure actions are borderless so they read as navigation, not commands.
	for pair in [["LinkAction", palette[6], 14], ["DisclosureAction", palette[4], 12]]:
		theme.set_type_variation(pair[0], "Button")
		theme.set_color("font_color", pair[0], pair[1])
		theme.set_color("font_pressed_color", pair[0], pair[1])
		theme.set_color("font_hover_color", pair[0], palette[3])
		theme.set_color("font_hover_pressed_color", pair[0], palette[3])
		theme.set_font_size("font_size", pair[0], pair[2])
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			theme.set_stylebox(state, pair[0], theme.make_panel_style(Color.TRANSPARENT, Color.TRANSPARENT, 0, 4, 4))


static func _variation(theme, name: String, font: Font, size: int, color: Color) -> void:
	theme.set_type_variation(name, "Label")
	theme.set_font("font", name, font)
	theme.set_font_size("font_size", name, size)
	theme.set_color("font_color", name, color)
