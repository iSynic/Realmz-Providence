extends RefCounted
## The Inherited Classic Traits and Stat Modifiers cards of a Status Effect.
## Their rows follow the record, so they are built at runtime (recorded grammar
## debt). The cards hold a working copy of the traits and modifiers; the editor
## owns the draft and reads them back with `read_into`.

signal changed

const MODIFIER_OPS := [["add", "Add (+)"], ["mul-pct", "Multiply (%)"], ["set-min", "At least"], ["set-max", "At most"]]
const CLASSIC_TRAITS := [
	["runs-away", "Runs Away (Fear)"], ["helpless", "Helpless"], ["tangled", "Tangled"], ["cursed", "Cursed"],
	["slow", "Slow"], ["speedy", "Speedy"], ["invisible", "Invisible"], ["petrified", "Petrified"],
	["blind", "Blind"], ["confused", "Confused"], ["silenced", "Silenced"], ["charmed", "Charmed"], ["berserk", "Berserk"],
]
const FALLBACK_STATS := ["brawn", "armor", "magic_resistance", "maximum_movement", "to_hit", "damage_bonus"]

var traits_heading: Label
var _trait_buttons: Dictionary = {}
var _traits_callout: Label
var _modifiers_heading: Label
var _modifiers_box: VBoxContainer
var _modifiers: Array = []
var _known_stats: Array = []


## `card` makes a titled card and returns its body.
func build(card: Callable) -> void:
	_build_traits(card.call("INHERITED CLASSIC TRAITS"))
	_build_modifiers(card.call("STAT MODIFIERS"))


func set_known_stats(stats: Array) -> void:
	_known_stats = stats.duplicate()


func bind(effect: Dictionary) -> void:
	var active: Array = effect.get("impliesConditions", [])
	for slug: String in _trait_buttons: (_trait_buttons[slug] as Button).set_pressed_no_signal(active.has(slug))
	_refresh_callout()
	_modifiers = (effect.get("modifiers", []) as Array).duplicate(true)
	_render_modifiers()


func read_into(out: Dictionary) -> void:
	out["impliesConditions"] = CLASSIC_TRAITS.filter(func(pair): return (_trait_buttons[pair[0]] as Button).button_pressed).map(func(pair): return pair[0])
	out["modifiers"] = _modifiers.duplicate(true)


func active_trait_count() -> int:
	return _trait_buttons.values().filter(func(b): return b.button_pressed).size()


func modifier_count() -> int:
	return _modifiers.size()


## The value field of modifier `index`, where an issue on that modifier is shown.
func modifier_control(index: int) -> Control:
	if index < 0 or index >= _modifiers_box.get_child_count(): return null
	for child in _modifiers_box.get_child(index).get_children():
		if child is SpinBox: return child
	return null


func _build_traits(body: VBoxContainer) -> void:
	traits_heading = body.get_child(0).get_child(0) as Label
	traits_heading.tooltip_text = "Each chosen trait applies its built-in Realmz condition behavior."
	traits_heading.mouse_filter = Control.MOUSE_FILTER_PASS
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 4)
	flow.add_theme_constant_override("v_separation", 6)
	body.add_child(flow)
	for pair in CLASSIC_TRAITS:
		var btn := Button.new()
		btn.text = pair[1]
		btn.toggle_mode = true
		btn.toggled.connect(func(_v): _refresh_callout(); changed.emit())
		flow.add_child(btn)
		_trait_buttons[pair[0]] = btn
	_traits_callout = Label.new()
	_traits_callout.visible = false
	_traits_callout.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_traits_callout.theme_type_variation = &"RuleNotice"
	body.add_child(_traits_callout)


func _build_modifiers(body: VBoxContainer) -> void:
	_modifiers_heading = body.get_child(0).get_child(0) as Label
	var add := Button.new()
	add.text = "+ Add modifier"
	add.pressed.connect(_add_modifier)
	body.get_child(0).add_child(add)
	_modifiers_box = VBoxContainer.new()
	_modifiers_box.add_theme_constant_override("separation", 6)
	body.add_child(_modifiers_box)


func _refresh_callout() -> void:
	var active: Array[String] = []
	for pair in CLASSIC_TRAITS:
		if (_trait_buttons[pair[0]] as Button).button_pressed: active.append(pair[1])
	traits_heading.text = "INHERITED CLASSIC TRAITS · %d" % active.size()
	_traits_callout.visible = not active.is_empty()
	if not active.is_empty():
		_traits_callout.text = "%s: affected actors also follow the built-in Realmz condition rules, alongside this effect's modifiers and hooks." % " + ".join(active)


func _stats() -> Array:
	return _known_stats if not _known_stats.is_empty() else FALLBACK_STATS


func _add_modifier() -> void:
	_modifiers.append({"stat": str(_stats()[0]), "op": "add", "value": 1, "perStack": false})
	_render_modifiers()
	changed.emit()


func _render_modifiers() -> void:
	for c in _modifiers_box.get_children():
		_modifiers_box.remove_child(c)
		c.queue_free()
	_modifiers_heading.text = "STAT MODIFIERS · %d" % _modifiers.size()
	for idx in _modifiers.size(): _modifiers_box.add_child(_modifier_row(idx, _modifiers[idx], _stats()))


func _modifier_row(idx: int, m: Dictionary, stats: Array) -> HBoxContainer:
	var row := HBoxContainer.new()
	var stat_opt := _options(stats.map(func(s): return [str(s), str(s).replace("_", " ").capitalize()]))
	stat_opt.custom_minimum_size = Vector2(180, 0)
	_select_option_by_meta(stat_opt, str(m.get("stat", stats[0])))
	m["stat"] = _selected_meta(stat_opt, str(stats[0]))
	stat_opt.item_selected.connect(func(_i): _set_modifier(idx, "stat", _selected_meta(stat_opt, str(stats[0]))))
	var op_opt := _options(MODIFIER_OPS)
	op_opt.custom_minimum_size = Vector2(140, 0)
	_select_option_by_meta(op_opt, str(m.get("op", "add")))
	op_opt.item_selected.connect(func(_i): _set_modifier(idx, "op", _selected_meta(op_opt, "add")))
	var value := SpinBox.new()
	value.min_value = -999
	value.max_value = 999
	value.custom_minimum_size = Vector2(96, 0)
	value.set_value_no_signal(int(m.get("value", 0)))
	value.value_changed.connect(func(v: float): _set_modifier(idx, "value", int(v)))
	var per_stack := CheckBox.new()
	per_stack.text = "Scale per stack"
	per_stack.tooltip_text = "Multiply this modifier by the active stack count"
	per_stack.set_pressed_no_signal(bool(m.get("perStack", false)))
	per_stack.toggled.connect(func(v: bool): _set_modifier(idx, "perStack", v))
	var remove := Button.new()
	remove.text = "Remove"
	remove.pressed.connect(func():
		_modifiers.remove_at(idx)
		_render_modifiers()
		changed.emit())
	for control in [stat_opt, op_opt, value, per_stack, remove]: row.add_child(control)
	return row


func _set_modifier(idx: int, key: String, value: Variant) -> void:
	_modifiers[idx][key] = value
	changed.emit()


static func _options(items: Array) -> OptionButton:
	var opt := OptionButton.new()
	opt.fit_to_longest_item = false
	opt.clip_text = true
	for pair in items:
		opt.add_item(pair[1])
		opt.set_item_metadata(opt.item_count - 1, pair[0])
	return opt


static func _select_option_by_meta(opt: OptionButton, meta: String) -> void:
	for i in opt.item_count:
		if str(opt.get_item_metadata(i)) == meta:
			opt.select(i)
			return
	if opt.item_count > 0: opt.select(0)


static func _selected_meta(opt: OptionButton, fallback: String) -> String:
	return str(opt.get_item_metadata(opt.selected)) if opt.selected >= 0 else fallback
