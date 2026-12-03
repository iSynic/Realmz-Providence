extends HFlowContainer

# Scope chips for the Action Point list. This map and All maps always show;
# narrower scopes appear only while they select something or are active.

signal changed
var scope := "current-map"
var _locked := false
var _counts := {}
const SCOPES := {"current-map": "CurrentMap", "all": "All", "reusable": "Reusable", "warnings": "Warnings"}
const LOCKED_HINT := "Apply or revert to change filters."
const LABELS := {"current-map": "This map", "all": "All maps", "reusable": "Empty slots", "warnings": "Warnings"}


func _ready() -> void:
	for key in SCOPES: get_node(SCOPES[key]).pressed.connect(_select_scope.bind(key))
	$StatusFilters.pressed.connect(_open)
	%CatalogStatusFields.changed.connect(func(_filters): _render(); changed.emit())
	$ResetStatus.pressed.connect(func(): %CatalogStatusFields.reset())
	_render()


func filters() -> Dictionary: return %CatalogStatusFields.filters()


func restore(value: Dictionary) -> void:
	scope = str(value.get("filter", "current-map"))
	var restored: Dictionary = value.get("activationFilters", {})
	if scope == "active": scope = "all"; restored = {"chance": "positive"}
	%CatalogStatusFields.set_filters(restored)
	_render()


func map_count(fallback: int) -> int: return int(_counts.get("current-map", fallback))


func present(counts: Dictionary) -> void:
	_counts = counts.duplicate()
	_render()


# A draft holds the list still. Chips stay enabled so the active scope keeps its
# pressed look; pressing one only explains why it cannot change yet.
func set_locked(locked: bool) -> void:
	_locked = locked
	for key in SCOPES: get_node(SCOPES[key]).tooltip_text = LOCKED_HINT if locked else ""
	$ResetStatus.disabled = locked
	%CatalogStatusFields.set_locked(locked)
	$StatusFilters.tooltip_text = LOCKED_HINT if locked else "Filter by chance, marker, precedence and checks within this scope."
	_render()


func _select_scope(value: String) -> void:
	if _locked:
		_render()
		return
	scope = value
	_render()
	changed.emit()


func _open() -> void:
	var point: Vector2 = $StatusFilters.global_position + Vector2(0, $StatusFilters.size.y)
	var window_size := get_window().size
	%CatalogStatusPopup.popup(Rect2i(Vector2i(mini(int(point.x), window_size.x - 380), mini(int(point.y), window_size.y - 310)), Vector2i(370, 300)))


func _render() -> void:
	for key in SCOPES:
		var chip: Button = get_node(SCOPES[key])
		var count := int(_counts.get(key, 0))
		chip.button_pressed = scope == key
		chip.text = "%s  %d" % [LABELS[key], count]
		chip.visible = key in ["current-map", "all"] or count > 0 or scope == key
		chip.modulate.a = 0.55 if _locked and scope != key else 1.0
	var count: int = %CatalogStatusFields.active_count()
	$StatusFilters.text = "More filters…" if count == 0 else "More filters · %d" % count
	$ResetStatus.visible = count > 0
