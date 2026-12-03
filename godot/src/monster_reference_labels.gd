extends RefCounted

# Presentation vocabulary from the pinned donor monsterReferenceModel.ts; no resolution or mutation ownership.
const FORMS := {0: "None", 32: "Pummel", 33: "Claw", 34: "Bite", 35: "Not Used", 36: "Not Used", 37: "Not Used", 38: "Punch / Kick", 39: "Club", 40: "Slime", 41: "Sting"}
const SPECIALS := ["No Special Attacks", "Cause Fear", "Paralyze", "Curse", "Stupify", "Entangle", "Poison", "Confuse", "Drain Spell Points", "Drain Experience", "Charm", "Fire Damage", "Cold Damage", "Electric Damage", "Chemical Damage", "Mental Damage", "Cause Disease", "Cause Age", "Cause Blindness", "Turn to Stone"]
# Footprints follow battle_monster_presentation.gd and docs/certification/battle-footprint-correction.md.
const SIZES := {0: "1×1 single", 1: "1×2 tall", 2: "2×1 wide", 3: "2×2 large"}
const RANDOM_WEAPONS := ["swords", "clubs", "clubs / spears", "axes", "small swords / small axes", "clubs / flails / spears", "spears / pole weapons", "axes / spears", "swords / dagger / cutlass / nunchucka"]


static func display(path: String, value: int) -> String:
	if path == "canSummon":
		return "%d = %s" % [value, {0: "No", 1: "Yes", -1: "Is a NPC"}.get(value, "Unknown")]
	if path == "size":
		return "%d · %s" % [value, SIZES.get(value, "Preserved imported value")]
	if path == "deathMacro":
		return "0 · No monster macro" if value == 0 else "%d · Extra Action Point" % value
	if path == "weapon":
		if value >= -9 and value <= -1: return "%d · Random %s" % [value, RANDOM_WEAPONS[-value - 1]]
		return "0 · No weapon" if value == 0 else "%d · Weapon label unavailable" % value
	if path == "requiredWeapon":
		var code := posmod(value, 256)
		return "%d · %s" % [value, {0: "All weapons", 255: "Blunt only", 254: "Sharp only"}.get(code, "Weapon %d" % code)]
	if path.begins_with("spells."):
		return "0 · No spell" if value == 0 else "%d · Spell label unavailable" % value
	if path.begins_with("items."):
		return "0 · No item" if value == 0 else "%d · Item label unavailable" % value
	if path.begins_with("attacks.") and path.ends_with(".2"):
		return "%d · %s" % [value, FORMS.get(value, "Unknown form")]
	if path.begins_with("attacks.") and path.ends_with(".3"):
		return "%d · %s" % [value, SPECIALS[value] if value >= 0 and value < SPECIALS.size() else "Unknown special"]
	return ""


# Pickers name the choice; the stored number stays in the tooltip. An attack with no damage is
# Unused whatever its form and special hold.
static func compact(path: String, value: int, record := {}) -> String:
	if path.begins_with("attacks."):
		var attacks: Variant = record.get("attacks")
		var index := int(path.get_slice(".", 1))
		var attack: Variant = attacks[index] if attacks is Array and index < attacks.size() else null
		if attack is Array and attack.size() >= 2 and int(attack[0]) == 0 and int(attack[1]) == 0 and (path.ends_with(".2") or path.ends_with(".3")):
			return "Unused"
		if path.ends_with(".2"):
			return FORMS.get(value, "Unknown form")
		if path.ends_with(".3"):
			return "None" if value == 0 else (SPECIALS[value] if value > 0 and value < SPECIALS.size() else "Unknown special")
	# Authoring surfaces name these choices in words; display() keeps the exact value for tooltips.
	if path == "canSummon": return {0: "No", 1: "Yes", -1: "Is a NPC"}.get(value, "Value %d" % value)
	if path == "size": return SIZES.get(value, "Size %d" % value)
	if path == "requiredWeapon":
		return {0: "Any weapon", 255: "Blunt weapons only", 254: "Sharp weapons only"}.get(posmod(value, 256), "Weapon %d" % posmod(value, 256))
	var label := display(path, value)
	return label.trim_prefix("0 · ") if value == 0 else label


static func choices(path: String) -> Dictionary:
	if path == "canSummon": return {0: "No", 1: "Yes", -1: "Is a NPC"}
	if path == "size": return SIZES
	# The three "Not Used" forms collapse to None in the picker; a stored one stays listed by name.
	if path.begins_with("attacks.") and path.ends_with(".2"): return _picker_forms()
	if path.begins_with("attacks.") and path.ends_with(".3"):
		var result := {}
		for index in SPECIALS.size(): result[index] = SPECIALS[index]
		return result
	return {}


# The Divinity manual's "Anatomy of a Monster": 0 fights on the party's side, any other value is a hostile team.
static func side(value: int) -> String:
	return "Party's side" if value == 0 else "Hostile team %d" % value


static func _picker_forms() -> Dictionary:
	var result := {}
	for id in FORMS:
		if FORMS[id] != "Not Used": result[id] = FORMS[id]
	return result
