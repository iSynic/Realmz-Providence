extends RefCounted

# Classic code names, the record kind a code's number names, and whether that
# record exists. Names and kinds come from the action catalog
# (`set_definitions`); FALLBACK mirrors the catalog's direct targets
# (target_rules.rs) until it arrives. Codes stored as a parameter row name no
# record here; the Classic step editor owns their settings.
#
# `source` is an awaitable Callable(kind, search, cursor) -> {items, nextCursor},
# or null when it cannot answer. Without answers nothing is known and only a
# zero target counts as unchosen; with them, existence decides, and a row that
# is only an empty slot (`blank`) counts as missing. `stamp` returns the project
# revision: a new revision forgets what was read, so records made or emptied
# elsewhere are seen.

signal changed
# Any page read finished, answered or not; a caller waiting on the same page reads after it.
signal settled

const FALLBACK := {
	1: ["Show Message", "message"], 4: ["Start Simple Encounter", "simple-encounter"],
	5: ["Start Complex Encounter", "complex-encounter"], 6: ["Open Shop", "shop"],
	8: ["Run Same-Map Action Point", "same-map-action-point"], 9: ["Play Sound", "sound"],
	10: ["Give Treasure", "treasure"], 27: ["Show Picture", "picture"], 29: ["Show Map Reference", "player-map"],
	39: ["Run Extra Action Point", "extra-action-point"], 47: ["Set Quest Flag", "quest"],
	62: ["Show Scrolling Text", "text-resource"], 89: ["Add Special Character", "monster"],
}
const NOUNS := {
	"message": "message", "simple-encounter": "simple encounter", "complex-encounter": "complex encounter",
	"shop": "shop", "same-map-action-point": "Action Point", "sound": "sound", "treasure": "treasure",
	"picture": "picture", "player-map": "map reference", "extra-action-point": "Extra Action Point",
	"quest": "quest", "text-resource": "scrolling text", "monster": "special character",
}
# Same-map Action Points depend on the map that runs the step, which a shared
# timeline does not know, so they are named but never claimed missing.
const UNCHECKED := ["same-map-action-point"]
const PAGE := 128

var source := Callable()
var stamp := Callable()
var _codes := {}
var _labels := {}
var _blank := {}
var _complete := {}
var _pending := {}
var _missing := {}
var _stamp: Variant = null


func clear() -> void:
	for cache in [_labels, _blank, _complete, _pending, _missing]: (cache as Dictionary).clear()


## Catalog rows from `action-definition.list`.
func set_definitions(items: Array) -> void:
	for raw in items:
		var row := raw as Dictionary
		var kind: Variant = row.get("targetKind")
		_codes[int(row.get("opcode", 0))] = [str(row.get("label", "")), str(kind) if kind != null else "", str(row.get("storage", ""))]
	changed.emit()


func code_name(opcode: int) -> String:
	var code: Array = _codes.get(absi(opcode), FALLBACK.get(absi(opcode), []))
	return str(code[0]) if not code.is_empty() and not str(code[0]).is_empty() else "Classic code %d" % opcode


func kind_for(opcode: int) -> String:
	var code: Array = _codes.get(absi(opcode), FALLBACK.get(absi(opcode), []))
	return str(code[1]) if code.size() > 1 else ""


func is_parameter_row(opcode: int) -> bool:
	var code: Array = _codes.get(absi(opcode), [])
	return code.size() > 2 and str(code[2]) == "extra-code-row"


func noun(opcode: int) -> String:
	return str(NOUNS.get(kind_for(opcode), "record"))


## True when this code's number names a record whose existence is checked.
func checked(opcode: int) -> bool:
	var kind := kind_for(opcode)
	return not kind.is_empty() and kind not in UNCHECKED


## 1 when the record exists, 0 when it is missing or only an empty slot, -1 when not yet known.
func existence(opcode: int, id: int) -> int:
	var kind := kind_for(opcode)
	if not checked(opcode) or not _labels.has(kind): return -1
	if (_labels[kind] as Dictionary).has(id): return 0 if is_blank(opcode, id) else 1
	return 0 if _complete.get(kind, false) or _missing.has(kind + "|" + str(id)) else -1


func is_blank(opcode: int, id: int) -> bool:
	return _blank.has(kind_for(opcode) + "|" + str(id))


## The record's first line, or "" while it is unknown.
func label(opcode: int, id: int) -> String:
	return str((_labels.get(kind_for(opcode), {}) as Dictionary).get(id, ""))


## True once a complete read found no records of this code's kind at all.
func kind_is_empty(opcode: int) -> bool:
	var kind := kind_for(opcode)
	return _complete.get(kind, false) and (_labels.get(kind, {}) as Dictionary).is_empty()


static func option_text(id: int, text: String) -> String:
	return "%d · %s" % [id, text] if not text.is_empty() else str(id)


## Forgets every answer once the project has changed since they were read.
func refresh_if_stale() -> void:
	if not stamp.is_valid(): return
	var now: Variant = stamp.call()
	if _stamp != null and now != _stamp: clear()
	_stamp = now


## Reads each referenced kind once, then any id the first page did not cover.
## An unanswered read (no session, a failed request) leaves the id unknown.
func request(opcode: int, id: int) -> void:
	var kind := kind_for(opcode)
	if not checked(opcode) or not source.is_valid(): return
	if not _labels.has(kind) and await page(kind, "", "") == null: return
	# A page read across a revision change is not cached, so it proves nothing missing.
	var asked: Variant = stamp.call() if stamp.is_valid() else null
	if existence(opcode, id) == -1 and await page(kind, str(id), "") != null and existence(opcode, id) == -1 \
			and (not stamp.is_valid() or stamp.call() == asked):
		_missing[kind + "|" + str(id)] = true
		changed.emit()


## One page of picker rows for a kind: {rows: [[id, "3 · first line", blank]], next}.
## Null when the source cannot answer.
func page(kind: String, search: String, cursor: String) -> Variant:
	var key := "%s|%s|%s" % [kind, search, cursor]
	while _pending.has(key): await settled
	if not source.is_valid(): return null
	_pending[key] = true
	var asked: Variant = stamp.call() if stamp.is_valid() else null
	var answer: Variant = await source.call(kind, search, cursor)
	_pending.erase(key)
	settled.emit()
	if not answer is Dictionary: return null
	# An answer read before the project changed describes the old revision, so
	# it is shown to the asker but not remembered.
	if stamp.is_valid() and stamp.call() != asked: return _rows(kind, answer, {}, false)
	var known: Dictionary = _labels.get(kind, {})
	var result := _rows(kind, answer, known, true)
	_labels[kind] = known
	if search.is_empty() and cursor.is_empty() and result.next.is_empty(): _complete[kind] = true
	changed.emit()
	return result


# Picker rows for one answer; `known` learns each label, and blanks are
# remembered when the answer is cached.
func _rows(kind: String, answer: Dictionary, known: Dictionary, remember: bool) -> Dictionary:
	var rows := []
	for raw in answer.get("items", []) as Array:
		var row := raw as Dictionary
		var id := int(row.get("value", -1))
		known[id] = _first_line(row)
		if bool(row.get("blank", false)) and remember: _blank[kind + "|" + str(id)] = true
		rows.append([id, option_text(id, str(known[id])), bool(row.get("blank", false))])
	var next: Variant = answer.get("nextCursor")
	return {"rows": rows, "next": str(next) if next != null else ""}


# A generic name ("String 3") says nothing the number does not, so the detail
# (the message text) names the record instead.
static func _first_line(row: Dictionary) -> String:
	var name := str(row.get("label", "")).strip_edges()
	var detail := str(row.get("detail", "")).strip_edges()
	var generic := name.ends_with(" " + str(int(row.get("value", -1))))
	var text := detail if generic or name.is_empty() else name
	if generic and text.is_empty(): text = "(empty)" if bool(row.get("blank", false)) else ""
	return text.get_slice(char(10), 0).strip_edges()
