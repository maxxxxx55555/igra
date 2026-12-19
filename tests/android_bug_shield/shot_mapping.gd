extends RefCounted
## Exercise ShotTool itself; don't derive the expected tab from its selector.
const Shot := preload("res://scripts/tools/shot_tool.gd")

static func verify(tree: SceneTree, scenario: String) -> bool:
	var world_map := tree.get_first_node_in_group(&"progressive_map")
	if world_map == null:
		return false
	for label in ["inventory", "map", "map_district"]:
		if Shot.capture_matches(tree, label) != (label == scenario):
			return false
	if scenario == "inventory":
		var inv := UIManager._cache.get(&"inventory") as Control
		return (is_instance_valid(inv) and inv.is_visible_in_tree()
			and inv.get_script().resource_path == "res://scripts/ui/inventory_ui.gd"
			and not world_map.call("is_full_map_open"))
	if not world_map.call("is_full_map_open") or UIManager._is_open(&"inventory"):
		return false
	var city_nodes: Array = world_map.get("_district_buttons")
	if city_nodes.is_empty():
		return false
	match scenario:
		"map":
			return world_map.get("_active_tab") == 1 and city_nodes[0].is_visible_in_tree()
		"map_district":
			return world_map.get("_active_tab") == 0 and not city_nodes[0].is_visible_in_tree()
	return false
