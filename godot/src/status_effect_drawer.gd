class_name ProvidenceStatusEffectDrawer
extends PanelContainer
## Right-hand drawer for Status Effects & Forms:
## - Hooks: the bound lifecycle hooks, plus "+ Bind hook…" for the other moments.
## - Used by: derived callers with one-click navigation.
## Hooks run instantly (they cannot prompt the player), so only Instant actions bind.

signal hook_binding_changed(hook_key: String, action_id: String)
signal open_script_requested(action_id: String)
## Asks to stage a new Instant Scenario Action bound to `hook_key`; Apply creates it.
signal new_hook_action_requested(hook_key: String)
signal caller_open_requested(source_identity: String)

const HOOK_GROUPS := [
	["Applied & cleanup", [["onApply", "On apply"], ["onExpire", "On expire"], ["onDispel", "On dispel"]]],
	["Combat", [
		["onBattleStart", "On battle start"], ["onBattleEnd", "On battle end"],
		["onTurnStart", "On turn start"], ["onTurnEnd", "On turn end"],
		["onBeforeAttack", "Before attack"], ["onBeforeDamage", "Before damage"],
		["onAfterDamage", "After damage"], ["onActorDowned", "When the actor is downed"],
	]],
	["World time", [["onTimeTick", "On time tick"]]],
]

var _active_tab := "hooks"
var _hooks: Dictionary = {}
var _eligible_actions: Array = []
var _used_by: Array = []
# Hooks the author opened with "+ Bind hook…" that have no action yet.
var _pending: Array[String] = []
# Display names for Scenario Actions and spells, keyed by identity.
var _names: Dictionary = {}
# Actions staged for this draft: bound and named, created only by Apply.
var _staged: Array[String] = []
var _pickers: Dictionary = {}

var _tab_hooks: Button
var _tab_uses: Button
var _hooks_page: VBoxContainer
var _hooks_box: VBoxContainer
var _bind_menu: MenuButton
var _uses_scroll: ScrollContainer
var _uses_box: VBoxContainer


func _ready() -> void:
	theme_type_variation = &"ItemEquipmentPanel"
	clip_contents = true
	_build_ui()
	_select_tab("hooks")


## `keep_pending` keeps hooks the author opened but has not bound yet, for a
## reload of the same effect.
func set_data(hooks: Dictionary, eligible_actions: Array, used_by: Array, keep_pending := false) -> void:
	_hooks = hooks.duplicate(true)
	_eligible_actions = eligible_actions.duplicate(true)
	_used_by = used_by.duplicate(true)
	if not keep_pending: _pending.clear()
	_staged.clear()
	_render_hooks()
	_render_uses()


## Adds a staged action to the choices and binds it to `hook_key`.
func bind_staged_action(hook_key: String, action: Dictionary) -> void:
	var action_id := str(action.get("id", ""))
	if action_id.is_empty(): return
	if not _staged.has(action_id): _staged.append(action_id)
	if not _eligible_actions.any(func(row): return str(row.get("id", "")) == action_id): _eligible_actions.append(action.duplicate())
	_names[action_id] = str(action.get("name", action_id))
	_hooks[hook_key] = action_id
	_pending.erase(hook_key)
	hook_binding_changed.emit(hook_key, action_id)
	_render_hooks()


## Replaces staged action `old_id` with `action` after the effect was renamed.
## The editor already holds the new binding, so no change is emitted.
func restage_action(hook_key: String, old_id: String, action: Dictionary) -> void:
	var action_id := str(action.get("id", ""))
	_staged.erase(old_id)
	_staged.append(action_id)
	_eligible_actions = _eligible_actions.filter(func(row): return str(row.get("id", "")) != old_id)
	_eligible_actions.append(action.duplicate())
	_names.erase(old_id)
	_names[action_id] = str(action.get("name", action_id))
	_hooks[hook_key] = action_id
	_render_hooks()


func action_ids() -> Array:
	return _eligible_actions.map(func(row): return str(row.get("id", "")))


## The action picker of a shown hook, where an issue on that binding is marked.
func hook_picker(hook_key: String) -> Control:
	var picker: Control = _pickers.get(hook_key)
	return picker if is_instance_valid(picker) else null


static func hook_label(hook_key: String) -> String:
	for group in HOOK_GROUPS:
		for entry in group[1]:
			if entry[0] == hook_key: return entry[1]
	return hook_key


func set_names(names: Dictionary) -> void:
	_names = names.duplicate()
	_render_hooks()
	_render_uses()


func show_tab(tab_name: String) -> void:
	_select_tab(tab_name)


func _build_ui() -> void:
	var root := VBoxContainer.new()
	add_child(root)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	root.add_child(tabs)
	_tab_hooks = _tab("Hooks", "hooks", tabs)
	_tab_uses = _tab("Used by", "uses", tabs)

	_hooks_page = VBoxContainer.new()
	_hooks_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_hooks_page)
	var info := Label.new()
	info.text = "Hooks run instantly and cannot prompt the player."
	info.theme_type_variation = &"RuleMuted"
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hooks_page.add_child(info)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hooks_page.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 10)
	scroll.add_child(content)
	_hooks_box = VBoxContainer.new()
	_hooks_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(_hooks_box)
	_bind_menu = MenuButton.new()
	_bind_menu.text = "+ Bind hook…"
	_bind_menu.flat = false
	_bind_menu.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bind_menu.get_popup().id_pressed.connect(_open_pending)
	content.add_child(_bind_menu)

	_uses_scroll = ScrollContainer.new()
	_uses_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_uses_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_uses_scroll)
	_uses_box = VBoxContainer.new()
	_uses_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_uses_scroll.add_child(_uses_box)


func _tab(text: String, key: String, parent: Control) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(func(): _select_tab(key))
	parent.add_child(button)
	return button


func _select_tab(tab_name: String) -> void:
	_active_tab = tab_name
	_tab_hooks.set_pressed_no_signal(tab_name == "hooks")
	_tab_uses.set_pressed_no_signal(tab_name == "uses")
	_hooks_page.visible = tab_name == "hooks"
	_uses_scroll.visible = tab_name == "uses"


func _render_hooks() -> void:
	for c in _hooks_box.get_children(): c.queue_free()
	_pickers.clear()
	var popup := _bind_menu.get_popup()
	popup.clear()
	var shown := 0
	for group in HOOK_GROUPS:
		var heading_added := false
		for entry in group[1]:
			var key: String = entry[0]
			if not str(_hooks.get(key, "")).is_empty() or key in _pending:
				if not heading_added:
					var heading := Label.new()
					heading.text = str(group[0]).to_upper()
					heading.theme_type_variation = &"ItemEquipmentHeading"
					_hooks_box.add_child(heading)
					heading_added = true
				_hooks_box.add_child(_hook_row(key, entry[1], str(_hooks.get(key, ""))))
				shown += 1
			else:
				popup.add_item("%s · %s" % [group[0], entry[1]], popup.item_count)
				popup.set_item_metadata(popup.item_count - 1, key)
	if shown == 0:
		var empty := Label.new()
		empty.text = "No hooks bound. Bind one to run a Scenario Action at a moment in this effect's life."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.theme_type_variation = &"RuleMuted"
		_hooks_box.add_child(empty)
	_bind_menu.disabled = popup.item_count == 0
	_tab_hooks.text = "Hooks · %d" % _bound_count()
	_tab_uses.text = "Used by · %d" % _used_by.size()


func _open_pending(id: int) -> void:
	_pending.append(str(_bind_menu.get_popup().get_item_metadata(_bind_menu.get_popup().get_item_index(id))))
	_render_hooks()


func _bound_count() -> int:
	return _hooks.values().filter(func(v): return not str(v).strip_edges().is_empty()).size()


func _hook_row(hook_key: String, label: String, bound_id: String) -> VBoxContainer:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	var top := HBoxContainer.new()
	col.add_child(top)
	var name_label := Label.new()
	name_label.text = label
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(name_label)
	if not bound_id.is_empty() and not _staged.has(bound_id):
		var open := Button.new()
		open.text = "Open ↗"
		open.tooltip_text = "Open the bound Scenario Action"
		open.pressed.connect(func(): open_script_requested.emit(bound_id))
		top.add_child(open)
	var unbind := Button.new()
	unbind.text = "Remove"
	unbind.tooltip_text = "Unbind this hook"
	unbind.pressed.connect(func():
		_pending.erase(hook_key)
		if bound_id.is_empty(): _render_hooks()
		else: hook_binding_changed.emit(hook_key, ""); _hooks.erase(hook_key); _render_hooks())
	top.add_child(unbind)
	_pickers[hook_key] = _action_picker(hook_key, bound_id)
	col.add_child(_pickers[hook_key])
	# Under the picker, so staging never widens the row.
	if _staged.has(bound_id):
		var note := Label.new()
		note.text = "New action · created on Apply"
		note.theme_type_variation = &"RuleMuted"
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(note)
	if bound_id.is_empty():
		var create := Button.new()
		create.text = "Create action for this hook"
		create.tooltip_text = "Bind a new Instant Scenario Action here. Apply creates it with this effect; open it afterwards to write its steps."
		create.pressed.connect(func(): new_hook_action_requested.emit(hook_key))
		col.add_child(create)
	return col


func _action_picker(hook_key: String, bound_id: String) -> OptionButton:
	var picker := OptionButton.new()
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.clip_text = true
	picker.fit_to_longest_item = false
	picker.add_item("Choose an action…")
	picker.set_item_metadata(0, "")
	var selected := 0
	for action in _eligible_actions:
		var aid := str(action.get("id", ""))
		var title := str(action.get("name", "")) if not str(action.get("name", "")).is_empty() else aid
		picker.add_item("%s (prompts · cannot bind)" % title if bool(action.get("yields", false)) else title)
		picker.set_item_metadata(picker.item_count - 1, aid)
		picker.set_item_tooltip(picker.item_count - 1, "Scenario Action %s" % aid)
		picker.set_item_disabled(picker.item_count - 1, bool(action.get("yields", false)))
		if aid == bound_id: selected = picker.item_count - 1
	if not bound_id.is_empty() and selected == 0:
		picker.add_item("Missing action %s" % bound_id)
		selected = picker.item_count - 1
		picker.set_item_metadata(selected, bound_id)
	picker.select(selected)
	picker.item_selected.connect(func(idx: int):
		var chosen := str(picker.get_item_metadata(idx))
		_hooks[hook_key] = chosen
		_pending.erase(hook_key)
		hook_binding_changed.emit(hook_key, chosen)
		_tab_hooks.text = "Hooks · %d" % _bound_count())
	return picker


func _render_uses() -> void:
	for c in _uses_box.get_children(): c.queue_free()
	if _used_by.is_empty():
		var empty := Label.new()
		empty.text = "No spells, items or Scenario Actions use this status effect yet."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.theme_type_variation = &"RuleMuted"
		_uses_box.add_child(empty)
		return
	for ref in _used_by:
		var source := str(ref.get("source", ""))
		var card := Button.new()
		card.alignment = HORIZONTAL_ALIGNMENT_LEFT
		card.text = "%s\n%s ↗" % [format_caller(source), _friendly_field(str(ref.get("field", "")))]
		card.tooltip_text = "Open %s\n%s" % [format_caller(source), source]
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.pressed.connect(func(): caller_open_requested.emit(source))
		_uses_box.add_child(card)


static func _friendly_field(field: String) -> String:
	if field.is_empty(): return "Reference"
	if field.begins_with("body["):
		var step_num := field.get_slice("[", 1).get_slice("]", 0).to_int() + 1
		return "Step %d · %s" % [step_num, "Apply or check effect" if field.contains("effectId") else "Script reference"]
	return field.replace(".", " · ")


func format_caller(identity: String) -> String:
	for pair in [["scenario-action:", "Action · %s"], ["classic.spell.", "Spell · %s"], ["classic.item.", "Item %s"], ["classic.monster.", "Monster %s"]]:
		if identity.begins_with(pair[0]):
			var key := identity.trim_prefix(pair[0])
			return pair[1] % str(_names.get(identity, _names.get(key, key)))
	return identity
