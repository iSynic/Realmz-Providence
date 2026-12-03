extends SceneTree

## Writes the minimal Classic source files the `ui-projects` check imports.
## Each smoke owns one folder under the given root; every byte not set here is zero.
## The layouts are the ones the `*_workflow_smoke.gd` scripts routed by
## `editor_shell_smoke_argument_router.gd` assert against.

const MESSAGE_RECORD := 47 * 256


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	assert(args.size() == 1, "Usage: -- <fixture root>")
	var root: String = args[0]
	for folder in ["providence-ui-settings/native-library", "save-as", "import/source"]:
		DirAccess.make_dir_recursive_absolute(root.path_join(folder))
	_write(root.path_join("import/source/Data NI"), _zeros(20000))
	_economy(root.path_join("economy/source"))
	_classic_land(root.path_join("classic/source"))
	_action_point(root.path_join("action-point/source"))
	_simple_encounter(root.path_join("encounter/source"))
	_extra_action_point(root.path_join("extra-action-point/source"))
	_global_macro(root.path_join("global-macro/source"))
	print("PROVIDENCE_UI_PROJECT_FIXTURES_OK")
	quit()


func _economy(source: String) -> void:
	# Item 800 costs 5 gold: item pools list authored items, never empty slots.
	_write(source.path_join("Data NI"), _bytes(20000, {29: 5}))
	_write(source.path_join("Data TD"), _zeros(48))
	var shops := _zeros(3002)
	for item in [0, 200, 400, 600, 800]:
		shops[item * 2] = 255
		shops[item * 2 + 1] = 255
	shops[1605] = 77
	shops[2802] = 11
	_write(source.path_join("Data SD"), shops)


func _classic_land(source: String) -> void:
	_write(source.path_join("Data LD"), _zeros(16200))
	_write(source.path_join("Data DD"), _bytes(4000, {682: 9, 683: 14, 689: 2, 704: 3, 705: 231}))
	_write(source.path_join("Data SD2"), _messages("Moon gate opened"))
	_write(source.path_join("Data ED"), _bytes(426, {105: 47}))


func _action_point(source: String) -> void:
	_write(source.path_join("Data LD"), _zeros(16200))
	var places := {682: 9, 683: 14, 685: 18, 686: 23, 687: 100, 689: 1, 704: 3, 705: 231}
	_write(source.path_join("Data DD"), _bytes(4000, places))
	_write(source.path_join("Data SD2"), _messages("The guard house door opens toward the western wall"))
	_write(source.path_join("Data ED"), _bytes(426, {105: 47}))


func _simple_encounter(source: String) -> void:
	_write(source.path_join("Data LD"), _zeros(16200))
	_write(source.path_join("Data DD"), _zeros(4000))
	_write(source.path_join("Data SD2"), _messages("Captain Renald lowers the gate chain"))
	var encounter := _bytes(426, {0: 1, 32: 3, 33: 231, 96: 1, 100: 1, 101: 1, 104: 3, 105: 231})
	_store_pascal(encounter, 106, "Pay toll")
	_write(source.path_join("Data ED"), encounter)


func _extra_action_point(source: String) -> void:
	_write(source.path_join("Data LD"), _zeros(16200))
	_write(source.path_join("Data DD"), _zeros(4000))
	_write(source.path_join("Data SD2"), _messages("The west watch answers the extra action point"))
	_write(source.path_join("Data ED"), _bytes(426, {105: 47}))
	var macros := {
		2: 1, 3: 145, 4: 1, 5: 9, 6: 8, 7: 75, 9: 1, 11: 39, 13: 92, 24: 3, 25: 231,
		27: 1, 29: 7, 42: 1, 43: 146, 47: 100, 49: 1, 65: 47,
	}
	_write(source.path_join("Data ED3"), _bytes(80, macros))
	var extra_code := _zeros(90)
	for index in 5:
		extra_code[70 + index * 2 + 1] = index + 1
		extra_code[80 + index * 2 + 1] = index + 6
	_write(source.path_join("Data EDCD"), extra_code)


func _global_macro(source: String) -> void:
	_write(source.path_join("Data LD"), _zeros(16200))
	_write(source.path_join("Data DD"), _zeros(4000))
	_write(source.path_join("Data SD2"), _zeros(256))
	_write(source.path_join("Data ED"), _zeros(426))
	_write(source.path_join("Data ED3"), _bytes(80, {42: 1, 43: 146, 47: 100}))
	_write(source.path_join("Global"), _bytes(60, {1: 1, 3: 1, 7: 58, 59: 1}))


## Data SD2 with one Str255 message at record 47.
func _messages(text: String) -> PackedByteArray:
	var messages := _zeros(12288)
	_store_pascal(messages, MESSAGE_RECORD, text)
	return messages


func _store_pascal(target: PackedByteArray, offset: int, text: String) -> void:
	var encoded := text.to_ascii_buffer()
	target[offset] = encoded.size()
	for index in encoded.size():
		target[offset + 1 + index] = encoded[index]


func _bytes(size: int, values: Dictionary) -> PackedByteArray:
	var result := _zeros(size)
	for offset in values:
		result[offset] = values[offset]
	return result


func _zeros(size: int) -> PackedByteArray:
	var result := PackedByteArray()
	result.resize(size)
	result.fill(0)
	return result


func _write(path: String, content: PackedByteArray) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file := FileAccess.open(path, FileAccess.WRITE)
	assert(file != null, "Could not write %s" % path)
	file.store_buffer(content)
	file.close()
