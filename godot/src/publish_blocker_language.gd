class_name ProvidencePublishBlockerLanguage
extends RefCounted

## Turns readiness group codes into the sentence an author acts on. The raw codes
## stay available in the Publish developer details.

const ENHANCED_ONLY := "classic.target.rebuilt-enhanced-only"
const ENHANCED_FEATURES := "This scenario uses Rebuilt Enhanced features (Scenario Actions, Status Effects and script hooks) that Legacy Realmz cannot run."


static func describe(code: String, count: int) -> String:
	if code == ENHANCED_ONLY:
		return ENHANCED_FEATURES + " Publish the Rebuilt package instead."
	if code == "reference.unresolved":
		return "%s to records that do not exist. Open Issues to fix %s." % [_count(count, "link points", "links point"), "it" if count == 1 else "them"]
	if code.begins_with("reference.") and code.ends_with(".missing"):
		var kind := code.trim_prefix("reference.").trim_suffix(".missing").replace("-", " ")
		return "%s a missing %s. Open Issues to fix %s." % [_count(count, "reference names", "references name"), kind, "it" if count == 1 else "them"]
	if code.ends_with(".reachability.invalid"):
		return "%s that scripts can reach cannot be packaged." % _count(count, "record", "records")
	if code.ends_with(".unavailable"):
		return "Support data the Rebuilt package needs is unavailable (%s). Check the stock library in Preferences." % _subject(code)
	if code.ends_with(".invalid") or code.ends_with(".missing"):
		return "%s cannot be packaged as authored (%d). Open Issues for the records involved." % [_subject(code).capitalize(), count]
	if code == "rebuilt.deferred-reference":
		return "%s kept for play-time resolution." % _count(count, "imported reference is", "imported references are")
	return "%s (%d)." % [_subject(code).capitalize(), count]


static func plain_text(groups: Array) -> String:
	var lines: Array[String] = []
	for value: Variant in groups.slice(0, 8):
		var group := value as Dictionary
		lines.append("• " + describe(str(group.get("code", "unknown")), int(group.get("count", 0))))
	return "\n".join(lines)


static func codes_text(groups: Array) -> String:
	var lines: Array[String] = []
	for value: Variant in groups:
		var group := value as Dictionary
		lines.append("%s × %d" % [str(group.get("code", "unknown")), int(group.get("count", 0))])
	return "Readiness codes: " + (", ".join(lines) if not lines.is_empty() else "none")


## One row per refused record: a plain sentence plus the source reference that
## opens it. Problems without a source keep only their sentence.
static func blocking_records(page: Dictionary) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for value: Variant in page.get("problems", []):
		var problem := value as Dictionary
		if problem == null or str(problem.get("severity", "error")) != "error": continue
		rows.append({"text": describe_problem(problem), "source": str(problem.get("source", "")), "field": str(problem.get("field", ""))})
	return rows


static func describe_problem(problem: Dictionary) -> String:
	var source := str(problem.get("source", ""))
	var target_kind := str(problem.get("targetKind", ""))
	if source.is_empty() or target_kind.is_empty():
		return str(problem.get("message", "A record cannot be packaged."))
	var subject := record_label(source)
	if not str(problem.get("sourceName", "")).is_empty(): subject += " · " + str(problem.sourceName)
	return "%s uses %s %s, which does not exist." % [subject, target_kind.replace("-", " ").capitalize(), str(problem.get("targetId", ""))]


## Readiness names records only by identity. Item blockers are named from the
## item catalog so the author recognises them; other records keep their number.
static func name_sources(page: Dictionary, request: Callable) -> void:
	var named := 0
	for value: Variant in page.get("problems", []):
		var problem := value as Dictionary
		if problem == null or named >= 8 or str(problem.get("severity", "error")) != "error": continue
		var source := str(problem.get("source", ""))
		if not source.begins_with("classic.item.") or problem.has("sourceName"): continue
		named += 1
		var opened: Dictionary = await request.call("item.open", {"identity": source})
		var item: Variant = opened.get("result", {}).get("item", {}) if opened.get("ok", false) else {}
		if item is Dictionary and not str(item.get("name", "")).is_empty(): problem["sourceName"] = str(item.name)


static func record_label(source: String) -> String:
	if source.begins_with("classic."):
		return "%s %s" % [source.get_slice(".", 1).replace("-", " ").capitalize(), source.get_slice(".", 2)]
	return "%s %s" % [source.get_slice(":", 0).replace("-", " ").capitalize(), source.get_slice(":", 1)]


static func blocks_enhanced(groups: Array) -> bool:
	return groups.any(func(group): return group is Dictionary and str(group.get("code", "")) == ENHANCED_ONLY)


static func _subject(code: String) -> String:
	var parts := code.split(".")
	return parts[1].replace("-", " ") if parts.size() > 2 else code.replace(".", " ").replace("-", " ")


static func _count(count: int, singular: String, plural: String) -> String:
	return "%d %s" % [count, singular if count == 1 else plural]
