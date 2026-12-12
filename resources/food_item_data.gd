class_name FoodItemData
extends ShelfItemData

## Time a guest spends eating one item.
@export_range(0.1, 120.0, 0.1) var eat_duration_seconds: float = 10.0
## Hunger restored after the guest finishes eating.
@export_range(0.0, 100.0, 1.0) var hunger_satiation: float = 40.0


func _init() -> void:
	item_type = ItemType.FOOD


func is_valid() -> bool:
	if not super.is_valid():
		return false
	if (
		not is_finite(eat_duration_seconds)
		or eat_duration_seconds <= 0.0
		or not is_finite(hunger_satiation)
		or hunger_satiation < 0.0
		or hunger_satiation > 100.0
	):
		push_error("Food item data requires a valid eating duration and hunger satiation")
		return false
	return true
