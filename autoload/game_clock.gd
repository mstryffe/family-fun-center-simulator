class_name GameClockSystem
extends Node

signal hour_changed(hour: float)
signal day_started(day: int)
signal day_ended(day: int)

const OPEN_HOUR: float = 9.0
const CLOSE_HOUR: float = 17.0
const REAL_SECONDS_PER_GAME_HOUR: float = 15.0

var day: int = 1
var hour: float = OPEN_HOUR
var is_open: bool = true


func _ready() -> void:
	set_process(true)
	day_started.emit(day)


func _process(delta: float) -> void:
	if not is_open:
		return
	hour += delta / REAL_SECONDS_PER_GAME_HOUR
	hour_changed.emit(hour)
	if hour >= CLOSE_HOUR:
		_end_day()


func _end_day() -> void:
	is_open = false
	hour = CLOSE_HOUR
	day_ended.emit(day)


func advance_day() -> void:
	day += 1
	hour = OPEN_HOUR
	is_open = true
	day_started.emit(day)


func to_dict() -> Dictionary:
	return {"day": day, "hour": hour, "is_open": is_open}


func from_dict(data: Dictionary) -> void:
	day = int(data.get("day", 1))
	hour = float(data.get("hour", OPEN_HOUR))
	is_open = bool(data.get("is_open", true))
	hour_changed.emit(hour)
