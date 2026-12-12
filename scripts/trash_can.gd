class_name TrashCan
extends Interactable


func _ready() -> void:
	super._ready()
	interaction_prompt = "Throw away trash"


func interact() -> void:
	for node: Node in get_tree().get_nodes_in_group("player"):
		if node is PlayerController:
			(node as PlayerController).try_dispose_trash()
			return
