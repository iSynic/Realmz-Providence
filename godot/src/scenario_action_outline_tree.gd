class_name ProvidenceScenarioActionOutlineTree
extends VBoxContainer
## Renders a ScenarioActionRecord's canonical `body: Array[Dictionary]` AST as
## colored Providence step cards synchronized 1:1 with the GDScript Code View.
## Supports layperson step selection, reordering, removal, and adding new steps.

signal step_selected(path: Array, statement: Dictionary)
signal edit_step_requested(path: Array, statement: Dictionary)
signal body_changed(body: Array)
signal helper_open_requested(action_id: String)

const COLORS := {
	"show_text": Color("#eab308"),
	"choose": Color("#38bdf8"),
	"if": Color("#2b8fd8"),
	"loop": Color("#2b8fd8"),
	"call": Color("#14b8a6"),
	"state": Color("#c084fc"),
	"battle": Color("#f87171"),
	"grant": Color("#22c55e"),
	"gold": Color("#ffd37a"),
	"muted": Color("#27313c"),
	"selected_fill": Color("#10283d"),
	"focus": Color("#4f9ce6"),
	"inset": Color("#0a1219"),
	"surface": Color("#12161b"),
	"branch_fill": Color("#0d151e"),
	"strong": Color("#edf4fb"),
	"dim": Color("#9eb1c2"),
}

var _body: Array = []
var _selected_path: Array = []


func set_body(body: Array, keep_selection: bool = true) -> void:
	_body = body.duplicate(true)
	if not keep_selection or _statement_at(_selected_path).is_empty():
		_selected_path = [0] if not _body.is_empty() else []
	_rebuild()


func current_body() -> Array:
	return _body.duplicate(true)


func selected_path() -> Array:
	return _selected_path.duplicate()


func selected_statement() -> Dictionary:
	return _statement_at(_selected_path).duplicate(true)


func update_selected_statement(updated: Dictionary) -> void:
	if _selected_path.is_empty(): return
	var container := _container_for(_selected_path)
	var index := int(_selected_path.back())
	if index < 0 or index >= container.size(): return
	container[index] = updated.duplicate(true)
	_rebuild()
	body_changed.emit(_body.duplicate(true))


func append_template_step(template_kind: String, target_path: Array = []) -> void:
	var target := _body if target_path.is_empty() else _branch_array_at(target_path)
	var stmt := _make_template(template_kind)
	target.append(stmt)
	_selected_path = target_path + [target.size() - 1]
	_rebuild()
	step_selected.emit(_selected_path.duplicate(), stmt.duplicate(true))
	body_changed.emit(_body.duplicate(true))


func _rebuild() -> void:
	for child in get_children():
		child.queue_free()
	if _body.is_empty():
		var empty := Label.new()
		empty.text = "No steps yet. Use + Add Step above or insert a command from the Commands drawer."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.add_theme_color_override("font_color", COLORS.dim)
		add_child(empty)
		return
	_render_list(self, _body, [])


func _render_list(host: VBoxContainer, list: Array, prefix: Array) -> void:
	for idx in list.size():
		var stmt: Dictionary = list[idx] as Dictionary
		var path := prefix + [idx]
		host.add_child(_build_card(stmt, path, idx, list.size()))


func _build_card(stmt: Dictionary, path: Array, index: int, sibling_count: int) -> PanelContainer:
	var kind := str(stmt.get("kind", ""))
	var is_selected := path == _selected_path
	var border_color := _accent_for(stmt)
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style := StyleBoxFlat.new()
	style.bg_color = COLORS.selected_fill if is_selected else (COLORS.branch_fill if kind in ["if", "while", "for-each", "match-choice"] else COLORS.inset)
	style.border_color = COLORS.focus if is_selected else border_color
	var bw := 2 if is_selected else 1
	style.set_border_width_all(bw)
	style.set_corner_radius_all(5)
	style.set_content_margin_all(7)
	card.add_theme_stylebox_override("panel", style)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	card.add_child(vbox)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	vbox.add_child(header)

	var badge := Label.new()
	badge.text = _badge_for(stmt)
	badge.add_theme_color_override("font_color", _badge_color_for(stmt))
	badge.add_theme_font_size_override("font_size", 11)
	header.add_child(badge)

	var summary := Button.new()
	summary.flat = true
	summary.alignment = HORIZONTAL_ALIGNMENT_LEFT
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.text = _summary_for(stmt)
	summary.tooltip_text = summary.text
	summary.clip_text = true
	summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	summary.pressed.connect(func():
		_selected_path = path
		_rebuild()
		step_selected.emit(path.duplicate(), stmt.duplicate(true)))
	header.add_child(summary)

	if kind == "call-action":
		var open_btn := Button.new()
		open_btn.text = "Open"
		open_btn.tooltip_text = "Open helper action"
		open_btn.pressed.connect(func(): helper_open_requested.emit(str(stmt.get("action_id", ""))))
		header.add_child(open_btn)

	if is_selected:
		_add_step_controls(header, path, index, sibling_count)

	_append_nested_children(vbox, stmt, path)
	return card


func _add_step_controls(header: HBoxContainer, path: Array, index: int, count: int) -> void:
	var edit_btn := Button.new()
	edit_btn.text = "Edit"
	edit_btn.tooltip_text = "Edit step fields in Step inspector"
	var stmt_copy := _statement_at(path).duplicate(true)
	edit_btn.pressed.connect(func(): edit_step_requested.emit(path.duplicate(), stmt_copy))
	header.add_child(edit_btn)

	var up := Button.new()
	up.text = "↑"
	up.tooltip_text = "Move step up"
	up.disabled = index <= 0
	up.pressed.connect(func(): _move_step(path, -1))
	header.add_child(up)

	var down := Button.new()
	down.text = "↓"
	down.tooltip_text = "Move step down"
	down.disabled = index >= count - 1
	down.pressed.connect(func(): _move_step(path, 1))
	header.add_child(down)

	var del := Button.new()
	del.text = "×"
	del.tooltip_text = "Remove step"
	del.pressed.connect(func(): _delete_step(path))
	header.add_child(del)


func _append_nested_children(vbox: VBoxContainer, stmt: Dictionary, path: Array) -> void:
	var kind := str(stmt.get("kind", ""))
	match kind:
		"if":
			_add_branch_box(vbox, "THEN", stmt.get("then_body", []) as Array, path + ["then_body"])
			var else_body: Array = stmt.get("else_body", []) as Array
			if not else_body.is_empty():
				_add_branch_box(vbox, "ELSE", else_body, path + ["else_body"])
		"while", "for-each":
			_add_branch_box(vbox, "DO", stmt.get("body", []) as Array, path + ["body"])
		"match-choice":
			var arms: Array = stmt.get("arms", []) as Array
			for arm_idx in arms.size():
				var arm: Dictionary = arms[arm_idx] as Dictionary
				_add_branch_box(vbox, "WHEN \"%s\"" % str(arm.get("label", "")),
					arm.get("body", []) as Array, path + ["arms", arm_idx, "body"])


func _add_branch_box(parent: VBoxContainer, title: String, stmts: Array, branch_path: Array) -> void:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	parent.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	margin.add_child(box)

	var row := HBoxContainer.new()
	box.add_child(row)
	var lbl := Label.new()
	lbl.text = title
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_color_override("font_color", COLORS.dim)
	lbl.add_theme_font_size_override("font_size", 10)
	row.add_child(lbl)

	var add_btn := Button.new()
	add_btn.text = "+ Add step"
	add_btn.flat = true
	add_btn.pressed.connect(func(): append_template_step("show_text", branch_path))
	row.add_child(add_btn)

	_render_list(box, stmts, branch_path)


func _move_step(path: Array, delta: int) -> void:
	var container := _container_for(path)
	var idx := int(path.back())
	var next := idx + delta
	if next < 0 or next >= container.size(): return
	var item = container[idx]
	container[idx] = container[next]
	container[next] = item
	_selected_path = path.slice(0, path.size() - 1) + [next]
	_rebuild()
	step_selected.emit(_selected_path.duplicate(), (container[next] as Dictionary).duplicate(true))
	body_changed.emit(_body.duplicate(true))


func _delete_step(path: Array) -> void:
	var container := _container_for(path)
	var idx := int(path.back())
	if idx < 0 or idx >= container.size(): return
	container.remove_at(idx)
	_selected_path = [] if container.is_empty() else path.slice(0, path.size() - 1) + [mini(idx, container.size() - 1)]
	_rebuild()
	step_selected.emit(_selected_path.duplicate(), selected_statement())
	body_changed.emit(_body.duplicate(true))


func _container_for(path: Array) -> Array:
	if path.size() <= 1: return _body
	return _branch_array_at(path.slice(0, path.size() - 1))


func _branch_array_at(branch_path: Array) -> Array:
	var cursor: Variant = _body
	for token in branch_path:
		if cursor is Array and token is int and token >= 0 and token < cursor.size():
			cursor = cursor[token]
		elif cursor is Dictionary and token is String and cursor.has(token):
			cursor = cursor[token]
		else:
			return []
	return cursor if cursor is Array else []


func _statement_at(path: Array) -> Dictionary:
	if path.is_empty(): return {}
	var container := _container_for(path)
	var idx := int(path.back())
	return container[idx] as Dictionary if idx >= 0 and idx < container.size() else {}


static func _accent_for(stmt: Dictionary) -> Color:
	var kind := str(stmt.get("kind", ""))
	if kind == "operation":
		var op := str(stmt.get("operation", ""))
		if op == "show_text": return COLORS.show_text
		if op == "start_battle": return COLORS.battle
		if op in ["grant_item", "grant_treasure"]: return COLORS.grant
		if op == "take_gold": return COLORS.gold
		return COLORS.state
	match kind:
		"if": return COLORS["if"]
		"while", "for-each": return COLORS.loop
		"match-choice": return COLORS.choose
		"call-action": return COLORS.call
		"assign", "let": return COLORS.state
		_: return COLORS.muted


static func _badge_color_for(stmt: Dictionary) -> Color:
	var accent := _accent_for(stmt)
	return Color("#cbd5e1") if accent == COLORS.muted else accent


static func _badge_for(stmt: Dictionary) -> String:
	var kind := str(stmt.get("kind", ""))
	if kind == "operation":
		var op := str(stmt.get("operation", ""))
		return {
			"show_text": "SHOW TEXT",
			"choose": "ASK CHOICE",
			"start_battle": "START BATTLE",
			"grant_item": "GRANT ITEM",
			"grant_treasure": "GRANT TREASURE",
			"take_gold": "TAKE GOLD",
			"advance_time": "ADVANCE TIME",
			"read_state": "READ STATE",
			"write_state": "WRITE STATE",
		}.get(op, op.to_upper())
	return {
		"if": "IF",
		"while": "WHILE",
		"for-each": "FOR EACH",
		"match-choice": "ASK CHOICE",
		"call-action": "CALL HELPER",
		"assign": "CHANGE VARIABLE",
		"let": "LOCAL VAR",
		"return": "STOP ACTION",
		"halt": "HALT",
		"comment": "NOTE",
	}.get(kind, kind.to_upper())


static func _summary_for(stmt: Dictionary) -> String:
	var kind := str(stmt.get("kind", ""))
	match kind:
		"comment": return str(stmt.get("text", ""))
		"return": return "Return" if stmt.get("value") == null else "Return " + describe_expr(stmt.get("value", {}))
		"if": return describe_expr(stmt.get("condition", {}))
		"while": return describe_expr(stmt.get("condition", {}))
		"for-each": return "%s in %s" % [str(stmt.get("item_name", "item")), describe_expr(stmt.get("collection", {}))]
		"match-choice": return "%s (%d choices)" % [describe_expr(stmt.get("prompt", {})), (stmt.get("arms", []) as Array).size()]
		"call-action":
			var callee := str(stmt.get("action_id", "")).trim_prefix("scenario-action:")
			var args: Dictionary = stmt.get("arguments", {}) as Dictionary
			var arg_vals: Array[String] = []
			for key in args: arg_vals.append(describe_expr(args[key]))
			var call_sig := "%s(%s)" % [callee, ", ".join(arg_vals)]
			var res: Variant = stmt.get("result", null)
			return "%s  →  %s" % [call_sig, str(res)] if res != null and not str(res).is_empty() else call_sig
		"let": return "%s = %s" % [str(stmt.get("name", "")), describe_expr(stmt.get("value", {}))]
		"assign":
			var op := str({"set": "=", "add-assign": "+=", "sub-assign": "-="}.get(str(stmt.get("operator", "set")), "="))
			return "%s %s %s" % [str(stmt.get("name", "")), op, describe_expr(stmt.get("value", {}))]
		"operation":
			var op_name := str(stmt.get("operation", ""))
			var args: Dictionary = stmt.get("arguments", {}) as Dictionary
			var res: Variant = stmt.get("result", null)
			var suffix := ("  →  %s" % str(res)) if res != null and not str(res).is_empty() else ""
			if op_name == "show_text" and args.has("text"):
				return describe_expr(args["text"])
			if op_name == "advance_time" and args.has("minutes"):
				return "%s min%s" % [describe_expr(args["minutes"]), suffix]
			var parts: Array[String] = []
			for key in args: parts.append("%s: %s" % [key, describe_expr(args[key])])
			return ", ".join(parts) + suffix
		_: return kind


static func describe_expr(expr: Variant) -> String:
	if not expr is Dictionary: return str(expr)
	var d: Dictionary = expr
	match str(d.get("kind", "")):
		"literal":
			var v: Dictionary = d.get("value", {}) as Dictionary
			var lkind := str(v.get("kind", ""))
			if lkind == "string": return "\"%s\"" % str(v.get("value", ""))
			if lkind == "int": return str(int(v.get("value", 0)))
			if lkind == "null": return "null"
			return str(v.get("value", ""))
		"content-ref":
			var r: Dictionary = d.get("reference", {}) as Dictionary
			return "%s(%s)" % [str(r.get("kind", "")).capitalize(), str(r.get("target", ""))]
		"variable": return str(d.get("name", ""))
		"unary": return "%s %s" % [str(d.get("operator", "")), describe_expr(d.get("operand", {}))]
		"binary": return "%s %s %s" % [describe_expr(d.get("left", {})), str(d.get("operator", "")), describe_expr(d.get("right", {}))]
		_: return str(d.get("kind", ""))


static func _make_template(template_kind: String) -> Dictionary:
	match template_kind:
		"show_text":
			return {"kind": "operation", "operation": "show_text",
				"arguments": {"text": {"kind": "literal", "value": {"kind": "string", "value": "New narration line."}}}}
		"match_choice":
			return {"kind": "match-choice",
				"prompt": {"kind": "literal", "value": {"kind": "string", "value": "Choose an option:"}},
				"arms": [
					{"label": "Continue", "body": [{"kind": "operation", "operation": "show_text",
						"arguments": {"text": {"kind": "literal", "value": {"kind": "string", "value": "You press onward."}}}}]},
					{"label": "Leave", "body": [{"kind": "return"}]},
				]}
		"if":
			return {"kind": "if",
				"condition": {"kind": "literal", "value": {"kind": "bool", "value": true}},
				"then_body": [{"kind": "operation", "operation": "show_text",
					"arguments": {"text": {"kind": "literal", "value": {"kind": "string", "value": "Condition met."}}}}],
				"elif_branches": [], "else_body": []}
		"take_gold":
			return {"kind": "operation", "operation": "take_gold",
				"arguments": {"amount": {"kind": "literal", "value": {"kind": "int", "value": 10}}}}
		"advance_time":
			return {"kind": "operation", "operation": "advance_time",
				"arguments": {"minutes": {"kind": "literal", "value": {"kind": "int", "value": 60}}}}
		"return":
			return {"kind": "return"}
		_:
			return {"kind": "comment", "text": "TODO: author step"}
