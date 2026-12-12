class_name ShelfItemVisual
extends MeshInstance3D

var data: ShelfItemData


func configure(item_data: ShelfItemData) -> void:
	data = item_data
	if data == null:
		push_error("Shelf item visual requires ShelfItemData")
		return
	var box := BoxMesh.new()
	box.size = data.visual_size
	mesh = box
	var material := StandardMaterial3D.new()
	material.albedo_color = data.visual_color
	material_override = material
