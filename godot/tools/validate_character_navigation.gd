extends SceneTree

# Characters & Magic workbenches rely on the shell route tabs for sibling tools.
# Each one is a page-margined, resizable split whose record sidebar keeps a usable minimum,
# repeats no route buttons, and fits every certified viewport without clipping.

const SCENES := ["spell", "race", "caste", "status_effect"]
const ROUTE_WORDS := ["Spells", "Races", "Castes", "Effects"]


func _initialize() -> void: _run.call_deferred()


func _run() -> void:
	for viewport in [Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2536, 1360)]:
		root.size = viewport
		for kind in SCENES:
			var view: Control = load("res://src/" + kind + "_editor.tscn").instantiate()
			root.add_child(view); view.size = Vector2(viewport.x - 100, viewport.y - 140)
			await process_frame; await process_frame
			var split: Control = view.get_node("Split")
			assert(split is HSplitContainer, kind + " sidebar is a split")
			var sidebar: Control = split.get_child(0)
			assert(sidebar.custom_minimum_size.x >= 240, kind + " sidebar keeps a usable minimum")
			assert(sidebar.size.x >= 240 and sidebar.size.x <= 560, kind + " sidebar opens at a sensible width")
			assert(view.get_combined_minimum_size().x <= view.size.x, kind + " fits " + str(viewport))
			var document: Control = split.get_child(1)
			assert(document.get_global_rect().end.x <= view.get_global_rect().end.x + 1, kind + " document stays inside the workbench")
			assert(document.size.x >= split.size.x - sidebar.size.x - 40, kind + " document fills the remaining width")
			var tabs: Node = view.get_node_or_null("%SectionTabs")
			for button in view.find_children("*", "BaseButton", true, false):
				if tabs != null and tabs.is_ancestor_of(button): continue
				assert(not (button is Button and (button as Button).text in ROUTE_WORDS), kind + " repeats a sibling-route button")
			view.free()
	print("PROVIDENCE_CHARACTER_NAVIGATION_OK four-editors splits three-viewports no-route-buttons")
	quit()
