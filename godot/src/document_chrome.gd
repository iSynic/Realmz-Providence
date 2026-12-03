extends RefCounted

# Breadcrumbs name the rail domain, then the tool. A workbench whose footer owns
# Apply declares owns_apply_action(), and the shell then hides its own Apply.
const HEADERS := {
	"text.messages": ["  STRINGS  /  STRING EDITOR", "Commit Edit", true],
	"maps.land": ["  MAPS  /  LAND EDITOR", "Commit Edit", false],
	"encounters.simple": ["  ENCOUNTERS  /  SIMPLE ENCOUNTERS", "Apply Encounter", true],
	"scripts.macros": ["  STORY SCRIPTS  /  EXTRA ACTION POINTS", "Apply Extra AP", true],
	"economy.items": ["  ECONOMY  /  ITEMS", "Commit Item Edit", true],
	"rules.spells": ["  CHARACTERS & MAGIC  /  SPELLS", "Apply spell", true],
	"rules.races": ["  CHARACTERS & MAGIC  /  RACES", "Apply race", true],
	"rules.castes": ["  CHARACTERS & MAGIC  /  CASTES", "Apply caste", true],
	"rules.status-effects": ["  CHARACTERS & MAGIC  /  STATUS EFFECTS", "Apply status effect", true],
	"scripts.action-points": ["  STORY SCRIPTS  /  ACTION POINTS", "Apply Action Point", true],
	"scripts.global-macros": ["  STORY SCRIPTS  /  GLOBAL MACROS", "Apply Hook", true],
	"scripts.scenario-actions": ["  STORY SCRIPTS  /  SCENARIO ACTIONS", "Apply Scenario Action", true],
	"assets.pictures": ["  ASSETS  /  SCENARIO PICTURES", "Apply Picture", true],
	"assets.sounds": ["  ASSETS  /  SCENARIO SOUNDS", "Apply Sound", true],
	"assets.icons": ["  ASSETS  /  SCENARIO ICONS", "Apply Icon", true],
	"maps.dungeon": ["  MAPS  /  DUNGEON EDITOR", "Apply Dungeon Flag", false],
	"maps.layout": ["  MAPS  /  LAND LAYOUT", "Apply Layout", false],
	"player-maps.map-records": ["  PLAYER  /  PLAYER MAPS", "Apply Player Map", true],
	"scripts.quests": ["  STORY SCRIPTS  /  QUESTS", "Apply Quest Label", false],
	"text.text-resources": ["  STRINGS  /  REFERENCE STRINGS", "Apply Text Resource", false],
	"text.spell-check": ["  STRINGS  /  EXPORT CHECK", "No Edit", false],
	"encounters.complex": ["  ENCOUNTERS  /  COMPLEX ENCOUNTERS", "Apply Complex Encounter", false],
	"encounters.rogue": ["  ENCOUNTERS  /  ROGUE ENCOUNTERS", "Apply Rogue Encounter", false],
	"encounters.timed": ["  ENCOUNTERS  /  TIMED ENCOUNTERS", "Apply Timed Encounter", false],
	"economy.vault": ["  ECONOMY  /  VAULT OF ARCANA", "", false],
	"assets.project-assets": ["  ASSETS  /  SCENARIO ASSETS", "", false],
	"assets.library-assets": ["  ASSETS  /  REFERENCE LIBRARIES", "", false],
	"linter.readiness": ["  VALIDATE & PUBLISH  /  READINESS", "", false],
	"export.export-plan": ["  VALIDATE & PUBLISH  /  EXPORT PLAN", "", false],
	"export.benchmark": ["  VALIDATE & PUBLISH  /  BENCHMARK", "", false],
	"records.decoded-records": ["  VALIDATE & PUBLISH  /  DECODED RECORDS", "", false],
	"records.evidence": ["  VALIDATE & PUBLISH  /  TECHNICAL DETAILS", "", false],
}


static func describe(identity: String, view: Control, special_land_world: bool) -> Dictionary:
	var header: Array = HEADERS.get(identity, [])
	if identity in ["maps.special-land", "assets.special-land"]:
		header = ["  %s  /  SPECIAL LAND TILES" % ("MAPS" if special_land_world else "ASSETS"), "Apply Tile", not special_land_world]
	elif header.is_empty() and view.has_method("workbench_title"):
		header = [view.workbench_title(), view.apply_label(), false]
	assert(not header.is_empty(), "Every mapped document needs its existing header")
	if identity == "text.messages": header = [header[0],view.apply_label(),header[2]]
	var workbench_applies: bool = view.has_method("owns_apply_action") and view.owns_apply_action()
	return {"title": header[0], "applyLabel": header[1], "canApply": header[2],
		"showApply": not workbench_applies and not (identity in ["maps.special-land","assets.special-land"] and special_land_world) and identity not in ["scenario.startup", "scenario.restrictions", "scenario.contact", "scenario.registration", "player-maps.map-records", "economy.treasure", "economy.shops", "economy.items", "rules.spells", "rules.races", "rules.castes", "rules.status-effects", "economy.vault", "assets.project-assets", "assets.library-assets", "linter.readiness", "export.export-plan", "export.benchmark", "records.decoded-records", "records.evidence"],
		"compactApply": identity in ["economy.items", "scripts.action-points", "scripts.macros", "scripts.quests", "text.messages"]}
