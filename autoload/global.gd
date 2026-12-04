class_name GlobalSettings
extends Node

signal debug_settings_changed

@export var debug_mode: bool = true:
	set(value):
		if debug_mode == value:
			return
		debug_mode = value
		debug_settings_changed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_debug_mode") and not event.is_echo():
		toggle_debug_mode()
		get_viewport().set_input_as_handled()


func toggle_debug_mode() -> void:
	debug_mode = not debug_mode
