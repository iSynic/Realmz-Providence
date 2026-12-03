class_name ProvidenceRecordSync
extends RefCounted
## Keeps each unapplied record draft's base: the revision its record was last
## known current at. Every client shares one session, so a draft opened before
## another client's edit must not replace that edit when it is applied.
##
## A draft that turns dirty takes the acknowledged revision as its base. Local
## results continue the chain this client already holds, so they keep current
## bases current. Another client's change is checked against the open records:
## a dirty draft whose record changed becomes stale, and its requests are
## refused here until Reopen or Revert discards it. Every other mutation sent
## while a draft is current carries `baseRevision`, so the session refuses it
## when a record it writes changed after the base (`record-base-changed`), and
## accepts it after changes to other records.
##
## While drafts keep the views, the shell still moves to the session's
## revision. A clean record shown then is behind: a draft started on it keeps
## the older base. A local result that skipped another client's change leaves
## that change missed until the shell checks it (`take_missed`).

signal changed
## A stale draft was discarded, so its editor shows a record that is not current.
signal stale_discarded

const CODE := "record-base-changed"
const WARNING := "This record was changed by another client. Reopen to load it (your unapplied edits will be discarded)."
const Selection = preload("res://src/discovery_selection.gd")

var _drafts
var _enabled := false
var _known := -1
## Editor instance id -> {"revision": int, "stale": bool}, only while dirty.
var _bases: Dictionary = {}
## Editor instance id -> the older revision a clean editor's record is shown at.
var _behind: Dictionary = {}
## {"since": int, "own": Array}: changes a local result skipped over.
var _missed: Dictionary = {}


func configure(drafts) -> void:
	_drafts = drafts


## Only a shared session has other clients; a private one keeps requests as sent.
func set_enabled(enabled: bool) -> void:
	if enabled == _enabled: return
	_enabled = enabled
	reset(-1)


func reset(revision: int) -> void:
	_known = revision
	_bases.clear()
	_behind.clear()
	_missed.clear()
	changed.emit()


## The acknowledged revision moved. One step past the known revision is this
## client's own result; a larger jump skipped changes nobody checked, so the
## bases stay where they were and the session decides.
## The shell reports each revision it shows as it moves, not only on the next
## poll, so a draft started right after a refresh is based on what it shows.
func acknowledge(revision: int) -> void:
	_sample()
	if revision == _known: return
	if revision == _known + 1: _advance(revision)
	_known = revision


## Another client's change, as `record.changes-since` reported it, excluding
## this client's own entities in `changes.own`. Returns the labels of open
## records it touched and moves the known revision past it. `refreshed` says
## the caller refreshes the views; otherwise a clean record it touched is behind.
func observe_external(changes: Dictionary, refreshed: bool) -> Array:
	_sample()
	var touched: Array = []
	var everything := not bool(changes.get("complete", false)) or bool(changes.get("truncated", false))
	var own: Array = changes.get("own", [])
	var entities: Array = changes.get("changedEntities", []).filter(func(entity): return not entity in own)
	var since := int(changes.get("sinceRevision", _known))
	for editor: Control in _open_records():
		var record := _record(editor)
		if str(record.identity).is_empty() or not (everything or _touches(entities, str(record.identity))): continue
		touched.append(record.label)
		var key := editor.get_instance_id()
		if _bases.has(key): _bases[key].stale = true
		elif not refreshed: _behind[key] = mini(int(_behind.get(key, since)), since)
	var revision := int(changes.get("revision", _known))
	for base: Dictionary in _bases.values():
		if not base.stale and int(base.revision) >= since: base.revision = maxi(int(base.revision), revision)
	_known = maxi(_known, revision)
	if refreshed: _behind.clear()
	changed.emit()
	return touched


## Returns and forgets the changes a local result skipped over, if any.
func take_missed() -> Dictionary:
	var missed := _missed
	_missed = {}
	return missed


func has_missed() -> bool:
	return not _missed.is_empty()


## Editors holding a stale draft, whose Apply must stay unavailable.
func stale_editors() -> Array:
	if not _enabled: return []
	_sample()
	var editors: Array = []
	for key: int in _bases:
		var editor := instance_from_id(key)
		if _bases[key].stale and is_instance_valid(editor): editors.append(editor)
	return editors


func is_stale(editor: Control) -> bool:
	_sample()
	return editor != null and bool(_bases.get(editor.get_instance_id(), {}).get("stale", false))


func current_is_stale() -> bool:
	return _enabled and _drafts != null and is_stale(_drafts.current_editor())


## The author compared the current draft with its record as read at
## `revision`, so the draft builds on that revision and is current again.
func rebase_current(revision: int) -> void:
	var base: Variant = _current_base()
	if base == null: return
	base.revision = revision
	base.stale = false
	changed.emit()


## Stamps a mutation sent while the current editor holds a draft, or refuses it
## when that draft is stale. Returns {"params": ...} or {"refusal": response}.
func prepare(method: String, params: Dictionary) -> Dictionary:
	if not _enabled or not params.has("expectedRevision") or method.begins_with("history.") or method.begins_with("session."):
		return {"params": params}
	var base: Variant = _current_base()
	if base == null or int(base.revision) < 0: return {"params": params}
	if base.stale: return {"refusal": refusal()}
	var stamped := params.duplicate()
	stamped.baseRevision = mini(int(base.revision), int(params.expectedRevision))
	return {"params": stamped}


## A session refusal makes the current draft stale; an acknowledged result
## that continues the chain keeps current bases current.
func observe(response: Dictionary) -> void:
	if not _enabled: return
	var detail: Variant = response.get("errorDetail")
	if detail is Dictionary and str(detail.get("code", "")) == CODE:
		var base: Variant = _current_base()
		if base != null: base.stale = true
		changed.emit()
		return
	var change := _projection(response.get("result") if response.get("ok", false) else null)
	if change.is_empty() or _known < 0: return
	var previous := int(change.previousRevision)
	if previous > _known:
		# A based edit applied after other changes this client has not checked.
		if _missed.is_empty(): _missed = {"since": _known, "own": []}
		_missed.own.append_array(change.get("changedEntities", []))
	elif previous == _known: acknowledge(int(change.revision))


static func refusal() -> Dictionary:
	return {"ok": false, "error": WARNING, "errorDetail": {"code": CODE}, "notSent": true}


func _sample() -> void:
	if not _enabled or _drafts == null or _known < 0: return
	var live := {}
	for editor: Control in _drafts.editors():
		if not is_instance_valid(editor) or not _drafts.editor_has_draft(editor): continue
		var key := editor.get_instance_id()
		live[key] = true
		if not _bases.has(key): _bases[key] = {"revision": int(_behind.get(key, _known)), "stale": false}
		_behind.erase(key)
	var discarded := false
	for key in _bases.keys():
		if live.has(key): continue
		discarded = discarded or _bases[key].stale
		_bases.erase(key)
	if discarded:
		changed.emit()
		stale_discarded.emit()


func _current_base() -> Variant:
	_sample()
	var editor: Control = _drafts.current_editor()
	return _bases.get(editor.get_instance_id()) if is_instance_valid(editor) else null


## Drafts, which may turn stale, and the current editor, whose refresh is named.
func _open_records() -> Array:
	var editors: Array = _drafts.editors().filter(func(editor): return is_instance_valid(editor) and _drafts.editor_has_draft(editor))
	var current: Control = _drafts.current_editor()
	if is_instance_valid(current) and not current in editors: editors.append(current)
	return editors


## A result's change projection, at its top level or one level down.
static func _projection(result: Variant) -> Dictionary:
	if not result is Dictionary: return {}
	if result.has("previousRevision") and result.has("revision"): return result
	for value: Variant in result.values():
		if value is Dictionary and value.has("previousRevision") and value.has("revision"): return value
	return {}


func _advance(revision: int) -> void:
	for base: Dictionary in _bases.values():
		if not base.stale and int(base.revision) == _known: base.revision = revision


func _record(editor: Control) -> Dictionary:
	var route := str(editor.get_meta("route_identity", ""))
	var selected: Dictionary = Selection.record(editor, route) if not route.is_empty() else {}
	var kind := str(selected.get("kind", "Record")).replace("-", " ").capitalize()
	var number := str(selected.get("nativeId", ""))
	if number.is_valid_float(): number = str(int(float(number)))
	return {"identity": str(selected.get("identity", "")), "label": kind if number.is_empty() else "%s %s" % [kind, number]}


static func _touches(entities: Array, identity: String) -> bool:
	return entities.any(func(entity): return str(entity) == identity or str(entity).begins_with(identity + ":"))
