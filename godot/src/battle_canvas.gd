class_name ProvidenceBattleCanvas
extends Control

signal cell_selected(slot: int)
signal cell_action(mode: String, slot: int)
signal gesture_started
signal gesture_finished
signal gesture_cancelled

var grid: Array = []
var monsters: Dictionary = {}
var art: Dictionary = {}
var mode := "select"
var brush := 0
var selected_slot := -1
var locked := true
var _hover := -1
var _dragging := false
var _last_slot := -1


func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	resized.connect(queue_redraw)
	focus_exited.connect(cancel_gesture)
	get_window().focus_exited.connect(cancel_gesture)
	mouse_exited.connect(func():
		_hover = -1
		queue_redraw())


func bind(values: Array, rows: Dictionary) -> void:
	grid = values.duplicate()
	monsters = rows.duplicate(true)
	queue_redraw()


func receive_art(icon_id: int, projection: Dictionary) -> void:
	art[icon_id] = projection
	queue_redraw()


func cell_size() -> float:
	return maxf(0.0, floorf(minf(size.x - 48.0, size.y - 48.0) / 13.0))


func grid_rect() -> Rect2:
	var extent := Vector2.ONE * cell_size() * 13.0
	return Rect2((size - extent) * 0.5, extent)


func footprint(id: int) -> Vector2i:
	var row: Dictionary = monsters.get(absi(id), {})
	var record: Dictionary = row.get("monster", {}) if row.get("monster") is Dictionary else {}
	return preload("res://src/battle_monster_presentation.gd").footprint(record)


func rect_for_slot(slot: int, dimensions := Vector2i.ONE) -> Rect2:
	var step := cell_size()
	var cell := Vector2i(slot / 13, slot % 13)
	return Rect2(grid_rect().position + Vector2(cell - dimensions + Vector2i.ONE) * step, Vector2(dimensions) * step)


func visible_anchor(slot: int) -> int:
	if slot < 0 or slot >= grid.size():
		return -1
	var point := rect_for_slot(slot).get_center()
	for index in range(grid.size() - 1, -1, -1):
		if int(grid[index]) != 0 and rect_for_slot(index, footprint(int(grid[index]))).has_point(point):
			return index
	return slot


func _draw() -> void:
	var step := cell_size()
	if step <= 0:
		return
	var text := get_theme_color("font_color", "Label")
	var muted := text.darkened(0.35)
	var panel := get_theme_stylebox("panel", "PanelContainer") as StyleBoxFlat
	var background := panel.bg_color if panel != null else Color("0a1219")
	var border := panel.border_color if panel != null else Color("27313c")
	var selection := get_theme_stylebox("pressed", "Button") as StyleBoxFlat
	var accent := selection.border_color if selection != null else Color("9dcfff")
	var board := grid_rect()
	draw_rect(board, background)
	for index in 14:
		draw_line(board.position + Vector2(step * index, 0), board.position + Vector2(step * index, board.size.y), border)
		draw_line(board.position + Vector2(0, step * index), board.position + Vector2(board.size.x, step * index), border)
	for index in 13:
		draw_string(get_theme_default_font(), board.position + Vector2(step * index + 8, -8), str(index), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, muted)
		draw_string(get_theme_default_font(), board.position + Vector2(-22, step * index + 18), str(index), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, muted)
	_draw_occupants(text, accent)
	if selected_slot >= 0:
		draw_rect(rect_for_slot(selected_slot), accent, false, 2)
	if _hover >= 0 and mode in ["paint", "move"] and brush != 0 and not locked:
		var slot := _clamped_anchor(_hover, footprint(brush))
		draw_rect(rect_for_slot(slot, footprint(brush)), accent, false, 2)


func _draw_occupants(text: Color, accent: Color) -> void:
	var counts := {}
	for id in monsters:
		var initials := placeholder_name(monsters[id], int(id))
		counts[initials] = int(counts.get(initials, 0)) + 1
	for slot in grid.size():
		var value := int(grid[slot])
		if value == 0:
			continue
		var row: Dictionary = monsters.get(absi(value), {})
		var record: Dictionary = row.get("monster", {}) if row.get("monster") is Dictionary else {}
		var texture: Texture2D = art.get(int(record.get("iconId", 0)), {}).get("texture")
		var area := rect_for_slot(slot, footprint(value))
		if texture != null and not record.is_empty():
			draw_texture_rect(texture, area.grow(-2), false)
		else:
			# Without artwork a placement is a tinted tile named by its monster's initials.
			draw_rect(area.grow(-3), Color(text, 0.12))
			draw_string(get_theme_default_font(), area.position + Vector2(4, 18), placeholder_name(row, absi(value), counts), HORIZONTAL_ALIGNMENT_LEFT, area.size.x - 8, 10, text)
		if value < 0:
			draw_rect(area.grow(-1), accent, false, 1)


# Initials of a monster's first two words; the record number is added when the name ends in a
# number or another monster on the field shares those initials.
static func placeholder_name(row: Dictionary, native_id: int, initial_counts := {}) -> String:
	if not row.has("label"): return "M%d" % native_id
	var words := Array(str(row.label).split(" ", false))
	var initials := ""
	for word: String in words.filter(func(word: String): return not word.is_valid_int()).slice(0, 2): initials += word.left(1).to_upper()
	if words.is_empty() or words[-1].is_valid_int() or int(initial_counts.get(initials, 0)) > 1: initials += str(native_id)
	return initials


func _gui_input(event: InputEvent) -> void:
	if event is InputEventKey:
		_handle_key(event)
	elif event is InputEventMouseMotion:
		_hover = _slot_at(event.position)
		if _dragging:
			_act(_hover)
		queue_redraw()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			grab_focus()
			if locked:
				return
			var slot := _slot_at(event.position)
			if slot < 0:
				return
			if mode == "select":
				_select(visible_anchor(slot))
			else:
				_dragging = true
				_last_slot = -1
				gesture_started.emit()
				_act(slot)
		elif _dragging:
			_dragging = false
			gesture_finished.emit()
		accept_event()


func _handle_key(event: InputEvent) -> void:
	if not has_focus() or not event.is_pressed():
		return
	if event.is_action_pressed("ui_cancel"):
		cancel_gesture()
		accept_event()
		return
	if locked:
		return
	var slot := maxi(0, selected_slot)
	var cell := Vector2i(slot / 13, slot % 13)
	if event.is_action_pressed("ui_left"):
		cell.x = maxi(0, cell.x - 1)
	elif event.is_action_pressed("ui_right"):
		cell.x = mini(12, cell.x + 1)
	elif event.is_action_pressed("ui_up"):
		cell.y = maxi(0, cell.y - 1)
	elif event.is_action_pressed("ui_down"):
		cell.y = mini(12, cell.y + 1)
	elif event is InputEventKey and event.keycode == KEY_DELETE:
		gesture_started.emit()
		cell_action.emit("erase", visible_anchor(slot))
		gesture_finished.emit()
	elif event.is_action_pressed("ui_accept"):
		if mode == "select":
			cell_selected.emit(slot)
		else:
			gesture_started.emit()
			_last_slot = -1
			_act(slot)
			gesture_finished.emit()
	else:
		return
	_select(cell.x * 13 + cell.y)
	accept_event()


func cancel_gesture() -> void:
	if not _dragging and mode != "move":
		return
	_dragging = false
	_last_slot = -1
	gesture_cancelled.emit()
	queue_redraw()


func _act(slot: int) -> void:
	if slot < 0 or slot == _last_slot:
		return
	_last_slot = slot
	if mode == "erase":
		slot = visible_anchor(slot)
	elif mode in ["paint", "move"]:
		slot = _clamped_anchor(slot, footprint(brush))
	cell_action.emit(mode, slot)


func _select(slot: int) -> void:
	selected_slot = slot
	cell_selected.emit(slot)
	queue_redraw()


func _slot_at(point: Vector2) -> int:
	if cell_size() <= 0 or not grid_rect().has_point(point): return -1
	var local := point - grid_rect().position
	var cell := Vector2i(floori(local.x / cell_size()), floori(local.y / cell_size()))
	return cell.x * 13 + cell.y if cell.x >= 0 and cell.x < 13 and cell.y >= 0 and cell.y < 13 else -1


func _clamped_anchor(slot: int, dimensions: Vector2i) -> int:
	return maxi(dimensions.x - 1, slot / 13) * 13 + maxi(dimensions.y - 1, slot % 13)
