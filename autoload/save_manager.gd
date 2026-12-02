class_name SaveManagerSystem
extends Node

const SAVE_VERSION: int = 1
const SAVE_PATH: String = "user://family_fun_center_save.json"

signal save_completed(path: String)
signal load_completed(path: String)
signal load_failed(path: String)

func save_state(placed_attractions: Array[Dictionary]) -> bool:
	var state := {
		"version": SAVE_VERSION,
		"economy": Economy.to_dict(),
		"clock": GameClock.to_dict(),
		"reputation": Reputation.to_dict(),
		"placed_attractions": placed_attractions,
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
	var state: Dictionary = parsed
	if int(state.get("version", 0)) != SAVE_VERSION:
		push_warning("SaveManager ignored unsupported save version")
		load_failed.emit(SAVE_PATH)
		return {}
	Economy.from_dict(state.get("economy", {}))
	GameClock.from_dict(state.get("clock", {}))
	Reputation.from_dict(state.get("reputation", {}))
	load_completed.emit(SAVE_PATH)
	return state
