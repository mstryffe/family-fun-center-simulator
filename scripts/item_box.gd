class_name ItemBox
extends Interactable

const BASE_THICKNESS: float = 0.035
const SIDE_HEIGHT: float = 0.09
const SIDE_THICKNESS: float = 0.025
const ITEM_MARGIN: float = 0.04

var data: ShelfItemData
var initial_item_count: int = -1
var items: Array[ShelfItemVisual] = []
var is_held: bool = false
var collision_shape: CollisionShape3D
var box_dimensions: Vector3


## Configure a box before adding it to the scene tree.
func setup(item_data: ShelfItemData, item_count: int = -1) -> void:
	data = item_data
	initial_item_count = item_count


func _ready() -> void:
	super._ready()
	if data == null or not data.is_valid():
		push_error("Item box requires valid ShelfItemData")
		queue_free()
		return
	add_to_group("item_box")
	interaction_prompt = "Pick up box of " + data.display_name
	_create_box_visuals()
	_create_items()


func _create_box_visuals() -> void:
	var columns := ceili(sqrt(float(data.items_per_box)))
	var rows := ceili(float(data.items_per_box) / float(columns))
	box_dimensions = Vector3(
		float(columns) * data.box_footprint.x + ITEM_MARGIN * 2.0,
		BASE_THICKNESS + SIDE_HEIGHT,
		float(rows) * data.box_footprint.y + ITEM_MARGIN * 2.0
	)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.58, 0.35, 0.16, 1.0)

	_add_panel(
		"BoxBase",
		Vector3(box_dimensions.x, BASE_THICKNESS, box_dimensions.z),
		Vector3(0.0, BASE_THICKNESS * 0.5, 0.0),
		material
	)
	var wall_y := BASE_THICKNESS + SIDE_HEIGHT * 0.5
	_add_panel(
		"LeftWall",
		Vector3(SIDE_THICKNESS, SIDE_HEIGHT, box_dimensions.z),
		Vector3(-box_dimensions.x * 0.5 + SIDE_THICKNESS * 0.5, wall_y, 0.0),
		material
	)
	_add_panel(
		"RightWall",
		Vector3(SIDE_THICKNESS, SIDE_HEIGHT, box_dimensions.z),
		Vector3(box_dimensions.x * 0.5 - SIDE_THICKNESS * 0.5, wall_y, 0.0),
		material
	)
	_add_panel(
		"FrontWall",
		Vector3(box_dimensions.x, SIDE_HEIGHT, SIDE_THICKNESS),
		Vector3(0.0, wall_y, -box_dimensions.z * 0.5 + SIDE_THICKNESS * 0.5),
		material
	)
	_add_panel(
		"BackWall",
		Vector3(box_dimensions.x, SIDE_HEIGHT, SIDE_THICKNESS),
		Vector3(0.0, wall_y, box_dimensions.z * 0.5 - SIDE_THICKNESS * 0.5),
		material
	)

	collision_shape = CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = box_dimensions
	collision_shape.shape = shape
	collision_shape.position.y = box_dimensions.y * 0.5
	add_child(collision_shape)


func _add_panel(
	panel_name: String,
	panel_size: Vector3,
	panel_position: Vector3,
	material: Material
) -> void:
	var panel := MeshInstance3D.new()
	panel.name = panel_name
	var box := BoxMesh.new()
	box.size = panel_size
	panel.mesh = box
	panel.material_override = material
	panel.position = panel_position
	add_child(panel)


func _create_items() -> void:
	var count := data.items_per_box if initial_item_count < 0 else initial_item_count
	count = clampi(count, 0, data.items_per_box)
	for _index: int in range(count):
		var item := ShelfItemVisual.new()
		item.configure(data)
		add_child(item)
		items.append(item)
	_layout_items()


func _layout_items() -> void:
	var columns := ceili(sqrt(float(data.items_per_box)))
	var rows := ceili(float(data.items_per_box) / float(columns))
	var grid_width := float(columns) * data.box_footprint.x
	var grid_depth := float(rows) * data.box_footprint.y
	for index: int in range(items.size()):
		var item := items[index]
		if not is_instance_valid(item):
			continue
		var column := index % columns
		var row := floori(float(index) / float(columns))
		item.position = Vector3(
			-grid_width * 0.5 + (float(column) + 0.5) * data.box_footprint.x,
			BASE_THICKNESS + SIDE_HEIGHT + data.visual_size.y * 0.5,
			-grid_depth * 0.5 + (float(row) + 0.5) * data.box_footprint.y
		)


## Return how many items remain in the box.
func get_item_count() -> int:
	return items.size()


## Return the item type of the next item to be stocked.
func get_next_item_data() -> ShelfItemData:
	return data if not items.is_empty() else null


## Remove and return the next item without freeing its visual.
func take_next_item() -> ShelfItemVisual:
	if items.is_empty():
		return null
	var item: ShelfItemVisual = items.pop_front()
	_layout_items()
	return item


func set_held(value: bool) -> void:
	is_held = value
	if collision_shape:
		collision_shape.set_deferred("disabled", value)
	collision_layer = 0 if value else 1
	collision_mask = 0 if value else 1


## Record the box contents and whether it is held by the player.
func to_dict() -> Dictionary:
	return {
		"item_id": data.item_id if data else "",
		"remaining_item_count": items.size(),
		"position": [global_position.x, global_position.y, global_position.z],
		"rotation_y": global_rotation.y,
		"held": is_held,
	}


func interact() -> void:
	for node: Node in get_tree().get_nodes_in_group("player"):
		if node is PlayerController:
			(node as PlayerController).pick_up_item_box(self)
			return
