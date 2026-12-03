extends OptionButton

# Names the map an Action Point sends the party to after its script. The level
# number stays in the bound SpinBox, the draft's single source of truth; this
# picker only shows and sets it by map name.

var _level: SpinBox
var _level_type := "land"
var _maps: Array = []


func bind(level: SpinBox) -> void:
	_level = level
	item_selected.connect(func(index: int): _level.value = get_item_id(index))
	_level.value_changed.connect(func(_value: float): _render())


func set_maps(maps: Array, level_type: String) -> void:
	_maps = maps.duplicate(true)
	_level_type = level_type if not level_type.is_empty() else "land"
	_render()


func _render() -> void:
	clear()
	for value in _maps:
		var identity := str((value as Dictionary).get("identity", ""))
		if identity.begins_with(_level_type + ":"):
			add_item(str((value as Dictionary).get("name", identity)), int(identity.get_slice(":", 1)))
	var current := int(_level.value)
	if get_item_index(current) < 0: add_item("Map %d (not in this scenario)" % current, current)
	select(get_item_index(current))
