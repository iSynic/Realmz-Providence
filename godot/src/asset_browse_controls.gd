extends HBoxContainer

signal page_requested(offset: int)
## keep_place is true when only the page size changed with the window: the browser
## keeps its place and selection instead of returning to the first page.
signal settings_changed(keep_place: bool)
signal card_size_changed(size: int)
@export var status_path: NodePath
@export var page_size_path: NodePath
@export var card_size_path: NodePath
var page_size := 25
var _chosen_size := 25
var _columns := 1
var _visible_rows := 0
var _resize_pending := false
var operations: ProvidenceEditorOperation
var status := "all"
var _offset := 0
@onready var _status: OptionButton = get_node(status_path) if not status_path.is_empty() else $Status
@onready var _page_size: OptionButton = get_node(page_size_path) if not page_size_path.is_empty() else $PageSize
@onready var _card_size: OptionButton = get_node(card_size_path) if not card_size_path.is_empty() else $CardSize


func _ready() -> void:
	if not status_path.is_empty():
		$Status.hide(); $PageSize.hide(); $CardSize.hide()
	$Previous.pressed.connect(func(): page_requested.emit(maxi(0, _offset - page_size)))
	$Next.pressed.connect(func(): page_requested.emit(_offset + page_size))
	_page_size.item_selected.connect(func(index): _chosen_size = [25, 50, 100][index]; _round_page(); settings_changed.emit(false))
	_status.item_selected.connect(func(index): status = ["all", "ready", "original"][index] if _status.get_item_text(1) == "Realmz-ready" else ["all", "used", "unused", "problems"][index]; settings_changed.emit(false))
	_card_size.item_selected.connect(func(index): card_size_changed.emit([64, 96, 128][index]))


## A page fills the rows the gallery shows, never fewer cards than the chosen size,
## and rounds up to whole rows: 25 cards in rows of seven show 28 (4 rows).
func fit_grid(columns: int, rows: int) -> void:
	_columns = maxi(1, columns)
	if rows > 0: _visible_rows = rows
	if _round_page(): _resize_when_idle()


func _rounded(chosen: int) -> int:
	return ceili(float(maxi(chosen, _visible_rows * _columns)) / _columns) * _columns


func _round_page() -> bool:
	var rounded := _rounded(_chosen_size)
	var changed := rounded != page_size
	page_size = rounded
	for index in _page_size.item_count:
		var size := _rounded([25, 50, 100][index])
		_page_size.set_item_text(index, "%d / page" % size if _columns == 1 else "%d / page (%d rows)" % [size, size / _columns])
	return changed


# A catalog read or thumbnail load holds the operation; the resize waits for it
# rather than being refused and leaving the old page size on screen. A hidden browser
# keeps the new size pending and reloads only once it is shown again.
func _resize_when_idle() -> void:
	if _resize_pending: return
	_resize_pending = true
	var browser: Control = owner if owner is Control else self
	while (operations != null and operations.busy) or not browser.is_visible_in_tree():
		if not browser.is_visible_in_tree(): await browser.visibility_changed
		else: await operations.wait_until_idle()
	_resize_pending = false
	settings_changed.emit(true)


func configure(scope: String) -> void:
	_status.clear()
	for label in ["All status", "Realmz-ready", "Original only"] if scope == "personal" else ["All status", "Used", "Unused", "With problems"]: _status.add_item(label)
	_status.visible = scope != "stock"
	status = "all"
	_status.select(0)


func present(page: Dictionary) -> void:
	_offset = int(page.get("offset", 0))
	var total := int(page.get("total", 0))
	$Previous.disabled = _offset == 0
	$Next.disabled = not page.get("truncated", false)
	$Page.text = "Page %d of %d" % [1 + _offset / page_size, maxi(1, ceili(float(total) / page_size))]
	# One page needs no pager; the status line already says how many are shown.
	visible = _offset > 0 or page.get("truncated", false)


func clear() -> void:
	$Previous.disabled = true
	$Next.disabled = true
	$Page.text = "No results"
