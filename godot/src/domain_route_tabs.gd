class_name ProvidenceDomainRouteTabs
extends PanelContainer

# One sibling-route strip above every document. It renders the route buttons
# that ProvidenceDomainNavigation builds and selects, so route activation,
# highlighting and draft guards keep a single owner; workbenches never repeat
# sibling-route buttons of their own.

signal route_requested(identity: String)

var _source: ProvidenceDomainNavigation
var _tabs: Dictionary = {}
var _active_route := ""

@onready var _heading: Label = %RouteHeading
@onready var _routes: HBoxContainer = %RouteButtons
# Large families (Assets has nine tools) outgrow the document width at the
# certified viewports; the strip scrolls so it never widens the shell.
@onready var _scroll: ScrollContainer = %RouteScroll


func bind(source: ProvidenceDomainNavigation) -> void:
	_source = source
	_source.routes_presented.connect(_rebuild)
	_rebuild()


func present_route(route: String) -> void:
	_active_route = route
	_rebuild()


func active_route() -> String:
	return _active_route


func button_for(route: String) -> Button:
	return _tabs.get(route) as Button


func _rebuild() -> void:
	if _source == null or not is_node_ready(): return
	for child in _routes.get_children():
		_routes.remove_child(child)
		child.queue_free()
	_tabs.clear()
	var sources := _source.buttons()
	visible = sources.size() > 1 and not _source.domain().is_empty()
	_heading.text = _source.heading()
	var group := ButtonGroup.new()
	group.allow_unpress = true
	for source_button in sources:
		var tab := Button.new()
		tab.text = route_label(source_button.text)
		tab.toggle_mode = true
		tab.button_group = group
		tab.focus_mode = Control.FOCUS_ALL
		tab.theme_type_variation = &"RouteTab"
		tab.set_pressed_no_signal(source_button.button_pressed)
		tab.tooltip_text = "Current tool" if source_button.button_pressed else "Open " + tab.text
		tab.pressed.connect(_request.bind(source_button, tab))
		_routes.add_child(tab)
		_tabs[str(source_button.get_meta("route_id", ""))] = tab
	_reveal_active_tab.call_deferred()


func _reveal_active_tab() -> void:
	for tab in _routes.get_children():
		if tab is Button and tab.button_pressed and not tab.is_queued_for_deletion(): _scroll.ensure_control_visible(tab)


func _request(source_button: Button, tab: Button) -> void:
	# Keep the committed route pressed until navigation (and any draft guard)
	# moves it; the source rebuild then reflects the outcome.
	tab.set_pressed_no_signal(source_button.button_pressed)
	if source_button.button_pressed: return
	source_button.pressed.emit()
	route_requested.emit(str(source_button.get_meta("route_id", "")))


# Route catalog labels carry a donor two-letter code ("AP  Action Points").
# Catalog labels keep the donor tool names; tabs read as the records they hold.
const TAB_NAMES := {"Spell Editor": "Spells", "Race Editor": "Races", "Caste Editor": "Castes",
	"String Editor": "Strings", "Battle Editor": "Battles", "Monster Editor": "Monsters",
	"Land Editor": "Land maps", "Dungeon Editor": "Dungeon maps"}


static func route_label(text: String) -> String:
	var parts := text.split("  ", false, 1)
	var name := parts[1].strip_edges() if parts.size() == 2 and parts[0].length() <= 3 else text
	return str(TAB_NAMES.get(name, name))
