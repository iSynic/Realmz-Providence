extends RefCounted

## Developer diagnostics read like the rest of Validate & Publish: sans body text
## and 12 px semibold section headings. Monospace stays only on the labels that
## show identifiers, paths, hashes and byte ranges.

const Fonts = preload("res://theme/control_fonts.gd")
const SANS := ["Source Sans 3", "Segoe UI"]
const MONO := ["JetBrains Mono", "Consolas"]


static func apply(page: Control, controls: Theme, headings: Array, identifiers: Array) -> void:
	controls.default_font = Fonts.get_font(PackedStringArray(SANS), 400)
	for path: String in headings:
		var heading: Label = page.get_node(path)
		heading.theme_type_variation = &""
		heading.label_settings = preload("res://src/section_heading_label.tres")
	var mono := Fonts.get_font(PackedStringArray(MONO), 400)
	for path: String in identifiers:
		(page.get_node(path) as Control).add_theme_font_override("font", mono)
