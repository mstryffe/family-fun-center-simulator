class_name Trash
extends Interactable


func _ready() -> void:
	super._ready()
	add_to_group("trash")
	interaction_prompt = "Pick up trash"


func interact() -> void:
	for node: Node in get_tree().get_nodes_in_group("player"):
		if node is PlayerController:
			if (node as PlayerController).pick_up_trash():
				queue_free()
				return
