extends RefCounted

## Counts beside the Browse rows come from the `kindCounts` facets that
## `project-asset.list` reports for the whole unfiltered scenario scope, so every
## leaf row adds up to All. Libraries without facets (My Library, Reference
## Libraries) show no counts rather than page-sized guesses.

const TEXT_KINDS := ["text-resource", "text-style-resource"]
## The stock application library holds artwork, special land and sounds (the
## accepted catalog has no text or music), so Reference Libraries hides those rows.
const STOCK_ABSENT := ["all-text", "text-resource", "text-style-resource", "music"]


## No facets means no counts; empty facets mean a scenario with no assets.
static func from_facets(facets: Variant) -> Dictionary:
	if not facets is Dictionary: return {}
	var counts := {"all": 0, "all-text": 0}
	for kind: String in facets:
		var count := int(facets[kind])
		counts[kind] = count
		counts.all += count
		if kind in TEXT_KINDS: counts["all-text"] += count
	return counts


## A kind with no assets hides its row unless the author is on it; a count sits at
## each row's right edge in a muted colour.
static func present(rows: Array, counts: Dictionary, scope: String, selected: String) -> void:
	for entry: Array in rows:
		var button := entry[0] as Button
		var kind := str(entry[1])
		var count := int(counts.get(kind, 0))
		# Music slots exist before any music is imported, so its row always stays.
		var empty := not counts.is_empty() and not kind in ["all", "music"] and count == 0
		var absent := scope == "stock" and kind in STOCK_ABSENT
		button.visible = kind == selected or not (empty or absent)
		# The facet counts music files, not which of the three slots they fill, so it says so.
		_count_label(button).text = "" if counts.is_empty() else str(count)
		button.tooltip_text = "%d music file%s in this scenario" % [count, "" if count == 1 else "s"] if kind == "music" and not counts.is_empty() else ""


static func _count_label(button: Button) -> Label:
	var label := button.get_node_or_null("Count") as Label
	if label != null: return label
	label = Label.new()
	label.name = "Count"
	label.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	label.offset_left = -48
	label.offset_right = -8
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", button.get_theme_color("font_disabled_color", "Button"))
	button.add_child(label)
	return label
