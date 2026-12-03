class_name ProvidenceSplitLayoutMemory
extends RefCounted

# Remembers every sidebar width an author drags, per workbench scene, across
# route changes and sessions. Workbench scenes only declare SplitContainers;
# this is the single owner of their persisted positions. Shell splits whose
# geometry the layout coordinator owns are excluded by name.
# A pane may declare `metadata/max_width` (or a height, for a VSplitContainer);
# the split keeps that pane within it however the author drags or resizes.
# A split whose owner hands its position back to automatic layout sets the `split_auto`
# meta and emits drag_ended; the remembered position is then forgotten.

const PATH := "user://workspace-splits.cfg"
const SECTION := "splits"
const SHELL_OWNED := ["PrimaryWorkspace", "DocumentAndInspector", "DocumentsAndProblems", "DocumentWorkspace"]

var _config := ConfigFile.new()
var _path := PATH


func attach(root: Node, path := PATH) -> void:
	_path = path
	_config.load(_path)
	root.get_tree().node_added.connect(_track)
	for split in root.find_children("*", "SplitContainer", true, false):
		_track(split)


func remembered_offset(key: String) -> Variant:
	return _config.get_value(SECTION, key) if _config.has_section_key(SECTION, key) else null


static func key_for(split: SplitContainer) -> String:
	var scene_owner := split.owner if split.owner != null else split
	var scene := scene_owner.scene_file_path.get_file().get_basename()
	if scene.is_empty(): scene = str(scene_owner.name)
	return "%s/%s" % [scene, scene_owner.get_path_to(split)]


func _track(node: Node) -> void:
	var split := node as SplitContainer
	if split == null or str(split.name) in SHELL_OWNED or split.has_meta(&"split_memory"): return
	# Splits built at run time without a scene owner have no stable identity.
	if split.owner == null and split.scene_file_path.is_empty(): return
	split.set_meta(&"split_memory", true)
	split.drag_ended.connect(_remember.bind(split))
	split.sort_children.connect(_clamp.bind(split), CONNECT_DEFERRED)
	if split.is_node_ready(): _restore.call_deferred(split)
	else: split.ready.connect(_restore.bind(split), CONNECT_ONE_SHOT | CONNECT_DEFERRED)


func _restore(split: SplitContainer) -> void:
	if not is_instance_valid(split): return
	var offset: Variant = remembered_offset(key_for(split))
	if offset != null: split.split_offset = int(offset)


static func _clamp(split: SplitContainer) -> void:
	if not is_instance_valid(split): return
	var panes: Array[Control] = []
	for child in split.get_children():
		if child is Control and (child as Control).visible and not (child as Control).top_level: panes.append(child)
	if panes.size() != 2: return
	var axis := 1 if split.vertical else 0
	for index in 2:
		var limit := float(panes[index].get_meta(&"max_width", 0.0))
		var excess := panes[index].size[axis] - limit
		if limit <= 0.0 or excess < 1.0: continue
		split.split_offset += int(-excess if index == 0 else excess)
		return


func _remember(split: SplitContainer) -> void:
	if not is_instance_valid(split): return
	var key := key_for(split)
	if not split.get_meta(&"split_auto", false): _config.set_value(SECTION, key, split.split_offset)
	elif _config.has_section_key(SECTION, key): _config.erase_section_key(SECTION, key)
	_config.save(_path)
