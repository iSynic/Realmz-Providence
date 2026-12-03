extends ItemList

## Paging sizes a page from the grid: its columns and the whole rows that fit.
## Rows stay 0 until a card has been laid out.
signal grid_changed(columns: int, rows: int)

@export var fit_content := false
@export var maximum_content_height := 0.0
var _music_rows := false
var _normal := {}
var _grid := Vector2i.ZERO
## The card size the author chose; the drawn icon height bends from it so whole rows fill the view.
var _chosen_icon := Vector2i.ZERO


func _ready() -> void:
	resized.connect(_fit_columns)
	get_v_scroll_bar().value_changed.connect(func(_value): queue_redraw())
	get_v_scroll_bar().visibility_changed.connect(_fit_columns)
	call_deferred("_fit_columns")
	if get_parent() is Container:
		get_parent().resized.connect(func(): call_deferred("_fit_content"))


func _fit_columns() -> void:
	var padding := get_theme_stylebox("panel").get_minimum_size().x
	var scrollbar_width := get_v_scroll_bar().size.x if get_v_scroll_bar().visible or not fit_content else 0.0
	var usable := size.x - padding - scrollbar_width
	# At least five cards a row; wide windows add columns instead of stretching cards.
	var columns := 1 if _music_rows else maxi(5, int(usable / 240.0))
	if not _music_rows: max_columns = columns
	fixed_column_width = maxi(96, int(usable / columns) - get_theme_constant("h_separation"))
	call_deferred("_report_grid", columns)
	queue_redraw()
	call_deferred("_fit_content")


func _report_grid(columns: int) -> void:
	# A card not laid out yet has an empty rect; rows stay unknown until one is.
	force_update_list_size()
	var card_height := get_item_rect(0).size.y if item_count > 0 else 0.0
	var room := size.y - get_theme_stylebox("panel").get_minimum_size().y
	if card_height <= 0.0 or room <= 0.0:
		return
	# Rows are measured where the list placed them, separation included.
	var pitch := get_item_rect(columns).position.y - get_item_rect(0).position.y if item_count > columns else card_height + get_theme_constant("v_separation")
	if _fit_card_height(pitch, room): return
	var rows := maxi(1, int((room + 1.0) / pitch))
	var grid := Vector2i(columns, rows)
	if grid == _grid: return
	_grid = grid
	grid_changed.emit(columns, rows)


# Cards shrink a little, or grow when that would cost too much, so the view ends on a
# whole row instead of a half-clipped one. Returns true when a new layout follows.
func _fit_card_height(pitch: float, room: float) -> bool:
	if _music_rows or fit_content or pitch <= 0.0: return false
	if fixed_icon_size.x != _chosen_icon.x: _chosen_icon = fixed_icon_size
	var natural := pitch - fixed_icon_size.y + _chosen_icon.y
	var rows := maxi(1, ceili(room / natural - 0.01))
	if room / rows - natural < -0.4 * _chosen_icon.y: rows = maxi(1, rows - 1)
	var icon_height := _chosen_icon.y + floori(room / rows - natural)
	if icon_height == fixed_icon_size.y or icon_height > _chosen_icon.y * 1.5: return false
	fixed_icon_size = Vector2i(_chosen_icon.x, icon_height)
	call_deferred("_report_grid", maxi(1, max_columns))
	return true


func set_music_rows(active: bool) -> void:
	if active == _music_rows: return
	if active: _normal = {"columns": max_columns, "mode": icon_mode, "size": _chosen_icon if _chosen_icon.x > 0 else fixed_icon_size, "lines": max_text_lines}
	_music_rows = active
	max_columns = 1 if active else int(_normal.columns)
	icon_mode = ItemList.ICON_MODE_LEFT if active else int(_normal.mode)
	fixed_icon_size = Vector2i(32, 32) if active else _normal.size
	max_text_lines = 2 if active else int(_normal.lines)
	_fit_columns()


func _fit_content() -> void:
	var slot: Control = get_parent() if get_parent() is MarginContainer else self
	var column := slot.get_parent()
	if not fit_content or not column is VBoxContainer:
		return
	var remaining: float = column.size.y
	for sibling in column.get_children():
		if sibling != slot and sibling is Control and sibling.visible:
			remaining -= sibling.get_combined_minimum_size().y + column.get_theme_constant("separation")
	var content_height := get_item_rect(item_count - 1).end.y + 4.0 if item_count > 0 else 0.0
	if maximum_content_height > 0:
		content_height = minf(content_height, maximum_content_height)
	custom_minimum_size.y = minf(content_height, maxf(96.0, remaining))


func _draw() -> void:
	var border := get_theme_color("font_color").darkened(0.65)
	var outline := StyleBoxFlat.new()
	outline.draw_center = false
	outline.border_color = border
	outline.set_border_width_all(1)
	outline.set_corner_radius_all(4)
	for index in item_count:
		var card := card_bounds(index)
		card.position.y -= get_v_scroll_bar().value
		if card.end.y > 0 and card.position.y < size.y:
			draw_style_box(outline, card)


func card_bounds(index: int) -> Rect2:
	var cell := get_item_rect(index, false)
	return cell.grow_individual(-4, -4, -6, -6) if fit_content else cell.grow(-4)
