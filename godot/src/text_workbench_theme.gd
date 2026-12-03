@tool
extends "res://src/story_text_theme.gd"
## Story text palette with the workbench grammar typography (see workbench_type.gd).


func _rebuild() -> void:
	super._rebuild()
	if not ITEM_COLORS.has(mode): return
	preload("res://src/workbench_type.gd").apply(self, ITEM_COLORS[mode].map(func(hex: String): return Color(hex)), density == "compact")
