class_name ProvidenceStatusEffectFormOverlay
extends PanelContainer
## Form appearance & rules section of a Status Effect. The fixed layout lives in
## status_effect_form_overlay.tscn; overrides, natural attacks, custom slots and
## granted spells are listed here because they change with the effect. A
## non-Form effect shows one line explaining the section instead.

signal overlay_changed

const IconField = preload("res://src/status_effect_icon_field.gd")
const CLASSIC_SAVES := ["magic", "charm", "heat", "cold", "electric", "chemical", "mental", "special"]
const DEFAULT_STATS := ["brawn", "armor", "magic_resistance", "maximum_movement", "to_hit", "damage_bonus"]

var _active := false
var _updating := false
var _known_stats: Array = []
var _overlay: Dictionary = {}
var _spell_names: Dictionary = {}
var _spell_rows: Array = []
# Damage type -> natural attacks across the scenario's saved effects.
var _damage_types: Dictionary = {}
var _slot_buttons: Dictionary = {}
var _school_buttons: Dictionary = {}


func _ready() -> void:
	for flow_store in [[%SlotFlow, _slot_buttons], [%SchoolFlow, _school_buttons]]:
		for button: Button in flow_store[0].get_children():
			flow_store[1][str(button.get_meta("slug"))] = button
			button.toggled.connect(func(_v): _emit_changed())
	for field: IconField in [%Portrait, %Token]: field.changed.connect(_emit_changed)
	%SuppressGear.toggled.connect(func(_v): _emit_changed())
	%AddSlot.pressed.connect(_add_custom_slot)
	%OverrideKind.item_selected.connect(func(_i): _populate_override_keys())
	%AddOverride.pressed.connect(_add_override)
	%AddAttack.pressed.connect(_add_attack)
	%GrantSpell.pressed.connect(_open_spell_popup)
	%SpellSearch.text_changed.connect(func(_t): _fill_spell_list())
	%SpellList.item_activated.connect(_grant_spell)
	%AttackType.text_changed.connect(func(_t): _show_type_note())
	%UsedTypes.get_popup().index_pressed.connect(func(index: int):
		%AttackType.text = str(%UsedTypes.get_popup().get_item_metadata(index))
		_show_type_note())
	_populate_override_keys()


func icon_field(slot: String) -> IconField:
	return %Portrait if slot == "portrait" else %Token if slot == "token" else null


func set_known_stats(stats: Array) -> void:
	_known_stats = stats.duplicate()
	_populate_override_keys()


func set_damage_types(counts: Dictionary) -> void:
	_damage_types = counts.duplicate()
	var popup: PopupMenu = %UsedTypes.get_popup()
	popup.clear()
	for type in _damage_types:
		popup.add_item("%s · %d attack%s" % [type, int(_damage_types[type]), "" if int(_damage_types[type]) == 1 else "s"])
		popup.set_item_metadata(popup.item_count - 1, str(type))
	%UsedTypes.disabled = _damage_types.is_empty()
	_show_type_note()


func set_spell_choices(rows: Array) -> void:
	_spell_rows = rows.filter(func(row): return not row.get("empty", false))
	_spell_names.clear()
	for row in _spell_rows: _spell_names[str(row.identity)] = "%s (%d)" % [str(row.name), int(row.classicId)]
	if is_node_ready(): _render_granted_spells()


func set_state(is_form: bool, kind_label: String, overlay: Variant) -> void:
	_updating = true
	_active = is_form
	_overlay = _normalize_overlay(overlay) if is_form else {}
	%Inactive.visible = not is_form
	%Active.visible = is_form
	%InactiveText.text = "Not used by %s effects. Change the effect kind to Form (shapeshift) to override portraits, gear and natural attacks." % kind_label.to_lower()
	if is_form:
		%Portrait.set_resource(str(_overlay.get("portraitResource", "")))
		%Token.set_resource(str(_overlay.get("combatIconResource", "")))
		%SuppressGear.set_pressed_no_signal(bool(_overlay.get("suppressEquipment", false)))
		var locked: Array = _overlay.get("lockedSlots", [])
		for slug: String in _slot_buttons: (_slot_buttons[slug] as Button).set_pressed_no_signal(locked.has(slug))
		_render_custom_slots()
		var schools: Array = _overlay.get("suppressedSpellSchools", [])
		for slug: String in _school_buttons: (_school_buttons[slug] as Button).set_pressed_no_signal(schools.has(slug))
		_render_overrides()
		_render_attacks()
		_render_granted_spells()
	_updating = false


func read_overlay() -> Variant:
	if not _active: return null
	var out := _overlay.duplicate(true)
	out["portraitResource"] = %Portrait.resource
	out["combatIconResource"] = %Token.resource
	out["suppressEquipment"] = %SuppressGear.button_pressed
	var locked: Array = []
	for slug: String in _slot_buttons:
		if (_slot_buttons[slug] as Button).button_pressed: locked.append(slug)
	for existing in _overlay.get("lockedSlots", []):
		if not _slot_buttons.has(str(existing)) and not locked.has(str(existing)): locked.append(str(existing))
	out["lockedSlots"] = locked
	out["suppressedSpellSchools"] = _school_buttons.keys().filter(func(slug): return (_school_buttons[slug] as Button).button_pressed)
	return out


## The control an issue on `path` (below "formOverlay") belongs to, if shown.
func issue_control(path: Array) -> Control:
	match str(path[0]) if not path.is_empty() else "":
		"lockedSlots": return %SlotFlow
		"suppressedSpellSchools": return %SchoolFlow
		"statOverrides", "saveOverrides": return %OverrideKey
		"attackOverrides":
			var index := int(path[1]) if path.size() > 1 else -1
			if index >= 0 and index < %Attacks.get_child_count(): return %Attacks.get_child(index).get_child(0)
	return null


func summary_line() -> String:
	if not _active: return ""
	var parts: Array[String] = []
	var stats: Dictionary = _overlay.get("statOverrides", {})
	for k in stats.keys(): parts.append("%s %d" % [_pretty(str(k)), int(stats[k])])
	var attacks: Array = _overlay.get("attackOverrides", [])
	if not attacks.is_empty(): parts.append("%d natural attack%s" % [attacks.size(), "" if attacks.size() == 1 else "s"])
	var schools: Array = _overlay.get("suppressedSpellSchools", [])
	if not schools.is_empty(): parts.append("%d spell school%s suppressed" % [schools.size(), "" if schools.size() == 1 else "s"])
	if bool(_overlay.get("suppressEquipment", false)): parts.append("gear suppressed")
	return " · ".join(parts)


func _normalize_overlay(raw: Variant) -> Dictionary:
	var src: Dictionary = raw if raw is Dictionary else {}
	return {
		"portraitResource": str(src.get("portraitResource", "")),
		"combatIconResource": str(src.get("combatIconResource", "")),
		"suppressEquipment": bool(src.get("suppressEquipment", false)),
		"lockedSlots": (src.get("lockedSlots", []) as Array).duplicate(),
		"statOverrides": (src.get("statOverrides", {}) as Dictionary).duplicate(true),
		"saveOverrides": (src.get("saveOverrides", {}) as Dictionary).duplicate(true),
		"attackOverrides": (src.get("attackOverrides", []) as Array).duplicate(true),
		"grantedSpells": (src.get("grantedSpells", []) as Array).duplicate(),
		"suppressedSpellSchools": (src.get("suppressedSpellSchools", []) as Array).duplicate(),
	}


# A type no other attack uses is often a typo of one that is; say so before it spreads.
func _show_type_note() -> void:
	var type: String = %AttackType.text.strip_edges()
	var used := _damage_types.has(type) or _effect_uses_type(type)
	%TypeNote.visible = not type.is_empty() and not used and not _damage_types.is_empty()
	%TypeNote.text = "No other attack in this scenario uses “%s”. Choose a used type to keep resistances consistent." % type


func _effect_uses_type(type: String) -> bool:
	return (_overlay.get("attackOverrides", []) as Array).any(func(attack): return str(attack.get("damageType", "")) == type)


func _open_spell_popup() -> void:
	%SpellSearch.text = ""
	_fill_spell_list()
	%SpellPopup.popup_centered()
	%SpellSearch.grab_focus()


func _fill_spell_list() -> void:
	%SpellList.clear()
	var query: String = %SpellSearch.text.strip_edges().to_lower()
	for row in _spell_rows:
		var label := str(_spell_names[str(row.identity)])
		if query.is_empty() or label.to_lower().contains(query):
			%SpellList.add_item(label)
			%SpellList.set_item_metadata(%SpellList.item_count - 1, str(row.identity))


func _grant_spell(index: int) -> void:
	var identity := str(%SpellList.get_item_metadata(index))
	var spells: Array = _overlay.get("grantedSpells", [])
	if not spells.has(identity):
		spells.append(identity)
		_overlay["grantedSpells"] = spells
	%SpellPopup.hide()
	_render_granted_spells()
	_emit_changed()


func _populate_override_keys() -> void:
	if not is_node_ready(): return
	%OverrideKey.clear()
	var source: Array = CLASSIC_SAVES if %OverrideKind.selected == 1 else (_known_stats if not _known_stats.is_empty() else DEFAULT_STATS)
	for key in source:
		%OverrideKey.add_item(_pretty(str(key)))
		%OverrideKey.set_item_metadata(%OverrideKey.item_count - 1, str(key))


func _add_custom_slot() -> void:
	var slug: String = %CustomSlotInput.text.strip_edges().to_lower()
	if slug.is_empty(): return
	var locked: Array = _overlay.get("lockedSlots", [])
	if not locked.has(slug) and locked.size() < 32:
		locked.append(slug)
		_overlay["lockedSlots"] = locked
		if _slot_buttons.has(slug): (_slot_buttons[slug] as Button).set_pressed_no_signal(true)
	%CustomSlotInput.text = ""
	_render_custom_slots()
	_emit_changed()


func _render_custom_slots() -> void:
	_clear(%CustomSlots)
	for raw in _overlay.get("lockedSlots", []):
		var slug := str(raw)
		if _slot_buttons.has(slug): continue
		%CustomSlots.add_child(_chip(slug, func():
			(_overlay["lockedSlots"] as Array).erase(slug)
			_render_custom_slots()
			_emit_changed()))
	%CustomSlots.visible = %CustomSlots.get_child_count() > 0


func _add_override() -> void:
	if %OverrideKey.item_count == 0: return
	var bucket := "saveOverrides" if %OverrideKind.selected == 1 else "statOverrides"
	var map: Dictionary = _overlay.get(bucket, {})
	map[str(%OverrideKey.get_item_metadata(%OverrideKey.selected))] = int(%OverrideValue.value)
	_overlay[bucket] = map
	_render_overrides()
	_emit_changed()


func _add_attack() -> void:
	var attacks: Array = _overlay.get("attackOverrides", [])
	var name: String = %AttackName.text.strip_edges()
	var type: String = %AttackType.text.strip_edges()
	attacks.append({
		"name": name if not name.is_empty() else "Natural attack",
		"attacks": int(%AttackCount.value), "diceCount": int(%DiceCount.value),
		"diceSides": int(%DieSides.value), "damageBonus": int(%DamageBonus.value),
		"range": int(%AttackRange.value), "damageType": type if not type.is_empty() else "physical",
	})
	_overlay["attackOverrides"] = attacks
	%AttackName.text = ""
	_render_attacks()
	_emit_changed()


func _render_overrides() -> void:
	_clear(%Overrides)
	for pair in [["statOverrides", "Stat"], ["saveOverrides", "Save"]]:
		var map: Dictionary = _overlay.get(pair[0], {})
		for key in map.keys():
			%Overrides.add_child(_removable_row("%s · %s = %d" % [pair[1], _pretty(str(key)), int(map[key])], func():
				(_overlay[pair[0]] as Dictionary).erase(key)
				_render_overrides()
				_emit_changed()))


func _render_attacks() -> void:
	_clear(%Attacks)
	var attacks: Array = _overlay.get("attackOverrides", [])
	for idx in attacks.size():
		var atk: Dictionary = attacks[idx]
		var bonus := int(atk.get("damageBonus", 0))
		var text := "%s · %d× %dd%d%s · range %d · %s" % [str(atk.get("name", "Attack")), int(atk.get("attacks", 1)),
			int(atk.get("diceCount", 1)), int(atk.get("diceSides", 6)), "%+d" % bonus if bonus != 0 else "",
			int(atk.get("range", 1)), str(atk.get("damageType", "physical"))]
		%Attacks.add_child(_removable_row(text, func():
			(_overlay["attackOverrides"] as Array).remove_at(idx)
			_render_attacks()
			_emit_changed()))


func _render_granted_spells() -> void:
	_clear(%Spells)
	var spells: Array = _overlay.get("grantedSpells", [])
	for idx in spells.size():
		var identity := str(spells[idx])
		var label := str(_spell_names.get(identity, "Spell %s" % identity.trim_prefix("classic.spell.")))
		%Spells.add_child(_chip(label, func():
			(_overlay["grantedSpells"] as Array).remove_at(idx)
			_render_granted_spells()
			_emit_changed()))


static func _clear(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


static func _removable_row(text: String, remove: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var button := Button.new()
	button.text = "Remove"
	button.pressed.connect(remove)
	row.add_child(button)
	return row


static func _chip(text: String, remove: Callable) -> Button:
	var chip := Button.new()
	chip.text = "%s  ×" % text
	chip.tooltip_text = "Remove %s" % text
	chip.pressed.connect(remove)
	return chip


static func _pretty(slug: String) -> String:
	return slug.replace("_", " ").replace("-", " ").capitalize()


func _emit_changed() -> void:
	if not _updating: overlay_changed.emit()
