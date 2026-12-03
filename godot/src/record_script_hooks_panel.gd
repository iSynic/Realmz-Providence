class_name ProvidenceRecordScriptHooksPanel
extends HBoxContainer
## Shared Phase 3 Record Script Hooks surface mounted inside Spells, Items, and
## Monsters (visible only in `Rebuilt Enhanced` mode). Implements accepted Stage E.2
## R2 Screens 2 & 4 with exact §7.2 `ctx` / outcome contracts and sync-yield diagnostics.

signal hooks_apply_requested(owner_kind: String, owner_id: String, hooks: Dictionary)
signal slot_selected(hook_key: String, bound_action_id: String)
signal open_script_requested(action_id: String)
signal open_status_effect_requested(effect_id: String)
signal new_action_requested(required_context: String)

const SLOT_META := {
	"onValidate": {
		"title": "Before Cast Check",
		"hint": "Runs before SP are spent · Returns allow / reason",
		"ctx": [["caster", "Actor", "Character casting the spell"], ["spellId", "String", "Qualified spell ID"], ["targets", "Array[Actor]", "Chosen target actors"], ["powerLevel", "int", "Selected power level (1–7)"], ["inCombat", "bool", "True during tactical battle"]],
		"outcome_name": "SpellValidationOutcome",
		"outcome": ["allow (bool) — Allow or block the cast", "reason (String) — Message shown when blocked"],
	},
	"onCast": {
		"title": "On Spell Cast",
		"hint": "Can prompt player · Returns cancel / refundSp / skipDefaultEffect",
		"ctx": [["caster", "Actor", "Character casting the spell"], ["spellId", "String", "Qualified spell ID"], ["targets", "Array[Actor]", "Chosen target actors"], ["targetCoord?", "Coord", "Target tile for area/summon spells"], ["powerLevel", "int", "Selected power level (1–7)"], ["inCombat", "bool", "True during tactical battle"]],
		"outcome_name": "SpellCastOutcome",
		"outcome": ["skipDefaultEffect (bool) — Skip built-in Classic spell effect", "cancel (bool) — Abort spell cast before resolving", "refundSp (bool) — Refund spent SP when cancelled"],
	},
	"onUse": {
		"title": "On Item Use",
		"hint": "Can prompt player · Returns cancel / consumeCharge / skipDefaultEffect",
		"ctx": [["actor", "Actor", "Character using the item"], ["itemId", "String", "Qualified item ID"], ["targets", "Array[Actor]", "Chosen target actors"], ["targetCoord?", "Coord", "Target tile for area/summon items"], ["inCombat", "bool", "True during tactical battle"]],
		"outcome_name": "ItemOutcome",
		"outcome": ["consumeCharge (bool) — Consume a charge/item use", "skipDefaultEffect (bool) — Skip built-in Classic item effect", "cancel (bool) — Abort item use"],
	},
	"onEquip": {
		"title": "On Equip",
		"hint": "Runs immediately when equipped · Returns cancel / reason",
		"ctx": [["actor", "Actor", "Character equipping item"], ["itemId", "String", "Qualified item ID"], ["slot", "String", "Target equipment slot"]],
		"outcome_name": "ItemOutcome",
		"outcome": ["cancel (bool) — Prevent equipping item", "reason (String) — Message shown when cancelled"],
	},
	"onUnequip": {
		"title": "On Unequip",
		"hint": "Runs immediately when unequipped · Returns cancel / reason",
		"ctx": [["actor", "Actor", "Character unequipping item"], ["itemId", "String", "Qualified item ID"], ["slot", "String", "Equipment slot"]],
		"outcome_name": "ItemOutcome",
		"outcome": ["cancel (bool) — Prevent removing item", "reason (String) — Message shown when cancelled"],
	},
	"chooseAiAction": {
		"title": "Choose AI Action",
		"hint": "Runs on monster activation · Returns MonsterDecision",
		"ctx": [["actor", "Actor", "Monster taking its turn"], ["round", "int", "Current battle round"], ["visibleEnemies", "Array[Actor]", "Visible party/ally targets"], ["visibleAllies", "Array[Actor]", "Visible monster allies"], ["hpPct", "int", "Current HP percentage (0–100)"]],
		"outcome_name": "MonsterDecision",
		"outcome": ["kind (String) — fallback, attack, cast, move, summon, flee, pass", "target? / spellId? / powerLevel? / coord? — Action payload"],
	},
	"onBattleStart": {
		"title": "On Battle Start",
		"hint": "Runs when combat begins",
		"ctx": [["actor", "Actor", "Participating actor"], ["battleId", "String", "Current battle ID"]],
		"outcome_name": "RuleModifier",
		"outcome": ["void or RuleModifier"],
	},
	"onBattleEnd": {
		"title": "On Battle End",
		"hint": "Runs when combat ends",
		"ctx": [["actor", "Actor", "Participating actor"], ["battleId", "String", "Battle ID"], ["outcome", "String", "victory, retreat, or defeat"]],
		"outcome_name": "RuleModifier",
		"outcome": ["void or RuleModifier"],
	},
	"onTurnStart": {
		"title": "On Turn Start",
		"hint": "Runs at start of actor's turn · Returns skipTurn?",
		"ctx": [["actor", "Actor", "Acting unit"], ["round", "int", "Current battle round"], ["effect?", "EffectInstance", "Active status effect (if effect-owned)"]],
		"outcome_name": "RuleModifier",
		"outcome": ["skipTurn (bool) — Skip this actor's turn"],
	},
	"onTurnEnd": {
		"title": "On Turn End",
		"hint": "Runs at end of actor's turn",
		"ctx": [["actor", "Actor", "Acting unit"], ["round", "int", "Current battle round"], ["effect?", "EffectInstance", "Active status effect (if effect-owned)"]],
		"outcome_name": "RuleModifier",
		"outcome": ["void or RuleModifier"],
	},
	"onBeforeAttack": {
		"title": "On Before Attack",
		"hint": "Runs before hit roll · Returns toHitDelta? / cancel?",
		"ctx": [["attacker", "Actor", "Attacking unit"], ["target", "Actor", "Defender"], ["weaponId?", "String", "Equipped weapon ID"], ["isMissile", "bool", "True for ranged attack"], ["toHitBonus", "int", "Current to-hit modifier"], ["effect?", "EffectInstance", "Active effect"]],
		"outcome_name": "RuleModifier",
		"outcome": ["toHitDelta (int) — Adjust to-hit roll", "cancel (bool) — Cancel the attack"],
	},
	"onBeforeDamage": {
		"title": "On Before Damage",
		"hint": "Runs before damage applies · Returns amountDelta / amountMultiplierPct / setAmount",
		"ctx": [["source?", "Actor", "Attacking or casting actor (optional)"], ["target", "Actor", "Incoming damage target"], ["amount", "int", "Incoming damage before hook mods"], ["damageType", "String", "physical, fire, cold, mental..."], ["isSpell", "bool", "True when damage came from a spell"], ["effect?", "EffectInstance", "Active status effect (if effect-owned)"]],
		"outcome_name": "RuleModifier",
		"outcome": ["amountDelta, amountMultiplierPct, setAmount (int)"],
	},
	"onAfterDamage": {
		"title": "On After Damage",
		"hint": "Runs after damage resolves",
		"ctx": [["source?", "Actor", "Damage source (optional)"], ["target", "Actor", "Damaged actor"], ["amountApplied", "int", "Final HP lost"], ["damageType", "String", "Damage category"], ["downed", "bool", "True if target dropped to 0 HP"], ["effect?", "EffectInstance", "Active effect"]],
		"outcome_name": "RuleModifier",
		"outcome": ["void or RuleModifier"],
	},
	"onActorDowned": {
		"title": "On Actor Downed",
		"hint": "Runs when actor reaches 0 HP",
		"ctx": [["source?", "Actor", "Attacker (optional)"], ["target", "Actor", "Downed actor"], ["amountApplied", "int", "Final blow damage"], ["damageType", "String", "Damage category"], ["downed", "bool", "Always true"], ["effect?", "EffectInstance", "Active effect"]],
		"outcome_name": "RuleModifier",
		"outcome": ["void or RuleModifier"],
	},
}

var _owner_kind := "spell"
var _owner_id := ""
var _owner_label := ""
var _slots: Array = []
var _draft_hooks: Dictionary = {}
var _diagnostics: Array = []
var _selected_slot_key := ""
var _preview_doc: Dictionary = {}
var _dirty := false

var _status_pill: Label
var _scope_hint: Label
var _new_btn: Button
var _apply_btn: Button
var _slots_box: VBoxContainer
var _linked_box: HFlowContainer
var _drawer_panel: PanelContainer
var _drawer_header: Label
var _drawer_diag_card: PanelContainer
var _drawer_diag_body: VBoxContainer
var _drawer_preview_card: PanelContainer
var _drawer_preview_title: Label
var _drawer_preview_code: Label
var _drawer_ctx_box: VBoxContainer
var _drawer_outcome_title: Label
var _drawer_outcome_label: Label
var _drawer_open_btn: Button


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 10)
	_build_ui()


func configure(owner_kind: String) -> void:
	_owner_kind = owner_kind
	if _scope_hint != null:
		_scope_hint.visible = owner_kind == "monster"
	if _drawer_panel != null:
		_drawer_panel.custom_minimum_size = Vector2(268 if owner_kind == "monster" else 310, 0)


func set_hooks_payload(payload: Dictionary, owner_label: String = "") -> void:
	_owner_kind = str(payload.get("ownerKind", _owner_kind))
	_owner_id = str(payload.get("ownerId", ""))
	_owner_label = owner_label if not owner_label.is_empty() else _owner_id
	_slots = (payload.get("slots", []) as Array).duplicate(true)
	_draft_hooks = (payload.get("hooks", {}) as Dictionary).duplicate(true)
	_diagnostics = (payload.get("diagnostics", []) as Array).duplicate(true)
	_dirty = false
	_apply_btn.disabled = true
	if _new_btn != null: _new_btn.disabled = false
	if _drawer_open_btn != null: _drawer_open_btn.disabled = false
	if _scope_hint != null:
		_scope_hint.visible = _owner_kind == "monster"

	if _selected_slot_key.is_empty() or not _has_slot(_selected_slot_key):
		_selected_slot_key = _pick_default_slot()
	_render_slots()
	_render_drawer()
	if not _selected_slot_key.is_empty():
		slot_selected.emit(_selected_slot_key, str(_draft_hooks.get(_selected_slot_key, "")))


func set_action_preview(doc: Dictionary) -> void:
	_preview_doc = doc.duplicate(true)
	_render_drawer()
	_render_linked_footer()


func bound_count() -> int:
	var n := 0
	for v in _draft_hooks.values():
		if not str(v).strip_edges().is_empty(): n += 1
	return n


func issue_count() -> int:
	var n := 0
	for slot in _slots:
		if _slot_error(slot) != "": n += 1
	return n


func clear_state() -> void:
	_owner_id = ""
	_slots.clear()
	_draft_hooks.clear()
	_diagnostics.clear()
	_preview_doc.clear()
	_dirty = false
	if _apply_btn != null: _apply_btn.disabled = true
	if _new_btn != null: _new_btn.disabled = true
	if _drawer_open_btn != null: _drawer_open_btn.disabled = true
	if _slots_box != null:
		for c in _slots_box.get_children():
			_slots_box.remove_child(c)
			c.queue_free()
	if _linked_box != null:
		for c in _linked_box.get_children():
			_linked_box.remove_child(c)
			c.queue_free()


func _build_ui() -> void:
	# Left main hooks pane
	var main := VBoxContainer.new()
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_theme_constant_override("separation", 8)
	add_child(main)

	var top_bar := PanelContainer.new()
	var tsb := StyleBoxFlat.new()
	tsb.bg_color = Color("#12161b")
	tsb.border_color = Color("#27313c")
	tsb.set_border_width_all(1)
	tsb.set_corner_radius_all(5)
	tsb.set_content_margin_all(7)
	top_bar.add_theme_stylebox_override("panel", tsb)
	main.add_child(top_bar)

	var tb_row := HBoxContainer.new()
	tb_row.add_theme_constant_override("separation", 8)
	top_bar.add_child(tb_row)
	var intro_col := VBoxContainer.new()
	intro_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tb_row.add_child(intro_col)
	var intro := Label.new()
	intro.text = "Attach reusable Scenario Actions to customize how this record resolves in Rebuilt. Unbound slots keep Classic mechanics."
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.custom_minimum_size = Vector2(10, 0)
	intro.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	intro.add_theme_font_size_override("font_size", 11)
	intro.add_theme_color_override("font_color", Color("#9eb1c2"))
	intro_col.add_child(intro)
	_scope_hint = Label.new()
	_scope_hint.text = "Applies across Novice, Normal, and Veteran (Normal / Monster / Mega) difficulty sets."
	_scope_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_scope_hint.custom_minimum_size = Vector2(10, 0)
	_scope_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scope_hint.visible = _owner_kind == "monster"
	_scope_hint.add_theme_font_size_override("font_size", 10)
	_scope_hint.add_theme_color_override("font_color", Color("#5eead4"))
	intro_col.add_child(_scope_hint)

	_status_pill = Label.new()
	_status_pill.text = "● All hooks valid"
	_status_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status_pill.add_theme_font_size_override("font_size", 11)
	_status_pill.add_theme_color_override("font_color", Color("#a7f3c3"))
	tb_row.add_child(_status_pill)

	_new_btn = Button.new()
	_new_btn.text = "+ New Action..."
	_new_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_new_btn.disabled = true
	_new_btn.pressed.connect(func():
		var ctx := "spell" if _owner_kind == "spell" else ("item" if _owner_kind == "item" else "monster-ai")
		new_action_requested.emit(ctx))
	tb_row.add_child(_new_btn)

	_apply_btn = Button.new()
	_apply_btn.text = "Apply Hooks"
	_apply_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_apply_btn.disabled = true
	_apply_btn.pressed.connect(func():
		hooks_apply_requested.emit(_owner_kind, _owner_id, _draft_hooks.duplicate(true)))
	tb_row.add_child(_apply_btn)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.clip_contents = true
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main.add_child(scroll)

	_slots_box = VBoxContainer.new()
	_slots_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slots_box.add_theme_constant_override("separation", 6)
	scroll.add_child(_slots_box)

	var footer := PanelContainer.new()
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = Color("#171b20")
	fsb.border_color = Color("#1d252e")
	fsb.set_border_width_all(1)
	fsb.set_corner_radius_all(5)
	fsb.set_content_margin_all(8)
	footer.add_theme_stylebox_override("panel", fsb)
	main.add_child(footer)
	_linked_box = HFlowContainer.new()
	_linked_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_linked_box.add_theme_constant_override("h_separation", 8)
	_linked_box.add_theme_constant_override("v_separation", 6)
	footer.add_child(_linked_box)

	# Right context & preview drawer (adapts cleanly for Monster Editor's dual inventories at 1600x900)
	_drawer_panel = PanelContainer.new()
	_drawer_panel.custom_minimum_size = Vector2(268 if _owner_kind == "monster" else 310, 0)
	_drawer_panel.clip_contents = true
	var dsb := StyleBoxFlat.new()
	dsb.bg_color = Color("#12161b")
	dsb.border_color = Color("#27313c")
	dsb.set_border_width_all(1)
	dsb.set_corner_radius_all(6)
	dsb.set_content_margin_all(10)
	_drawer_panel.add_theme_stylebox_override("panel", dsb)
	add_child(_drawer_panel)

	var dscroll := ScrollContainer.new()
	dscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_drawer_panel.add_child(dscroll)
	var dbody := VBoxContainer.new()
	dbody.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dbody.add_theme_constant_override("separation", 8)
	dscroll.add_child(dbody)

	_drawer_header = Label.new()
	_drawer_header.text = "HOOK PREVIEW & CONTEXT"
	_drawer_header.clip_text = true
	_drawer_header.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_drawer_header.custom_minimum_size = Vector2(10, 0)
	_drawer_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_drawer_header.add_theme_font_size_override("font_size", 10)
	_drawer_header.add_theme_color_override("font_color", Color("#9dcfff"))
	dbody.add_child(_drawer_header)

	# Crimson diagnostic card (shown when selected slot has a blocking sync-yield error)
	_drawer_diag_card = PanelContainer.new()
	_drawer_diag_card.visible = false
	var ersb := StyleBoxFlat.new()
	ersb.bg_color = Color("#27151a")
	ersb.border_color = Color("#c94a5f")
	ersb.set_border_width_all(1)
	ersb.set_corner_radius_all(5)
	ersb.set_content_margin_all(8)
	_drawer_diag_card.add_theme_stylebox_override("panel", ersb)
	dbody.add_child(_drawer_diag_card)
	_drawer_diag_body = VBoxContainer.new()
	_drawer_diag_body.add_theme_constant_override("separation", 5)
	_drawer_diag_card.add_child(_drawer_diag_body)

	# Read-only formatted script preview card
	_drawer_preview_card = PanelContainer.new()
	_drawer_preview_card.visible = false
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color("#0a1219")
	psb.border_color = Color("#27313c")
	psb.set_border_width_all(1)
	psb.set_corner_radius_all(5)
	psb.set_content_margin_all(8)
	_drawer_preview_card.add_theme_stylebox_override("panel", psb)
	dbody.add_child(_drawer_preview_card)
	var pcol := VBoxContainer.new()
	pcol.add_theme_constant_override("separation", 4)
	_drawer_preview_card.add_child(pcol)
	_drawer_preview_title = Label.new()
	_drawer_preview_title.add_theme_font_size_override("font_size", 10)
	_drawer_preview_title.add_theme_color_override("font_color", Color("#5eead4"))
	pcol.add_child(_drawer_preview_title)
	_drawer_preview_code = Label.new()
	_drawer_preview_code.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_drawer_preview_code.custom_minimum_size = Vector2(10, 0)
	_drawer_preview_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_drawer_preview_code.add_theme_font_size_override("font_size", 10)
	_drawer_preview_code.add_theme_color_override("font_color", Color("#edf4fb"))
	pcol.add_child(_drawer_preview_code)

	var ctx_hdr := Label.new()
	ctx_hdr.text = "AVAILABLE CONTEXT FIELDS (ctx)"
	ctx_hdr.add_theme_font_size_override("font_size", 10)
	ctx_hdr.add_theme_color_override("font_color", Color("#9eb1c2"))
	dbody.add_child(ctx_hdr)
	_drawer_ctx_box = VBoxContainer.new()
	_drawer_ctx_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_drawer_ctx_box.add_theme_constant_override("separation", 4)
	dbody.add_child(_drawer_ctx_box)

	_drawer_outcome_title = Label.new()
	_drawer_outcome_title.text = "OUTCOME FIELDS"
	_drawer_outcome_title.add_theme_font_size_override("font_size", 10)
	_drawer_outcome_title.add_theme_color_override("font_color", Color("#5eead4"))
	dbody.add_child(_drawer_outcome_title)
	_drawer_outcome_label = Label.new()
	_drawer_outcome_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_drawer_outcome_label.custom_minimum_size = Vector2(10, 0)
	_drawer_outcome_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_drawer_outcome_label.add_theme_font_size_override("font_size", 10)
	_drawer_outcome_label.add_theme_color_override("font_color", Color("#9eb1c2"))
	dbody.add_child(_drawer_outcome_label)

	_drawer_open_btn = Button.new()
	_drawer_open_btn.text = "Open Action in Scenario Actions ↗"
	_drawer_open_btn.clip_text = true
	_drawer_open_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_drawer_open_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_drawer_open_btn.visible = false
	_drawer_open_btn.pressed.connect(func():
		var aid := str(_draft_hooks.get(_selected_slot_key, ""))
		if not aid.is_empty(): open_script_requested.emit(aid))
	dbody.add_child(_drawer_open_btn)


func _render_slots() -> void:
	for c in _slots_box.get_children(): c.queue_free()
	var issues := issue_count()
	if issues > 0:
		_status_pill.text = "● %d hook issue%s" % [issues, "" if issues == 1 else "s"]
		_status_pill.add_theme_color_override("font_color", Color("#ff9cad"))
	else:
		_status_pill.text = "● All hooks valid (%d bound)" % bound_count()
		_status_pill.add_theme_color_override("font_color", Color("#a7f3c3"))

	var primary_keys := ["onValidate", "onCast", "onUse", "onEquip", "onUnequip", "chooseAiAction"]
	var unbound_combat: Array = []
	for slot in _slots:
		var key := str(slot.get("key", ""))
		var bound_id := str(_draft_hooks.get(key, ""))
		var is_primary := primary_keys.has(key)
		if is_primary or not bound_id.is_empty() or key == _selected_slot_key:
			_slots_box.add_child(_build_full_slot_card(slot))
		else:
			unbound_combat.append(slot)

	if not unbound_combat.is_empty():
		var hdr := Label.new()
		hdr.text = "OTHER COMBAT RULE HOOKS (%d UNBOUND)" % unbound_combat.size()
		hdr.add_theme_font_size_override("font_size", 10)
		hdr.add_theme_color_override("font_color", Color("#9eb1c2"))
		_slots_box.add_child(hdr)
		var grid := GridContainer.new()
		grid.columns = 3
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_theme_constant_override("h_separation", 6)
		grid.add_theme_constant_override("v_separation", 5)
		_slots_box.add_child(grid)
		for slot in unbound_combat:
			grid.add_child(_build_compact_unbound_slot(slot))
	_render_linked_footer()


func _build_full_slot_card(slot: Dictionary) -> PanelContainer:
	var key := str(slot.get("key", ""))
	var allows_yield := bool(slot.get("allowsYield", false))
	var bound_id := str(_draft_hooks.get(key, ""))
	var err_msg := _slot_error(slot)
	var is_selected := key == _selected_slot_key
	var meta: Dictionary = SLOT_META.get(key, {"title": key, "hint": "", "ctx": [], "outcome_name": "RuleModifier", "outcome": []})

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.clip_contents = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#27151a") if not err_msg.is_empty() else Color("#12161b")
	sb.border_color = Color("#c94a5f") if not err_msg.is_empty() else (Color("#14b8a6") if is_selected else Color("#27313c"))
	sb.set_border_width_all(2 if (not err_msg.is_empty() or is_selected) else 1)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(7)
	card.add_theme_stylebox_override("panel", sb)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.clip_contents = false
	body.add_theme_constant_override("separation", 5)
	card.add_child(body)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	body.add_child(top)
	var title_btn := Button.new()
	title_btn.flat = true
	title_btn.text = "%s (%s)" % [str(meta.title), key]
	title_btn.add_theme_font_size_override("font_size", 12)
	title_btn.add_theme_color_override("font_color", Color("#edf4fb"))
	title_btn.pressed.connect(func(): _select_slot(key))
	top.add_child(title_btn)

	var ybadge := Label.new()
	ybadge.text = "INTERACTIVE · PROMPTS OK" if allows_yield else "INSTANT · NO PROMPTS"
	ybadge.add_theme_font_size_override("font_size", 9)
	ybadge.add_theme_color_override("font_color", Color("#5eead4") if allows_yield else Color("#cfb7ff"))
	top.add_child(ybadge)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(spacer)

	var state_lbl := Label.new()
	if not err_msg.is_empty():
		state_lbl.text = "● Blocked"
		state_lbl.tooltip_text = "Blocked · Calls interactive prompt"
		state_lbl.add_theme_color_override("font_color", Color("#ff9cad"))
	elif not bound_id.is_empty():
		state_lbl.text = "● Ready"
		state_lbl.tooltip_text = "Ready · %s" % ("Interactive slot" if allows_yield else "Instant")
		state_lbl.add_theme_color_override("font_color", Color("#a7f3c3"))
	else:
		state_lbl.text = "Unbound"
		state_lbl.tooltip_text = "Unbound · Classic fallback"
		state_lbl.add_theme_color_override("font_color", Color("#6b7f93"))
	state_lbl.add_theme_font_size_override("font_size", 10)
	top.add_child(state_lbl)

	var picker_row := HBoxContainer.new()
	picker_row.clip_contents = false
	picker_row.add_theme_constant_override("separation", 8)
	body.add_child(picker_row)
	var picker := OptionButton.new()
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.fit_to_longest_item = false
	picker.clip_text = true
	picker.add_item("Unbound (use Classic mechanics)")
	picker.set_item_metadata(0, "")
	var sel_idx := 0
	for act in slot.get("eligibleActions", []):
		var aid := str(act.get("id", ""))
		var compat := bool(act.get("compatible", true))
		var caption := aid if compat else "%s  (contains blocking prompt!)" % aid
		picker.add_item(caption)
		var idx := picker.item_count - 1
		picker.set_item_metadata(idx, aid)
		if aid == bound_id: sel_idx = idx
	if not bound_id.is_empty() and sel_idx == 0:
		picker.add_item("%s (missing)" % bound_id)
		sel_idx = picker.item_count - 1
		picker.set_item_metadata(sel_idx, bound_id)
	picker.select(sel_idx)
	picker.item_selected.connect(func(idx: int):
		var chosen := str(picker.get_item_metadata(idx))
		if chosen.is_empty(): _draft_hooks.erase(key)
		else: _draft_hooks[key] = chosen
		_dirty = true
		_apply_btn.disabled = false
		_select_slot(key)
		_render_slots())
	picker_row.add_child(picker)

	var open_btn := Button.new()
	open_btn.text = "Open Script ↗"
	open_btn.disabled = bound_id.is_empty()
	open_btn.pressed.connect(func():
		if not bound_id.is_empty(): open_script_requested.emit(bound_id))
	picker_row.add_child(open_btn)

	var clr_btn := Button.new()
	clr_btn.text = "Clear"
	clr_btn.disabled = bound_id.is_empty()
	clr_btn.pressed.connect(func():
		_draft_hooks.erase(key)
		_dirty = true
		_apply_btn.disabled = false
		_render_slots()
		_render_drawer())
	picker_row.add_child(clr_btn)

	if not err_msg.is_empty():
		var err_box := PanelContainer.new()
		err_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var esb := StyleBoxFlat.new()
		esb.bg_color = Color("#1d0e13")
		esb.border_color = Color("#c94a5f")
		esb.set_border_width_all(1)
		esb.set_corner_radius_all(4)
		esb.set_content_margin_all(8)
		err_box.add_theme_stylebox_override("panel", esb)
		var ec := VBoxContainer.new()
		ec.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ec.add_theme_constant_override("separation", 3)
		err_box.add_child(ec)
		var eh := Label.new()
		eh.text = "Cannot pause combat during this instant calculation"
		eh.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		eh.custom_minimum_size = Vector2(10, 0)
		eh.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		eh.add_theme_font_size_override("font_size", 11)
		eh.add_theme_color_override("font_color", Color("#ff9cad"))
		ec.add_child(eh)
		var ed := Label.new()
		ed.text = err_msg
		ed.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ed.custom_minimum_size = Vector2(10, 0)
		ed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ed.add_theme_font_size_override("font_size", 10)
		ed.add_theme_color_override("font_color", Color("#edf4fb"))
		ec.add_child(ed)
		body.add_child(err_box)
	else:
		var ctx_names: Array[String] = []
		for item in meta.get("ctx", []): ctx_names.append("ctx.%s" % str(item[0]))
		var hint_lbl := Label.new()
		hint_lbl.text = "%s  ·  Available: %s" % [str(meta.hint), ", ".join(ctx_names)]
		hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint_lbl.custom_minimum_size = Vector2(10, 0)
		hint_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hint_lbl.add_theme_font_size_override("font_size", 10)
		hint_lbl.add_theme_color_override("font_color", Color("#9eb1c2"))
		body.add_child(hint_lbl)
	return card


func _build_compact_unbound_slot(slot: Dictionary) -> PanelContainer:
	var key := str(slot.get("key", ""))
	var meta: Dictionary = SLOT_META.get(key, {"title": key})
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#12161b")
	sb.border_color = Color("#1d252e")
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(5)
	card.add_theme_stylebox_override("panel", sb)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	card.add_child(row)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 0)
	row.add_child(col)
	var t := Label.new()
	t.text = str(meta.title)
	t.clip_text = true
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	t.add_theme_font_size_override("font_size", 10)
	col.add_child(t)
	var s := Label.new()
	s.text = "%s · Instant" % key
	s.clip_text = true
	s.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	s.add_theme_font_size_override("font_size", 9)
	s.add_theme_color_override("font_color", Color("#6b7f93"))
	col.add_child(s)
	var bind_btn := Button.new()
	bind_btn.text = "Bind"
	bind_btn.add_theme_font_size_override("font_size", 10)
	bind_btn.pressed.connect(func():
		_select_slot(key)
		_render_slots())
	row.add_child(bind_btn)
	return card


func _render_drawer() -> void:
	var slot := _find_slot(_selected_slot_key)
	var meta: Dictionary = SLOT_META.get(_selected_slot_key, {"title": _selected_slot_key, "ctx": [], "outcome_name": "RuleModifier", "outcome": []})
	var bound_id := str(_draft_hooks.get(_selected_slot_key, ""))
	var err_msg := _slot_error(slot) if not slot.is_empty() else ""
	_drawer_header.text = "HOOK DIAGNOSTIC & CONTEXT · %s" % _selected_slot_key if not err_msg.is_empty() else "PREVIEW & CONTEXT · %s" % _selected_slot_key

	# Diagnostic card
	_drawer_diag_card.visible = not err_msg.is_empty()
	for c in _drawer_diag_body.get_children():
		_drawer_diag_body.remove_child(c)
		c.queue_free()
	if not err_msg.is_empty():
		var h := Label.new()
		h.text = "WHY %s IS BLOCKED" % str(meta.title).to_upper()
		h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		h.custom_minimum_size = Vector2(10, 0)
		h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_theme_font_size_override("font_size", 10)
		h.add_theme_color_override("font_color", Color("#ff9cad"))
		_drawer_diag_body.add_child(h)
		var chain := _yield_chain_for_slot(slot, bound_id)
		if not chain.is_empty():
			var chain_lbl := Label.new()
			chain_lbl.text = "CALL CHAIN: %s -> %s -> %s" % [_selected_slot_key, bound_id, " -> ".join(chain)]
			chain_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			chain_lbl.custom_minimum_size = Vector2(10, 0)
			chain_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			chain_lbl.add_theme_font_size_override("font_size", 10)
			chain_lbl.add_theme_color_override("font_color", Color("#9dcfff"))
			_drawer_diag_body.add_child(chain_lbl)
		var m := Label.new()
		m.text = err_msg
		m.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		m.custom_minimum_size = Vector2(10, 0)
		m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		m.add_theme_font_size_override("font_size", 10)
		_drawer_diag_body.add_child(m)
		var fix := Label.new()
		fix.text = "HOW TO FIX: Move player prompts to an Action Point, Spell On Cast, or Item On Use — or replace the prompt with an instant stat check."
		fix.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		fix.custom_minimum_size = Vector2(10, 0)
		fix.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fix.add_theme_font_size_override("font_size", 10)
		fix.add_theme_color_override("font_color", Color("#ffd37a"))
		_drawer_diag_body.add_child(fix)
		if not bound_id.is_empty():
			var jb := Button.new()
			jb.text = "Edit %s ↗" % bound_id
			jb.tooltip_text = "Open '%s' in Scenario Actions" % bound_id
			jb.clip_text = true
			jb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			jb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			jb.pressed.connect(func(): open_script_requested.emit(bound_id))
			_drawer_diag_body.add_child(jb)
		# Dual jump: if a transitive helper action is in the call chain (e.g. `_offer_surrender`), jump directly to it too!
		if chain.size() >= 2:
			var helper_id := str(chain[chain.size() - 2])
			if not helper_id.is_empty() and helper_id != bound_id and not helper_id.ends_with("()"):
				var hb := Button.new()
				hb.text = "Edit %s ↗" % helper_id
				hb.tooltip_text = "Open yielding helper '%s' in Scenario Actions" % helper_id
				hb.clip_text = true
				hb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				hb.pressed.connect(func(): open_script_requested.emit(helper_id))
				_drawer_diag_body.add_child(hb)

	# Code preview card
	var preview_id := str((_preview_doc.get("action", {}) as Dictionary).get("id", _preview_doc.get("id", "")))
	var has_code := not bound_id.is_empty() and preview_id == bound_id and not str(_preview_doc.get("code", "")).is_empty()
	_drawer_preview_card.visible = err_msg.is_empty() and has_code
	if has_code:
		_drawer_preview_title.text = "%s  ·  READ-ONLY PREVIEW" % bound_id
		_drawer_preview_code.text = str(_preview_doc.get("code", ""))

	# Context fields
	for c in _drawer_ctx_box.get_children(): c.queue_free()
	for item in meta.get("ctx", []):
		var row := PanelContainer.new()
		var rsb := StyleBoxFlat.new()
		rsb.bg_color = Color("#0a1219")
		rsb.border_color = Color("#1d252e")
		rsb.set_border_width_all(1)
		rsb.set_corner_radius_all(4)
		rsb.set_content_margin_all(5)
		row.add_theme_stylebox_override("panel", rsb)
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 1)
		row.add_child(col)
		var top := HBoxContainer.new()
		col.add_child(top)
		var fn := Label.new()
		fn.text = "ctx.%s" % str(item[0])
		fn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fn.add_theme_font_size_override("font_size", 10)
		fn.add_theme_color_override("font_color", Color("#ffd37a"))
		top.add_child(fn)
		var ft := Label.new()
		ft.text = str(item[1])
		ft.add_theme_font_size_override("font_size", 10)
		ft.add_theme_color_override("font_color", Color("#9dcfff"))
		top.add_child(ft)
		var fd := Label.new()
		fd.text = str(item[2])
		fd.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		fd.custom_minimum_size = Vector2(10, 0)
		fd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fd.add_theme_font_size_override("font_size", 9)
		fd.add_theme_color_override("font_color", Color("#9eb1c2"))
		col.add_child(fd)
		_drawer_ctx_box.add_child(row)

	_drawer_outcome_title.text = "OUTCOME FIELDS (%s)" % str(meta.get("outcome_name", "RuleModifier"))
	_drawer_outcome_label.text = "\n".join(meta.get("outcome", []))
	_drawer_open_btn.visible = not bound_id.is_empty() and err_msg.is_empty()
	if _drawer_open_btn.visible:
		_drawer_open_btn.text = "Open in Scenario Actions ↗"
		_drawer_open_btn.tooltip_text = "Open '%s' in Scenario Actions" % bound_id


func _render_linked_footer() -> void:
	for c in _linked_box.get_children(): c.queue_free()
	var lbl := Label.new()
	lbl.text = "LINKED ACTIONS & EFFECTS:"
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.add_theme_color_override("font_color", Color("#9eb1c2"))
	_linked_box.add_child(lbl)
	var added := 0
	for ref in _preview_doc.get("references", []):
		var tid := str(ref.get("targetId", ""))
		if tid.begins_with("status-effect:"):
			var slug := tid.trim_prefix("status-effect:")
			var b := Button.new()
			b.text = "Status Effect · %s ↗" % slug
			b.pressed.connect(func(): open_status_effect_requested.emit(slug))
			_linked_box.add_child(b)
			added += 1
	for k in _draft_hooks.keys():
		var aid := str(_draft_hooks[k])
		if aid.is_empty(): continue
		var b := Button.new()
		b.text = "Action · %s ↗" % aid
		b.pressed.connect(func(): open_script_requested.emit(aid))
		_linked_box.add_child(b)
		added += 1
		if added >= 4: break
	if added == 0:
		var none := Label.new()
		none.text = "No Scenario Actions bound yet."
		none.add_theme_font_size_override("font_size", 10)
		none.add_theme_color_override("font_color", Color("#6b7f93"))
		_linked_box.add_child(none)


func _select_slot(key: String) -> void:
	_selected_slot_key = key
	slot_selected.emit(key, str(_draft_hooks.get(key, "")))
	_render_slots()
	_render_drawer()


func _has_slot(key: String) -> bool:
	return not _find_slot(key).is_empty()


func _find_slot(key: String) -> Dictionary:
	for s in _slots:
		if str(s.get("key", "")) == key: return s
	return {}


func _pick_default_slot() -> String:
	for s in _slots:
		if _slot_error(s) != "": return str(s.get("key", ""))
	for s in _slots:
		var k := str(s.get("key", ""))
		if not str(_draft_hooks.get(k, "")).is_empty(): return k
	return str(_slots[0].get("key", "")) if not _slots.is_empty() else ""


func _yield_chain_for_slot(slot: Dictionary, bound_id: String) -> Array:
	var bound_chain: Array = slot.get("boundYieldChain", []) as Array
	if not bound_chain.is_empty():
		return bound_chain
	for act in slot.get("eligibleActions", []):
		if str(act.get("id", "")) == bound_id:
			return act.get("yieldChain", []) as Array
	return []


func _slot_error(slot: Dictionary) -> String:
	var key := str(slot.get("key", ""))
	var bound_id := str(_draft_hooks.get(key, ""))
	if bound_id.is_empty(): return ""
	for d in _diagnostics:
		var msg := str(d.get("message", ""))
		if msg.contains("'%s'" % key) or msg.contains(bound_id):
			return msg
	if not bool(slot.get("allowsYield", false)):
		for act in slot.get("eligibleActions", []):
			if str(act.get("id", "")) == bound_id and not bool(act.get("compatible", true)):
				return "Action '%s' calls an interactive player prompt (directly or via a helper). Instant hooks must finish immediately without pausing combat." % bound_id
	return ""
