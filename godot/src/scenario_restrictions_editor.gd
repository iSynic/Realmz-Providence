extends ProvidenceScenarioSectionEditor

var _bans := {"race": [], "caste": []}
var _catalogs := {"race": [], "caste": []}


func _ready() -> void:
	for family in ["race", "caste"]:
		_list(family).ban_toggled.connect(_toggle_ban.bind(family))
		text_field(family.capitalize() + "Filter").text_changed.connect(func(query: String): _list(family).filter_choices(query); _render_count(family))
		find_child("AllowAll%ss" % family.capitalize(), true, false).pressed.connect(_allow_all.bind(family))
		_unused_toggle(family).toggled.connect(func(shown: bool): _list(family).set_show_unused(shown); _render_count(family))
		var row := text_field(family.capitalize() + "Filter").get_parent() as Control
		row.resized.connect(func(): preload("res://src/width_cap.gd").fit(row.get_node("FilterSpacer"), row.size.x - 100.0, 480.0))
	super._ready()


func editing_nodes() -> Array:
	return [text_field("MaximumPartySize"), text_field("MaximumCharacterLevel"), text_editor("RestrictionMessage")]


func complete_projection(operation: ProvidenceEditorOperation, response: Dictionary) -> Dictionary:
	for family in ["race", "caste"]:
		var catalog := await operation.request(family + "-rule.list", {"offset": 0, "limit": 128})
		if not catalog.get("ok", false): return catalog
		response.result[family + "Catalog"] = catalog.result.get("items", [])
		# Only the rule catalog knows whether an unnamed slot holds a definition. Without it no
		# slot is folded, so a populated unnamed race or caste can never be hidden.
		var content := await operation.request("rule.catalog", {"kind": family, "scope": "all", "query": "", "source": "scenario"})
		var contents := {}
		if content.get("ok", false):
			for row: Dictionary in content.result.get("items", []): contents[str(row.identity)] = str(row.get("recordContent", ""))
		for row: Dictionary in response.result[family + "Catalog"]: row["recordContent"] = contents.get(str(row.identity), "")
	return response


func render_projection(result: Dictionary) -> void:
	var policy: Dictionary = result.get("restrictions", {})
	text_field("MaximumPartySize").text = str(int(policy.get("maxPartySize", 6)))
	text_field("MaximumCharacterLevel").text = str(int(policy.get("maxLevel", 0)))
	text_editor("RestrictionMessage").text = str(policy.get("description", ""))
	for family in ["race", "caste"]:
		_bans[family] = policy.get("bannedRaces" if family == "race" else "bannedCastes", []).duplicate()
		_catalogs[family] = result.get(family + "Catalog", []).duplicate(true)
		_render_list(family)
	find_child("SourceEvidence", true, false).text = str(result.get("source", "No retained Data RI; the current policy is editable."))


func _render_list(family: String) -> void:
	var missing: Array = _list(family).set_choices(_catalogs[family], _bans[family])
	_list(family).filter_choices(text_field(family.capitalize() + "Filter").text)
	find_child(family.capitalize() + "MissingReferences", true, false).text = "Missing definitions: " + ", ".join(missing) if not missing.is_empty() else ""
	_render_count(family)


func _render_count(family: String) -> void:
	var shown := 0
	var blocked_in_view := 0
	for row: CheckBox in _list(family).get_children():
		shown += int(row.visible)
		blocked_in_view += int(row.visible and row.button_pressed)
	# While a filter hides rows, say how many of the blocks are among the rows in view.
	var blocked := "%d blocked" % _bans[family].size()
	if not text_field(family.capitalize() + "Filter").text.strip_edges().is_empty(): blocked += " (%d in view)" % blocked_in_view
	find_child(family.capitalize() + "Count", true, false).text = "%s · %d shown" % [blocked, shown] if _list(family).get_child_count() > 0 else ""
	var unused: int = _list(family).unused_count()
	_unused_toggle(family).visible = unused > 0
	_unused_toggle(family).text = ("Hide" if _unused_toggle(family).button_pressed else "Show") + " %d unused slot%s" % [unused, "" if unused == 1 else "s"]


func _unused_toggle(family: String) -> Button:
	return find_child(family.capitalize() + "UnusedSlots", true, false) as Button


func _allow_all(family: String) -> void:
	if not can_edit() or _bans[family].is_empty(): return
	_bans[family] = []
	_render_list(family)
	draft_changed()


func _toggle_ban(identity: String, checked: bool, family: String) -> void:
	if not can_edit(): return
	if checked and identity not in _bans[family]: _bans[family].append(identity)
	elif not checked: _bans[family].erase(identity)
	_render_count(family)
	draft_changed()


func integer_limits() -> Dictionary:
	return {"MaximumPartySize": [1, 6], "MaximumCharacterLevel": [0, 32767]}


func text_limits() -> Dictionary:
	return {"RestrictionMessage": 255}


func draft_params() -> Dictionary:
	var party := integer_field("MaximumPartySize", 6)
	var level := integer_field("MaximumCharacterLevel", 32767)
	if party.has("localError"): return party
	if level.has("localError"): return level
	if party.value == 0: return {"localError": "Maximum party size must be 1 through 6."}
	return {"restrictions": {"description": text_editor("RestrictionMessage").text,
		"maxPartySize": party.value, "maxLevel": level.value,
		"bannedRaces": _bans.race.duplicate(), "bannedCastes": _bans.caste.duplicate()}}


func extra_draft_token() -> Dictionary:
	return {"bans": _bans.duplicate(true)}


func clear_extra_state() -> void:
	_bans = {"race": [], "caste": []}
	_catalogs = {"race": [], "caste": []}
	for family in ["race", "caste"]:
		_list(family).clear_choices()
		text_field(family.capitalize() + "Filter").text = ""
		find_child(family.capitalize() + "MissingReferences", true, false).text = ""
		find_child(family.capitalize() + "Count", true, false).text = ""


func _list(family: String) -> GridContainer:
	return find_child(family.capitalize() + "Checklist", true, false) as GridContainer


func set_extra_interaction(enabled: bool) -> void:
	for family in ["race", "caste"]: _list(family).set_enabled(enabled)
	for family in ["race", "caste"]: find_child("AllowAll%ss" % family.capitalize(), true, false).disabled = not enabled

func focus_source(_identity: String, _slot: int, field: String) -> bool:
	var family := "race" if field.begins_with("campaign.restrictions.bannedRaces[") else "caste" if field.begins_with("campaign.restrictions.bannedCastes[") else ""
	if family.is_empty(): return false
	var index := field.get_slice("[", 1).to_int()
	if index < 0 or index >= _bans[family].size(): return false
	text_field(family.capitalize() + "Filter").text = ""
	_list(family).filter_choices("")
	var control: CheckBox = _list(family).choice_for(str(_bans[family][index]))
	if control == null: return false
	find_child("WorkbenchScroll", true, false).ensure_control_visible(control)
	control.grab_focus()
	return true


func restore_extra_draft(token: Dictionary) -> void:
	_bans = token.get("bans", _bans).duplicate(true)
	for family in ["race", "caste"]: _render_list(family)
