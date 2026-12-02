class_name Interactable
extends StaticBody3D

signal interacted(target: Node)

@export var interaction_prompt: String = "Interact"


func _ready() -> void:
	add_to_group("interactable")


func get_interaction_prompt() -> String:
	return interaction_prompt


func interact() -> void:
	interacted.emit(self)
