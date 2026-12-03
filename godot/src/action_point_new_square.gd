extends RefCounted

# The sidebar's New at square. It starts on the first free square of the current
# map and, when the author picks a taken square, names the Action Point already
# there and disables + New instead of letting creation fail in the status bar.
# Occupancy is the whole map's placed points from the list response (`occupied`,
# independent of search, filters and paging); listed rows serve older replies.

var _x: SpinBox
var _y: SpinBox
var _create: Button
var _problem: Label
var _occupied := {}


func bind(x: SpinBox, y: SpinBox, create: Button, problem: Label) -> void:
	_x = x
	_y = y
	_create = create
	_problem = problem
	_x.value_changed.connect(func(_value: float): render())
	_y.value_changed.connect(func(_value: float): render())


func present(points: Array) -> void:
	_occupied.clear()
	for value in points:
		var point := value as Dictionary
		var coordinate: Variant = point if point.has("x") else point.get("coordinate")
		if (point.has("x") or bool(point.get("currentMap", false))) and coordinate is Dictionary:
			_occupied[_key(int(coordinate.get("x", 0)), int(coordinate.get("y", 0)))] = int(point.get("recordIndex", 0))
	if _occupied.has(_key(int(_x.value), int(_y.value))) or (_x.value == 0 and _y.value == 0):
		var free := _first_free()
		_x.set_value_no_signal(free.x)
		_y.set_value_no_signal(free.y)
	render()


func render() -> void:
	var taken: Variant = _occupied.get(_key(int(_x.value), int(_y.value)))
	_problem.visible = taken != null
	if taken != null: _problem.text = "Square (%d, %d) already has Action Point %d." % [int(_x.value), int(_y.value), int(taken)]
	_create.disabled = taken != null


func _first_free() -> Vector2i:
	for y in range(int(_y.max_value) + 1):
		for x in range(int(_x.max_value) + 1):
			if (x != 0 or y != 0) and not _occupied.has(_key(x, y)): return Vector2i(x, y)
	return Vector2i(int(_x.value), int(_y.value))


func _key(x: int, y: int) -> String:
	return "%d,%d" % [x, y]
