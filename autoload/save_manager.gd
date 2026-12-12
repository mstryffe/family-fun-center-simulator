class_name SaveManagerSystem
extends Node

const SAVE_VERSION: int = 3
const SAVE_PATH: String = "user://family_fun_center_save.json"

signal save_completed(path: String)
signal load_completed(path: String)
signal load_failed(path: String)

func save_state(
	placed_attractions: Array[Dictionary],
	item_boxes: Array[Dictionary] = []
) -> bool:
	var state := {
		"version": SAVE_VERSION,
		"economy": Economy.to_dict(),
		"clock": GameClock.to_dict(),
		"reputation": Reputation.to_dict(),
		"placed_attractions": placed_attractions,
		"item_boxes": item_boxes,
	}
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_error("SaveManager could not open save file")
		return false
	file.store_string(JSON.stringify(state, "\t"))
	file.close()
	save_completed.emit(SAVE_PATH)
	return true


func load_state() -> Dictionary:
	if not FileAccess.file_exists(SAVE_PATH):
		load_failed.emit(SAVE_PATH)
		return {}
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		load_failed.emit(SAVE_PATH)
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary:
		load_failed.emit(SAVE_PATH)
		return {}
	var migrated_state := _migrate_state(parsed)
	if migrated_state.is_empty():
		push_warning("SaveManager ignored unsupported save version")
		load_failed.emit(SAVE_PATH)
		return {}
	var state: Dictionary = migrated_state
	Economy.from_dict(state.get("economy", {}))
	GameClock.from_dict(state.get("clock", {}))
	Reputation.from_dict(state.get("reputation", {}))
	load_completed.emit(SAVE_PATH)
	return state


func _migrate_state(state: Dictionary) -> Dictionary:
	var version := int(state.get("version", 0))
	if version == SAVE_VERSION:
		return state.duplicate(true)
	if version < 1 or version > 2:
		return {}
	var migrated_state := state.duplicate(true)
	if version == 1:
		migrated_state["item_boxes"] = []
	if version == 2:
		var placed_attractions: Variant = migrated_state.get("placed_attractions", [])
		if placed_attractions is Array:
			for raw_attraction: Variant in placed_attractions:
				if not raw_attraction is Dictionary:
					continue
				if not raw_attraction.has("shelf_stock"):
					var stocked_item_ids: Variant = raw_attraction.get(
						"stocked_item_ids",
						raw_attraction.get("stocked_food_item_ids", [])
					)
					raw_attraction["shelf_stock"] = {"main_shelf": stocked_item_ids}
				raw_attraction.erase("stocked_item_ids")
				raw_attraction.erase("stocked_food_item_ids")
		var food_boxes: Variant = migrated_state.get("food_boxes", [])
		if food_boxes is Array:
			for raw_box: Variant in food_boxes:
				if not raw_box is Dictionary:
					continue
				if not raw_box.has("item_id"):
					raw_box["item_id"] = raw_box.get("food_item_id", "")
				raw_box.erase("food_item_id")
		migrated_state["item_boxes"] = food_boxes
		migrated_state.erase("food_boxes")
	migrated_state["version"] = SAVE_VERSION
	return migrated_state
