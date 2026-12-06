class_name ShelfItemData
extends Resource

enum ItemType { FOOD, PRIZE, MERCHANDISE, OTHER }

## Stable identifier used by boxes and saved shelf inventory.
@export var item_id: String = ""
## Name shown in menus, transactions, and interaction feedback.
@export var display_name: String = "Shelf Item"
## Category used by shelves to determine whether this item can be stocked.
@export var item_type: ItemType = ItemType.OTHER
## Amount a customer pays for one item.
@export var retail_price: float = 0.0
## Visible rectangular-prism dimensions in Godot meters.
@export var visual_size: Vector3 = Vector3(0.1, 0.1, 0.1)
## Color applied to the item visual.
@export var visual_color: Color = Color.WHITE
## Shelf footprint in length and width, in meters.
@export var shelf_footprint: Vector2 = Vector2(0.12, 0.12)
## Footprint per item when arranged in its box, in meters.
@export var box_footprint: Vector2 = Vector2(0.12, 0.12)
## Number of items supplied by one purchased box.
@export_range(1, 100, 1) var items_per_box: int = 1
## Amount the player pays for one box.
@export var box_purchase_price: float = 0.0


func is_valid() -> bool:
	if (
		item_id.is_empty()
		or display_name.is_empty()
		or item_type < ItemType.FOOD
		or item_type > ItemType.OTHER
		or not is_finite(retail_price)
		or retail_price < 0.0
		or not is_finite(box_purchase_price)
		or box_purchase_price < 0.0
		or not is_finite(visual_size.x)
		or not is_finite(visual_size.y)
		or not is_finite(visual_size.z)
		or visual_size.x <= 0.0
		or visual_size.y <= 0.0
		or visual_size.z <= 0.0
		or not is_finite(shelf_footprint.x)
		or not is_finite(shelf_footprint.y)
		or not is_finite(box_footprint.x)
		or not is_finite(box_footprint.y)
		or shelf_footprint.x <= 0.0
		or shelf_footprint.y <= 0.0
		or box_footprint.x <= 0.0
		or box_footprint.y <= 0.0
		or items_per_box <= 0
	):
		push_error("Shelf item data requires valid dimensions, prices, and quantities")
		return false
	return true
