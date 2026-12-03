extends SceneTree

class Bridge extends "res://src/native_bridge.gd":
	var calls: Array[String] = []
	var revision := 0
	var failure := ""
	var unknown := false
	var treasure := _treasure(0)
	var shop := _shop(0)
	var empty_kinds: Array[String] = []
	var extra_ids: Array[int] = []
	var signed := false

	static func _filled(size: int, value: int) -> Array:
		var result: Array = []
		result.resize(size)
		result.fill(value)
		return result

	static func _treasure(id: int) -> Dictionary:
		return {"identity": "treasure:%d" % id, "nativeId": id, "itemIds": _filled(20, 0), "experience": 0, "gold": 125, "gems": 2, "jewelry": 1, "authored": true}

	static func _shop(id: int) -> Dictionary:
		var item_ids := _filled(1000, -1)
		var quantities := _filled(1000, 0)
		item_ids[0] = 7
		item_ids[1] = 0
		item_ids[2] = -1
		item_ids[200] = -1
		item_ids[201] = 91
		item_ids[202] = 92
		item_ids[400] = -1
		item_ids[600] = 0
		item_ids[601] = -1
		item_ids[602] = 77
		item_ids[800] = -1
		quantities[0] = 3
		return {"identity": "shop:%d" % id, "nativeId": id, "itemIds": item_ids, "quantities": quantities, "inflation": 125, "authored": true}

	func _request(method: String, params: Dictionary) -> Dictionary:
		OS.delay_msec(25)
		calls.append(method)
		if method == failure: return {"ok": false, "outcomeUnknown": unknown, "error": "Controlled economy failure"}
		var kind := method.get_slice(".", 0)
		if method.ends_with(".list") and empty_kinds.has(kind):
			return {"ok": true, "result": {"revision": revision, "items": [], "total": 0, "allTotal": 0, "nextNativeId": 0}}
		if method.ends_with(".create"): empty_kinds.erase(kind)
		var current := treasure if kind == "treasure" else shop
		var ids: Array = [int(current.nativeId)] + extra_ids.filter(func(id): return id != int(current.nativeId))
		match method:
			"treasure.list", "shop.list":
				var rows := ids.map(func(id): return {"identity": "%s:%d" % [kind, id], "nativeId": id, "populatedItems": 0, "inflation": current.inflation if kind == "shop" else 0, "activeItems": 1, "problems": 0})
				return {"ok": true, "result": {"revision": revision, "items": rows, "total": rows.size(), "allTotal": rows.size(), "nextNativeId": int(ids.max()) + 1}}
			"treasure.open": return {"ok": true, "result": {"revision": revision, "treasure": treasure.duplicate(true) if int(params.nativeId) == int(treasure.nativeId) else _treasure(int(params.nativeId)), "references": [], "diagnostics": [], "signedAmounts": signed}}
			"shop.open": return {"ok": true, "result": {"revision": revision, "shop": shop.duplicate(true) if int(params.nativeId) == int(shop.nativeId) else _shop(int(params.nativeId)), "references": [], "diagnostics": [], "signedAmounts": signed}}
			"item.list":
				var category := str(params.get("category", "all"))
				var items := [
					{"identity": "classic.item.7", "classicId": 7, "name": "Iron Sword", "iconId": 0},
					{"identity": "classic.item.205", "classicId": 205, "name": "Chain Armor", "iconId": 0},
					{"identity": "classic.item.600", "classicId": 600, "name": "Moon Ring", "iconId": 0},
					{"identity": "classic.item.800", "classicId": 800, "name": "Rations", "iconId": 0},
				]
				if category != "all": items = items.filter(func(item): return _category(int(item.classicId)) == category)
				return {"ok": true, "result": {"revision": revision, "items": items, "total": items.size()}}
			"treasure.update": treasure = _mutate(params, "treasure")
			"shop.update": shop = _mutate(params, "shop")
			"treasure.create": treasure = _treasure(int(params.nativeId))
			"shop.create": shop = _shop(int(params.nativeId))
			"treasure.clear":
				treasure = _treasure(int(params.nativeId))
				treasure.gold = 0
			"shop.clear":
				shop = _shop(int(params.nativeId))
				shop.inflation = 0
			_: return {"ok": false, "error": "Unexpected economy method %s" % method}
		assert(int(params.expectedRevision) == revision)
		revision += 1
		var record := treasure if method.begins_with("treasure") else shop
		return {"ok": true, "result": {"revision": revision, "changedEntities": ["%s:%d" % [method.get_slice(".", 0), int(record.nativeId)]]}}

	func _mutate(params: Dictionary, key: String) -> Dictionary:
		assert(int(params.expectedRevision) == revision)
		return (params[key] as Dictionary).duplicate(true)

	static func _category(item_id: int) -> String:
		if item_id < 200: return "weapon"
		if item_id < 400: return "armor"
		if item_id < 600: return "accessory"
		if item_id < 800: return "magic"
		return "supply"


var _bridge := Bridge.new()
var _operations := ProvidenceEditorOperation.new()
var _treasure_controller := ProvidenceEconomyRecordController.new()
var _shop_controller := ProvidenceEconomyRecordController.new()
var _treasure: ProvidenceTreasureEditor
var _shop: ProvidenceShopEditor
var _responses: Array[Dictionary] = []


func _initialize() -> void: call_deferred("_run")


func _run() -> void:
	root.add_child(_operations)
	_treasure = load("res://src/treasure_editor.tscn").instantiate()
	_shop = load("res://src/shop_editor.tscn").instantiate()
	root.add_child(_treasure)
	root.add_child(_shop)
	_shop.hide()
	_treasure_controller.initialize(_treasure, _operations, func(): return {"revision": _bridge.revision}, func(): return _bridge, _accept)
	_shop_controller.initialize(_shop, _operations, func(): return {"revision": _bridge.revision}, func(): return _bridge, _accept)
	await _create_from_empty(_treasure, _treasure_controller, "treasure")
	assert((await _treasure_controller.reload()).ok)
	assert(not (_treasure.find_child("NewTreasure", true, false) as Button).disabled)
	_treasure.navigation_requested.connect(func(action: Callable, _destination: String): action.call())
	assert(_treasure.find_child("ItemsTab", true, false) == null, "Shared route tabs own Economy navigation")
	assert(_treasure.find_child("BagTab", true, false) == null)
	assert(_treasure.find_child("VaultTab", true, false) == null)
	assert(_shop.find_child("BagTab", true, false) == null)
	assert(_shop.find_child("VaultTab", true, false) == null)
	await _treasure_workflow()
	await _negative_amounts()
	await _search_and_reload(_treasure, _treasure_controller, "Treasure")
	await _treasure_controller.create_record(1)
	assert(_treasure.current_selection() == 1 and _bridge.treasure.nativeId == 1)
	await _treasure_controller.clear_record(1)
	assert(_treasure.current_selection() == 1 and _bridge.treasure.gold == 0)
	_treasure.hide()
	_shop.show()
	await _create_from_empty(_shop, _shop_controller, "shop")
	assert((await _shop_controller.reload()).ok)
	assert(not (_shop.find_child("NewShop", true, false) as Button).disabled)
	await _shop_workflow()
	await _shop_negative_inflation()
	await _search_and_reload(_shop, _shop_controller, "Shop")
	await _unknown_outcome_keeps_draft()
	_treasure_controller.dispose()
	_shop_controller.dispose()
	_bridge.stop()
	_treasure.free()
	_shop.free()
	_operations.free()
	print("PROVIDENCE_ECONOMY_AUTHORING_OK treasure-draft late-typing shop-band-zero terminator-preservation quantity clear-stock unknown-no-retry")
	quit()


func _treasure_workflow() -> void:
	var pool := _treasure.find_child("ItemPool", true, false) as ItemList
	pool.select(0)
	pool.item_selected.emit(0)
	_treasure._add_selected_item()
	assert(int(_treasure.draft_record().itemIds[0]) == 7)
	assert((_treasure.find_child("TreasureItemSlots", true, false) as ItemList).get_item_text(0).contains("Iron Sword"))
	assert(_treasure.has_unapplied_changes() and _treasure.trusted_applied_native_id() == -1)
	(_treasure.find_child("Gold", true, false) as LineEdit).text = "130"
	_start_treasure_commit.call_deferred()
	await _operations.busy_changed
	assert(_operations.busy)
	var gold := _treasure.find_child("Gold", true, false) as LineEdit
	gold.text = "131"
	gold.text_changed.emit("131")
	await _operations.completed
	await process_frame
	assert(_bridge.treasure.gold == 130)
	assert(_treasure.draft_record().gold == 131 and _treasure.has_unapplied_changes())
	_treasure.discard_draft()
	assert(not _treasure.has_unapplied_changes())


func _shop_workflow() -> void:
	var pool := _shop.find_child("ItemPool", true, false) as ItemList
	var magic_row := -1
	for row in pool.item_count:
		if int((pool.get_item_metadata(row) as Dictionary).get("classicId", 0)) == 600: magic_row = row
	assert(magic_row >= 0)
	pool.select(magic_row)
	pool.item_selected.emit(magic_row)
	var before := _shop.draft_record()
	_shop._add_selected_stock()
	var draft := _shop.draft_record()
	assert(draft.itemIds[1] == before.itemIds[1], "global zero outside matching band changed")
	assert(draft.itemIds[600] == 600 and draft.quantities[600] == 1)
	assert((_shop.find_child("ShopStock", true, false) as ItemList).get_item_text(1).contains("Moon Ring"))
	assert(draft.itemIds[601] == -1 and draft.itemIds[602] == 77)
	_shop._select_stock_slot(600)
	(_shop.find_child("Quantity", true, false) as SpinBox).value = 255
	assert(_shop.draft_record().quantities[600] == 255)
	_shop._clear_selected_stock()
	assert(_shop.draft_record().itemIds[600] == 0 and _shop.draft_record().quantities[600] == 0)
	_shop._confirm_clear_stock()
	assert((_shop.draft_record().itemIds as Array).all(func(value): return int(value) == 0))
	await _shop.commit_selected()
	assert(not _shop.has_unapplied_changes() and _bridge.shop.itemIds[602] == 0)


# A fresh project's Gold counts up from zero; an imported record keeps Classic's signed range.
func _negative_amounts() -> void:
	var gold := _treasure.find_child("Gold", true, false) as LineEdit
	gold.text = "-1"
	gold.text_changed.emit("-1")
	var problems: Array = _treasure._draft_problems()
	assert(problems.size() == 1 and problems[0].error == "Gold can't be negative.", "A fresh project accepted negative Gold: %s" % [problems])
	_treasure.discard_draft()
	_bridge.signed = true
	assert((await _treasure_controller.reload()).ok)
	gold.text = "-1"
	gold.text_changed.emit("-1")
	assert(_treasure._draft_problems().is_empty(), "An imported record lost its signed Gold range")
	_treasure.discard_draft()
	_bridge.signed = false
	assert((await _treasure_controller.reload()).ok)


# Shops follow the same rule as Treasure: a fresh project rejects negative inflation before
# Apply, and an imported Shop that carries one opens and edits without a problem.
func _shop_negative_inflation() -> void:
	var inflation := _shop.find_child("Inflation", true, false) as LineEdit
	inflation.text = "-5"
	inflation.text_changed.emit("-5")
	var problems: Array = _shop._draft_problems()
	assert(problems.size() == 1 and problems[0].error == "Price inflation can't be negative.", "A fresh project accepted negative inflation: %s" % [problems])
	_shop.discard_draft()
	var stored: int = _bridge.shop.inflation
	_bridge.signed = true
	_bridge.shop.inflation = -20
	assert((await _shop_controller.reload()).ok)
	assert(inflation.text == "-20" and _shop._draft_problems().is_empty(), "An imported Shop's negative inflation was not kept")
	_bridge.signed = false
	_bridge.shop.inflation = stored
	assert((await _shop_controller.reload()).ok)


# A reload under a search that hides the open record keeps that record open, and + New clears
# the search so the created record is listed and selected.
func _search_and_reload(view: Control, controller: ProvidenceEconomyRecordController, label: String) -> void:
	_bridge.extra_ids = [5]
	assert((await controller.reload()).ok and (await view.open_native_id(5)).ok)
	var search := view.find_child("RecordSearch", true, false) as LineEdit
	var hiding := "%s 000" % label
	search.text = hiding
	search.text_changed.emit(hiding)
	assert((await controller.reload()).ok and view.current_selection() == 5, "%s: reloading under a search opened %d instead of 5" % [label, view.current_selection()])
	(view.find_child("New" + label, true, false) as Button).pressed.emit()
	for frame in 200:
		if view.current_selection() == 6 and not _operations.busy: break
		await process_frame
	var records := view.get_node("%RecordList") as ItemList
	var selected := records.get_selected_items()
	assert(search.text.is_empty() and view.current_selection() == 6 and selected.size() == 1 and int(records.get_item_metadata(selected[0])) == 6, "%s: + New under a search left the new record unlisted" % label)
	_bridge.extra_ids = []


func _unknown_outcome_keeps_draft() -> void:
	_treasure.show()
	_shop.hide()
	assert((await _treasure_controller.reload()).ok)
	(_treasure.find_child("Gold", true, false) as LineEdit).text = "222"
	_bridge.failure = "treasure.update"
	_bridge.unknown = true
	await _treasure.commit_selected()
	assert(_operations.requires_reopen and _treasure.has_unapplied_changes())
	var count := _bridge.calls.size()
	await _treasure.commit_selected()
	assert(_bridge.calls.size() == count)


func _start_treasure_commit() -> void: await _treasure.commit_selected()


# An empty route shows only the create-first card; its + New must open the new record in view.
func _create_from_empty(view: Control, controller: ProvidenceEconomyRecordController, kind: String) -> void:
	_bridge.empty_kinds.append(kind)
	assert((await controller.reload()).ok)
	var records := view.get_node("%RecordList") as Control
	assert(view.get_node("%EmptyState").visible and not view.find_child("RecordSearch", true, false).visible and not records.visible, "%s: an empty project drew more than the create-first card" % kind)
	assert(view.find_child("Filters", true, false) == null or not view.find_child("Filters", true, false).visible)
	view.get_node("%CreateFirst").pressed.emit()
	for frame in 200:
		if view.current_selection() == 0 and not _operations.busy: break
		await process_frame
	assert(view.current_selection() == 0 and not view.get_node("%EmptyState").visible and records.visible, "%s: + New from the empty card left the new record hidden" % kind)


func _accept(response: Dictionary) -> bool:
	_responses.append(response)
	return response.get("ok", false)
