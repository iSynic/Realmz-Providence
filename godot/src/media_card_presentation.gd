extends RefCounted

const NO_PREVIEW_GLYPHS := {"combat-icon": preload("res://src/asset_monster.svg"), "portrait": preload("res://src/asset_portrait.svg")}
const AUDIO_GLYPHS := ["sound", "music"]


static func caption(row: Dictionary, scope := "") -> String:
	var name := str(row.get("name", row.get("label", "Unnamed media")))
	var key: Dictionary = row.get("classicResource") if row.get("classicResource") is Dictionary else {}
	var kind := str(row.get("kind", ""))
	if kind == "music":
		var slot := int(row.get("slot", key.get("resourceId", 0)))
		if row.get("emptySlot", false): return name + " · " + ("Restore a supported MOD" if row.get("slotStatus", "") != "empty" else "Import Music…")
		return ("Custom %d · " % slot if scope == "scenario" else "") + name + " · Standard MOD"
	var family := str({"text-resource":"TEXT", "text-style-resource":"Style", "special-land-tile":"Special tile", "combat-icon":"Artwork"}.get(kind, kind.capitalize()))
	# Classic stores special land tiles and some stock art under negative ids; authors see the number without its sign.
	var number := absi(int(key.get("resourceId", 0)))
	var detail := family + (" %d" % number if key.has("resourceId") else "")
	if row.has("usedBy"): detail += " · %d %s" % [int(row.usedBy), "use" if int(row.usedBy) == 1 else "uses"]
	elif row.get("ownership") == "supplied": detail += " · Protected"
	elif scope == "stock": detail += " · Stock"
	# Scenario Assets already names its scope; other scopes mark scenario copies.
	elif row.get("checksPending", false): detail += "" if scope == "scenario" else " · Scenario"
	else: detail += " · Ready" if row.get("prepared", false) else " · Original"
	if kind in NO_PREVIEW_GLYPHS and row.has("previewCommand") and row.previewCommand == null: detail += " · No preview"
	# Stock names such as "PICT 0" only repeat the number the detail line gives. The blank
	# second line keeps every card in a grid row the same height.
	if key.has("resourceId") and name.to_lower() == ("%s %d" % [str(key.get("resourceType", "")), int(key.resourceId)]).to_lower(): return detail + "\n "
	return name + "\n" + detail


## The tile drawn until a preview arrives: a kind glyph for artwork the adapter
## cannot preview yet, the text glyphs, or the unavailable-artwork mark.
static func placeholder(kind: String) -> Texture2D:
	if kind in ["text-resource", "text-style-resource"]: return preload("res://src/text_asset_presentation.gd").glyph(kind)
	if kind in AUDIO_GLYPHS: return preload("res://src/asset_sound.svg")
	return NO_PREVIEW_GLYPHS.get(kind, preload("res://src/artwork_unavailable.svg"))


static func color(_row: Dictionary, control: Control) -> Color:
	# Kind glyphs tell cards apart; captions share one colour instead of an unexplained code.
	return control.get_theme_color("font_color", "ItemHeading")
