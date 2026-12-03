@tool
extends Container

# Lays its children out at most `max_width` wide, aligned left, so a list or a
# stack of cards stays readable in a very wide window. Unlike a minimum-size
# cap it never holds its parent wider than the space it is given.

@export var max_width := 900.0:
	set(value):
		max_width = value
		queue_sort()


func _ready() -> void:
	for child in get_children():
		if child is CanvasItem: (child as CanvasItem).visibility_changed.connect(_follow_children)
	_follow_children()


# Hidden content leaves no gap in the parent's layout.
func _follow_children() -> void:
	visible = get_children().any(func(child): return child is CanvasItem and (child as CanvasItem).visible)


func _notification(what: int) -> void:
	if what != NOTIFICATION_SORT_CHILDREN: return
	var width := minf(size.x, max_width)
	for child in get_children():
		if child is Control and (child as Control).visible:
			fit_child_in_rect(child, Rect2(0, 0, width, size.y))


func _get_minimum_size() -> Vector2:
	var least := Vector2.ZERO
	for child in get_children():
		if child is Control and (child as Control).visible:
			least = least.max((child as Control).get_combined_minimum_size())
	return least
