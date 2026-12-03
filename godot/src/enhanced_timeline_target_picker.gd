extends Button

# Chooses the record a Classic step names. The button shows the choice
# ("3 · The gate opens"); its popup searches every record of the kind by number
# or text and reads further pages on request, so no scenario is cut off at the
# first page. Rows that are only empty slots stay listed, dimmed, because the
# author may be about to write them.

signal chosen(id: int)

const MIN_HEIGHT := 140
const MAX_HEIGHT := 360

var _targets: RefCounted
var _kind := ""
var _noun := ""
var _next := ""
var _current := 0
var _serial := 0
var _popup: PopupPanel
var _search: LineEdit
var _list: ItemList
var _more: Button
var _status: Label


func setup(targets: RefCounted, opcode: int, id: int, text: String) -> void:
	_targets = targets
	_current = id
	_kind = targets.kind_for(opcode)
	_noun = targets.noun(opcode)
	self.text = text
	alignment = HORIZONTAL_ALIGNMENT_LEFT
	clip_text = true
	text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tooltip_text = "Choose the %s: search by number or text." % _noun
	pressed.connect(_open)


func is_open() -> bool:
	return _popup != null and _popup.visible


# The popup opens in screen space, so it lands in the right place whether or
# not subwindows are embedded; its height follows the rows.
func _open() -> void:
	if _popup == null: _build_popup()
	_popup.popup(Rect2i(Vector2i(get_screen_position()), Vector2i(maxi(int(size.x), 420), MIN_HEIGHT)))
	_place()
	_search.grab_focus()
	_load(true)


# Under the button when the rows fit there; otherwise above it when there is
# more room above, shortened to stay inside the window either way.
func _place() -> void:
	var window := Rect2(get_screen_position() - global_position, get_viewport_rect().size)
	var placed := placement(Rect2(get_screen_position(), size), window, _popup.size)
	_popup.size.y = placed.size.y
	_popup.position = placed.position


# Opens below the button unless more room lies above, shortens to the room it
# gets (never under MIN_HEIGHT), and keeps its left edge inside the window.
static func placement(button: Rect2, window: Rect2, popup: Vector2i) -> Rect2i:
	var below := window.end.y - (button.end.y + 2)
	var above := button.position.y - 2 - window.position.y
	var flip := popup.y > below and above > below
	var height := int(minf(popup.y, maxf(above if flip else below, MIN_HEIGHT)))
	var y := button.position.y - 2 - height if flip else button.end.y + 2
	var x := clampf(button.position.x, window.position.x, maxf(window.position.x, window.end.x - popup.x))
	return Rect2i(int(x), int(y), popup.x, height)


func _fit_height() -> void:
	if _popup == null or not _popup.visible: return
	var font := _list.get_theme_font("font")
	var row := font.get_height(_list.get_theme_font_size("font_size")) + _list.get_theme_constant("v_separation")
	var chrome: float = _search.get_combined_minimum_size().y + (_more.get_parent() as Control).get_combined_minimum_size().y + 12
	chrome += _popup.get_theme_stylebox("panel").get_minimum_size().y + _list.get_theme_stylebox("panel").get_minimum_size().y
	_popup.size.y = clampi(int(chrome + row * maxi(_list.item_count, 1)) + 4, MIN_HEIGHT, MAX_HEIGHT)
	_place()


# Down moves into the list; Enter takes the selected row, or the first.
func _search_key(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_DOWN) or _list.item_count == 0: return
	if not _list.is_anything_selected(): _list.select(0)
	_list.grab_focus()
	_search.accept_event()


func _submit(_text: String) -> void:
	if _list.item_count == 0: return
	var selected := _list.get_selected_items()
	_choose(selected[0] if not selected.is_empty() else 0)


func _build_popup() -> void:
	_popup = PopupPanel.new()
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	_popup.add_child(column)
	_search = LineEdit.new()
	_search.placeholder_text = "Search %ss by number or text" % _noun
	_search.clear_button_enabled = true
	_search.text_changed.connect(func(_t): _load(true))
	_search.text_submitted.connect(_submit)
	_search.gui_input.connect(_search_key)
	column.add_child(_search)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_activated.connect(_choose)
	_list.item_clicked.connect(func(index, _at, button): if button == MOUSE_BUTTON_LEFT: _choose(index))
	column.add_child(_list)
	var footer := HBoxContainer.new()
	_status = Label.new()
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.theme_type_variation = &"ScriptQuiet"
	footer.add_child(_status)
	_more = Button.new()
	_more.text = "Show more"
	_more.pressed.connect(func(): _load(false))
	footer.add_child(_more)
	column.add_child(footer)
	add_child(_popup)


# A newer search replaces the list; an older answer that arrives late is dropped.
func _load(reset: bool) -> void:
	_serial += 1
	var serial := _serial
	if reset:
		_list.clear()
		_next = ""
	_more.visible = false
	_status.text = "Reading %ss…" % _noun
	var answer: Variant = await _targets.page(_kind, _search.text.strip_edges(), _next)
	if serial != _serial or not is_instance_valid(_list): return
	if answer == null:
		_status.text = "The %ss could not be read. Close this and try again." % _noun
		return
	for row in (answer as Dictionary).rows:
		_list.add_item(str(row[1]))
		_list.set_item_metadata(_list.item_count - 1, int(row[0]))
		if bool(row[2]): _list.set_item_custom_fg_color(_list.item_count - 1, get_theme_color("font_color", "ScriptQuiet"))
		if int(row[0]) == _current: _list.select(_list.item_count - 1)
	_next = str((answer as Dictionary).next)
	_more.visible = not _next.is_empty()
	_status.text = "No %ss match" % _noun if _list.item_count == 0 else "%d shown%s" % [_list.item_count, " · more available" if _more.visible else ""]
	_fit_height()


func _choose(index: int) -> void:
	var id := int(_list.get_item_metadata(index))
	_popup.hide()
	chosen.emit(id)
