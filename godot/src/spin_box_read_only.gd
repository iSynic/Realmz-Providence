extends RefCounted

# A read-only SpinBox drops its step arrows so it reads as a value, not a control.
# Overrides are removed again when the box becomes editable.

const CONSTANTS := ["buttons_width", "set_min_buttons_width_from_icons", "field_and_buttons_separation"]
const ICONS := ["up_disabled", "down_disabled", "updown"]
const STYLES := ["up_background_disabled", "down_background_disabled", "field_and_buttons_separator", "up_down_buttons_separator"]

static var _blank_icon: Texture2D
static var _empty := StyleBoxEmpty.new()


static func apply(spin: SpinBox, read_only: bool) -> void:
	spin.editable = not read_only
	if _blank_icon == null: _blank_icon = ImageTexture.create_from_image(Image.create_empty(1, 1, false, Image.FORMAT_RGBA8))
	for name in CONSTANTS:
		if read_only: spin.add_theme_constant_override(name, 0)
		else: spin.remove_theme_constant_override(name)
	for name in ICONS:
		if read_only: spin.add_theme_icon_override(name, _blank_icon)
		else: spin.remove_theme_icon_override(name)
	for name in STYLES:
		if read_only: spin.add_theme_stylebox_override(name, _empty)
		else: spin.remove_theme_stylebox_override(name)
