extends PanelContainer
## The Identity & Duration card of a Status Effect: name, kind, ID, tags, player
## description, badge icon, duration, stacking and lifecycle. It shows one effect
## and writes its fields back; the editor owns the draft. The ID is editable only
## while the effect is new and unapplied.

signal changed
signal kind_changed

const IconField = preload("res://src/status_effect_icon_field.gd")
const EFFECT_KINDS := [["buff", "Buff"], ["debuff", "Debuff"], ["form", "Form (shapeshift)"], ["passive", "Passive"], ["hidden", "Hidden"]]
const DURATION_UNITS := [["rounds", "Combat rounds"], ["minutes", "World minutes"], ["permanent", "Permanent / until dispelled"]]
const STACK_MODES := [["refresh", "Refresh duration"], ["add-stacks", "Add stacks"], ["max-intensity", "Keep highest intensity"], ["independent", "Stack independently"]]

@onready var badge: IconField = %BadgeIcon
var _updating := false


func _ready() -> void:
	for pair in [[%KindOption, EFFECT_KINDS], [%UnitOption, DURATION_UNITS], [%StackOption, STACK_MODES]]:
		for item in pair[1]:
			pair[0].add_item(item[1])
			pair[0].set_item_metadata(pair[0].item_count - 1, item[0])
	for input in [%NameInput, %TagsInput, %DescInput, %IdInput]: input.text_changed.connect(func(_t): _changed())
	%KindOption.item_selected.connect(func(_i):
		set_form(kind() == "form")
		if not _updating: kind_changed.emit()
		_changed())
	for option in [%UnitOption, %StackOption]: option.item_selected.connect(func(_i): _changed())
	for spin in [%DurationSpin, %MaxStacksSpin, %PrioritySpin]: spin.value_changed.connect(func(_v): _changed())
	for check in [%CombatOnly, %ClearOnDeath]: check.toggled.connect(func(_v): _changed())
	badge.changed.connect(_changed)


func bind(effect: Dictionary) -> void:
	_updating = true
	var id := str(effect.get("id", ""))
	%NameInput.text = str(effect.get("name", id))
	%IdLabel.text = id
	%IdInput.text = id
	%IdLabel.tooltip_text = "Scripts refer to this effect as StatusEffect.%s. The ID stays fixed so callers keep working; Duplicate makes a copy with a new ID." % id
	_select(%KindOption, str(effect.get("kind", "buff")))
	%TagsInput.text = ", ".join((effect.get("tags", []) as Array).map(func(t): return str(t)))
	%DescInput.text = str(effect.get("description", ""))
	badge.set_resource(str(effect.get("iconResource", "")))
	%DurationSpin.set_value_no_signal(int(effect.get("defaultDuration", 0)))
	_select(%UnitOption, str(effect.get("durationUnit", "rounds")))
	_select(%StackOption, str(effect.get("stackMode", "refresh")))
	%MaxStacksSpin.set_value_no_signal(maxi(1, int(effect.get("maxStacks", 1))))
	%PrioritySpin.set_value_no_signal(int(effect.get("formPriority", 0)))
	%CombatOnly.set_pressed_no_signal(bool(effect.get("combatOnly", false)))
	%ClearOnDeath.set_pressed_no_signal(bool(effect.get("clearOnDeath", true)))
	set_form(kind() == "form")
	_updating = false


## Writes the card's fields into `out`; a saved effect keeps its ID.
func read_into(out: Dictionary) -> void:
	if %IdInput.visible: out["id"] = %IdInput.text.strip_edges()
	out["name"] = display_name()
	out["description"] = %DescInput.text.strip_edges()
	out["iconResource"] = badge.resource
	out["kind"] = kind()
	var tags: Array = []
	for part in %TagsInput.text.split(","):
		var clean: String = part.strip_edges().to_lower()
		if not clean.is_empty() and not tags.has(clean): tags.append(clean)
	out["tags"] = tags
	out["combatOnly"] = %CombatOnly.button_pressed
	out["clearOnDeath"] = %ClearOnDeath.button_pressed
	out["defaultDuration"] = int(%DurationSpin.value)
	out["durationUnit"] = _meta(%UnitOption, "rounds")
	out["stackMode"] = _meta(%StackOption, "refresh")
	out["maxStacks"] = maxi(1, int(%MaxStacksSpin.value))
	out["formPriority"] = int(%PrioritySpin.value)


func display_name() -> String: return %NameInput.text.strip_edges()
func kind() -> String: return _meta(%KindOption, "buff")
func kind_text() -> String: return %KindOption.get_item_text(%KindOption.selected) if %KindOption.selected >= 0 else kind()


func set_id_editable(editable: bool) -> void:
	%IdInput.visible = editable
	%IdLabel.visible = not editable


func set_form(is_form: bool) -> void:
	%PrioritySpin.editable = is_form
	%PrioritySpin.tooltip_text = "Highest priority wins when several forms are active." if is_form else "Applies only to Form (shapeshift) effects."


## The control an issue on record field `key` belongs to.
func issue_control(key: String) -> Control:
	match key:
		"name": return %NameInput
		"id": return %IdInput if %IdInput.visible else %IdLabel
		"description": return %DescInput
		"tags": return %TagsInput
		"iconResource": return badge
		"defaultDuration": return %DurationSpin
		"maxStacks": return %MaxStacksSpin
	return null


func _changed() -> void:
	if not _updating: changed.emit()


static func _select(option: OptionButton, value: String) -> void:
	for index in option.item_count:
		if str(option.get_item_metadata(index)) == value:
			option.select(index)
			return
	if option.item_count > 0: option.select(0)


static func _meta(option: OptionButton, fallback: String) -> String:
	return str(option.get_item_metadata(option.selected)) if option.selected >= 0 else fallback
