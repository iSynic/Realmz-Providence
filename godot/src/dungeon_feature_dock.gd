extends PanelContainer

signal feature_changed(primitive: String, enabled: bool)
signal apply_requested
signal discard_requested
signal clear_requested
signal recovery_requested

const FIELDS := {"wall": "Wall", "horizontal-door": "HorizontalDoor", "vertical-door": "VerticalDoor",
	"stairs": "Stairs", "column": "Column", "visible-arch": "Archway", "allow-move-north": "North",
	"allow-move-east": "East", "allow-move-south": "South", "allow-move-west": "West",
	"unmapped": "Unmapped", "no-wall-in-battle": "NoWall"}


func _ready() -> void:
	for primitive: String in FIELDS:
		get_node("%" + FIELDS[primitive]).toggled.connect(func(enabled): feature_changed.emit(primitive, enabled))
	%ApplyDungeonPrimitive.pressed.connect(apply_requested.emit)
	%DiscardFeatures.pressed.connect(discard_requested.emit)
	%ClearFeatures.pressed.connect(clear_requested.emit)
	%ReconcileFeatures.pressed.connect(recovery_requested.emit)


func present(features: Dictionary, dirty: bool, locked: bool, recovery: bool, count: int, drawing := false) -> void:
	for primitive: String in FIELDS:
		var checkbox: CheckBox = get_node("%" + FIELDS[primitive])
		checkbox.disabled = locked or not features.has(primitive)
		checkbox.set_pressed_no_signal(features.get(primitive) == true)
		checkbox.text = str(checkbox.get_meta("label")) + (" · Mixed" if features.has(primitive) and features[primitive] == null else "")
	# The dock appears once there is a selection or draw preset to edit, or an outcome to reconcile.
	visible = drawing or count > 0 or recovery
	%ApplyDungeonPrimitive.disabled = locked or (count == 0 if drawing else not dirty)
	%ApplyDungeonPrimitive.text = "Apply %d cells" % count if count > 1 else "Apply cell"
	%DiscardFeatures.disabled = locked or not dirty
	%ClearFeatures.disabled = locked or count == 0
	%ClearFeatures.visible = count > 0
	%DraftState.text = "● Unapplied changes" if dirty else "No unapplied changes"
	%ReconcileFeatures.visible = recovery
	%ReconcileFeatures.disabled = locked and not recovery
	# The Cell section names the selection; this line only qualifies a mixed or draw draft.
	%SelectedDungeonCell.text = "Mixed values stay unchanged unless you set them." if count > 1 else ""
	if drawing: %SelectedDungeonCell.text = "Sampled writable features to draw with."
	%SelectedDungeonCell.visible = not %SelectedDungeonCell.text.is_empty()


func set_status(message: String, recovery := false) -> void:
	# The footer already says whether the draft is applied; this line reports only outcomes.
	%FeatureStatus.text = message
	%FeatureStatus.visible = not message.is_empty()
	%ReconcileFeatures.visible = recovery
	if recovery: visible = true


func set_atlas(projection: Dictionary) -> void:
	preload("res://src/dungeon_feature_previews.gd").apply(self, projection)


func field(primitive: String) -> CheckBox:
	return get_node("%" + FIELDS[primitive]) if FIELDS.has(primitive) else null


# One line naming the features that are on; mixed values say so.
func describe(features: Dictionary) -> String:
	var on: Array[String] = []
	var mixed := false
	for primitive: String in FIELDS:
		if not features.has(primitive): continue
		if features[primitive] == null: mixed = true
		elif features[primitive] == true: on.append(str(get_node("%" + FIELDS[primitive]).get_meta("label")))
	var text := ", ".join(on) if not on.is_empty() else "No features set"
	return text + (" · some values differ" if mixed else "")
