extends HBoxContainer
## One picture a Status Effect names: thumbnail, name, Choose… and Open.
## The stored value keeps its resource form ("cicn:16"); authors see the
## picture and its catalog name, never the encoding.

signal choose_requested(current: int)
signal preview_requested(value: int)
signal open_requested
signal changed

var resource := ""
var _thumb: TextureRect
var _name: Label
var _choose: Button
var _open: Button


func _init() -> void:
	add_theme_constant_override("separation", 8)
	var frame := PanelContainer.new()
	frame.theme_type_variation = &"ItemThumbnail"
	add_child(frame)
	_thumb = TextureRect.new()
	_thumb.custom_minimum_size = Vector2(32, 32)
	_thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	frame.add_child(_thumb)
	_name = Label.new()
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(_name)
	_choose = Button.new()
	_choose.text = "Choose…"
	_choose.pressed.connect(func(): choose_requested.emit(icon_id()))
	add_child(_choose)
	_open = Button.new()
	_open.text = "Open"
	_open.tooltip_text = "Open this picture in Assets"
	_open.pressed.connect(open_requested.emit)
	add_child(_open)


func set_resource(value: String) -> void:
	resource = value.strip_edges()
	_thumb.texture = null
	_open.disabled = icon_id() <= 0
	_name.text = "None" if resource.is_empty() else "Icon %d" % icon_id() if icon_id() > 0 else "Picture %s" % resource.get_slice(":", 1)
	tooltip_text = "Stored as %s" % resource if not resource.is_empty() else "No picture"
	if icon_id() > 0: preview_requested.emit(icon_id())


func choose(value: int) -> void:
	set_resource("cicn:%d" % value)
	changed.emit()


func show_preview(texture: Texture2D, label: String) -> void:
	_thumb.texture = texture
	if not label.is_empty(): _name.text = "%s (%d)" % [label, icon_id()]


func set_editable(editable: bool) -> void:
	_choose.disabled = not editable


func icon_id() -> int:
	return resource.get_slice(":", 1).to_int() if resource.begins_with("cicn:") else 0
