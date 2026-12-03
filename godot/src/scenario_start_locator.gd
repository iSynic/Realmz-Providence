extends Control
## Square 90x90 tile locator for the party's start coordinate. Click, drag or use the arrow
## keys to move the start; the Startup form owns the draft and validation.

signal picked(x: int, y: int)

const TILES := 90

var coordinate := Vector2i(-1, -1)
var editable := false
## Thumbnail of the startup land map, drawn under the grid so the start is placed on terrain.
var background: Texture2D:
	set(value):
		background = value
		queue_redraw()


func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	resized.connect(queue_redraw)


func show_coordinate(x: int, y: int) -> void:
	coordinate = Vector2i(x, y) if x >= 0 and x < TILES and y >= 0 and y < TILES else Vector2i(-1, -1)
	queue_redraw()


func _square() -> Rect2:
	var side := floorf(minf(size.x, size.y))
	return Rect2(Vector2((size.x - side) / 2.0, 0), Vector2(side, side))


func _draw() -> void:
	var square := _square()
	var field := get_theme_stylebox("normal", "LineEdit")
	var line := get_theme_color("font_color", "HelpText")
	var accent := get_theme_color("font_color", "ScenarioTitle")
	draw_rect(square, field.bg_color if field is StyleBoxFlat else Color(0.04, 0.07, 0.1))
	if background != null: draw_texture_rect(background, square, false)
	var tile := square.size.x / TILES
	for step in range(10, TILES, 10):
		var offset := step * tile
		draw_line(square.position + Vector2(offset, 0), square.position + Vector2(offset, square.size.y), Color(line, 0.18))
		draw_line(square.position + Vector2(0, offset), square.position + Vector2(square.size.x, offset), Color(line, 0.18))
	draw_rect(square, Color(line, 0.5), false, 1.0)
	if coordinate.x < 0: return
	var centre := square.position + (Vector2(coordinate) + Vector2(0.5, 0.5)) * tile
	draw_line(Vector2(square.position.x, centre.y), Vector2(square.end.x, centre.y), Color(accent, 0.35))
	draw_line(Vector2(centre.x, square.position.y), Vector2(centre.x, square.end.y), Color(accent, 0.35))
	draw_circle(centre, maxf(5.0, tile * 0.8), accent)
	if has_focus(): draw_rect(square.grow(2), accent, false, 2.0)


func _gui_input(event: InputEvent) -> void:
	if not editable: return
	var pressed: bool = event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	var dragged: bool = event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0
	if pressed or dragged:
		var square := _square()
		if square.has_point(event.position):
			var tile: Vector2 = ((event.position - square.position) / square.size.x * TILES).floor()
			_pick(Vector2i(tile))
			accept_event()
	elif event is InputEventKey and event.pressed and coordinate.x >= 0:
		var delta := {KEY_LEFT: Vector2i.LEFT, KEY_RIGHT: Vector2i.RIGHT, KEY_UP: Vector2i.UP, KEY_DOWN: Vector2i.DOWN}.get(event.keycode, Vector2i.ZERO) as Vector2i
		if delta != Vector2i.ZERO:
			_pick(coordinate + delta)
			accept_event()


func _pick(tile: Vector2i) -> void:
	tile = tile.clamp(Vector2i.ZERO, Vector2i(TILES - 1, TILES - 1))
	if tile == coordinate: return
	show_coordinate(tile.x, tile.y)
	picked.emit(tile.x, tile.y)
