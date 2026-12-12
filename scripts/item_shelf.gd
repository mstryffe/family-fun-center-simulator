class_name ItemShelf
extends Node3D

const STOCK_ANIMATION_SECONDS: float = 0.14

## Stable save identifier for this shelf on its parent object.
@export var shelf_id: String = "main_shelf"
## Surface length and depth in meters.
@export var shelf_dimensions: Vector2 = Vector2(1.0, 0.55)
## Maximum number of items the shelf can hold.
@export_range(1, 100, 1) var shelf_capacity: int = 16
## Item categories accepted by this shelf; an empty list accepts any type.
@export var accepted_item_types: Array[int] = []
## Fixed orientation applied to every item while it is displayed on this shelf.
@export var stocked_item_rotation_degrees: Vector3 = Vector3.ZERO

var stocked_item_container: Node3D
var stocked_items: Array[ShelfItemVisual] = []
var stocking_in_progress: bool = false


func _ready() -> void:
	stocked_item_container = _get_stocked_item_container()
	add_to_group("item_shelf")
	for child: Node in stocked_item_container.get_children():
		if child is ShelfItemVisual:
			stocked_items.append(child as ShelfItemVisual)
	_layout_shelf()


func _get_stocked_item_container() -> Node3D:
	var container := get_node_or_null("StockedItems") as Node3D
	if container != null:
		return container
	container = Node3D.new()
	container.name = "StockedItems"
	add_child(container)
	return container


## Return whether this shelf accepts the item's category.
func accepts_item(item_data: ShelfItemData) -> bool:
	return (
		item_data != null
		and (accepted_item_types.is_empty() or accepted_item_types.has(item_data.item_type))
	)


## Transfer accepted items from a box, animating each item onto the shelf.
func stock_from_box(box: ItemBox) -> int:
	if stocking_in_progress or not is_instance_valid(box):
		return 0
	stocking_in_progress = true
	var stocked_count: int = 0
	while box.get_item_count() > 0 and stocked_items.size() < shelf_capacity:
		var item_data := box.get_next_item_data()
		if item_data == null or not accepts_item(item_data):
			break
		var candidate_data := _get_stocked_item_data()
		candidate_data.append(item_data)
		var layout := _calculate_shelf_layout(candidate_data)
		if not bool(layout.get("fits", false)):
			break
		var positions: Array[Vector3] = layout.get("positions", [])
		var item := box.take_next_item()
		if item == null:
			break
		var start_transform := item.global_transform
		item.reparent(stocked_item_container, true)
		item.global_transform = start_transform
		item.rotation_degrees = stocked_item_rotation_degrees
		stocked_items.append(item)
		var target_position: Vector3 = positions[positions.size() - 1]
		var tween := create_tween()
		tween.tween_property(item, "position", target_position, STOCK_ANIMATION_SECONDS)
		await tween.finished
		_layout_shelf()
		stocked_count += 1
	stocking_in_progress = false
	return stocked_count


## Remove one item from the shelf and free its visual.
func remove_item(item: ShelfItemVisual) -> bool:
	var index := stocked_items.find(item)
	if index < 0:
		return false
	stocked_items.remove_at(index)
	item.queue_free()
	_layout_shelf()
	return true


## Add one item directly to the shelf, such as an unpaid item returned by a guest.
func add_item(item_data: ShelfItemData) -> bool:
	if not accepts_item(item_data) or stocked_items.size() >= shelf_capacity:
		return false
	var candidate_data := _get_stocked_item_data()
	candidate_data.append(item_data)
	if not bool(_calculate_shelf_layout(candidate_data).get("fits", false)):
		return false
	var item := ShelfItemVisual.new()
	item.configure(item_data)
	stocked_item_container.add_child(item)
	stocked_items.append(item)
	_layout_shelf()
	return true


## Return item IDs in shelf order for save data.
func get_stocked_item_ids() -> Array[String]:
	var item_ids: Array[String] = []
	for item: ShelfItemVisual in stocked_items:
		if is_instance_valid(item) and item.data:
			item_ids.append(item.data.item_id)
	return item_ids


## Rebuild shelf contents from saved item IDs.
func restore_stock(item_ids: Array[String], item_data_by_id: Dictionary) -> void:
	for item_id: String in item_ids:
		var item_data := item_data_by_id.get(item_id) as ShelfItemData
		if item_data == null:
			push_warning("Shelf skipped unknown saved item: " + item_id)
			continue
		if not accepts_item(item_data):
			push_warning("Shelf skipped saved item with an unsupported type: " + item_id)
			continue
		if stocked_items.size() >= shelf_capacity:
			push_warning("Shelf skipped saved items beyond its capacity")
			break
		var candidate_data := _get_stocked_item_data()
		candidate_data.append(item_data)
		var layout := _calculate_shelf_layout(candidate_data)
		if not bool(layout.get("fits", false)):
			push_warning("Shelf skipped saved item that does not fit")
			continue
		var item := ShelfItemVisual.new()
		item.configure(item_data)
		stocked_item_container.add_child(item)
		stocked_items.append(item)
	_layout_shelf()


func _get_stocked_item_data() -> Array[ShelfItemData]:
	var item_data: Array[ShelfItemData] = []
	for item: ShelfItemVisual in stocked_items:
		if is_instance_valid(item) and item.data:
			item_data.append(item.data)
	return item_data


func _calculate_shelf_layout(item_data: Array[ShelfItemData]) -> Dictionary:
	var positions: Array[Vector3] = []
	var start_x := -shelf_dimensions.x * 0.5
	var start_z := -shelf_dimensions.y * 0.5
	var cursor_x := start_x
	var cursor_z := start_z
	var row_depth: float = 0.0
	for data: ShelfItemData in item_data:
		var item_length := data.shelf_footprint.x
		var item_width := data.shelf_footprint.y
		if item_length > shelf_dimensions.x or item_width > shelf_dimensions.y:
			return {"fits": false, "positions": positions}
		if cursor_x + item_length > shelf_dimensions.x * 0.5:
			cursor_x = start_x
			cursor_z += row_depth
			row_depth = 0.0
		if cursor_z + item_width > shelf_dimensions.y * 0.5:
			return {"fits": false, "positions": positions}
		positions.append(
			Vector3(
				cursor_x + item_length * 0.5,
				data.visual_size.y * 0.5,
				cursor_z + item_width * 0.5
			)
		)
		cursor_x += item_length
		row_depth = maxf(row_depth, item_width)
	return {"fits": true, "positions": positions}


func _layout_shelf() -> void:
	var item_data := _get_stocked_item_data()
	var layout := _calculate_shelf_layout(item_data)
	var positions: Array[Vector3] = layout.get("positions", [])
	for index: int in range(mini(stocked_items.size(), positions.size())):
		var item := stocked_items[index]
		if is_instance_valid(item):
			item.position = positions[index]
			item.rotation_degrees = stocked_item_rotation_degrees
