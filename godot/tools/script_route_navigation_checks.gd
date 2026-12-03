extends RefCounted

# Story Scripts workbenches no longer carry their own sibling-route lists; the
# shell's domain route tabs move between them, under the shared draft guard.
const ROUTES := ["scripts.action-points", "scripts.macros", "scripts.global-macros"]


func run(host) -> void:
	var shell = host.shell
	host.view.close_view()
	await shell._navigation.open_script_target("quest", 9, "quest:9", {})
	await host._settle()
	var quest = shell._documents.view("scripts.quests")
	assert(quest.find_child("ContextRoutes", true, false) == null, "Quests repeats the route tabs")
	var tabs = shell.find_child("DomainRouteTabs", true, false)
	assert(tabs.button_for("scripts.quests").button_pressed)
	await host._capture("quest-navigation")
	for route in ROUTES:
		tabs.button_for(route).pressed.emit()
		await host._settle()
		assert(shell._documents.identity_for_tab(shell._document_tabs.current_tab) == route, "Quest navigation opens %s" % route)
		assert(shell._documents.view(route).find_child("ContextRoutes", true, false) == null)
		assert(tabs.button_for(route).button_pressed)
		if route == "scripts.global-macros": await host._capture("global-navigation")
		tabs.button_for("scripts.quests").pressed.emit()
		await host._settle()
		assert(shell._documents.identity_for_tab(shell._document_tabs.current_tab) == "scripts.quests", "Each script workbench returns to Quests")
	await _dirty_navigation(host, quest, tabs)


func _dirty_navigation(host, quest, tabs) -> void:
	quest.find_child("QuestLabel", true, false).text = "Unsaved navigation check"
	tabs.button_for("scripts.action-points").pressed.emit()
	await host._settle()
	var dialog: ConfirmationDialog = host.shell.get_node("UnappliedChangesDialog")
	assert(dialog.visible, "Script navigation uses the existing draft guard")
	dialog.get_cancel_button().pressed.emit()
	await host._settle()
	assert(host.shell._documents.identity_for_tab(host.shell._document_tabs.current_tab) == "scripts.quests")
	assert(quest.has_unapplied_changes() and tabs.button_for("scripts.quests").button_pressed, "Cancel retains the draft and active navigation state")
	quest.discard_draft()
