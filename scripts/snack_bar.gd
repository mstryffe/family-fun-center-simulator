class_name SnackBar
extends Attraction

@onready var item_shelf: ItemShelf = %ItemShelf


func get_interaction_prompt() -> String:
	var item_count := item_shelf.stocked_items.size()
	return "Stock Snack Bar (%d/%d)" % [item_count, item_shelf.shelf_capacity]


func interact() -> void:
	interacted.emit(self)


## Return the ground position guests should approach to purchase food.
func get_guest_position() -> Vector3:
	var guest_position := global_position + global_transform.basis.z * 1.0
	guest_position.y = 0.0
	return guest_position


## Return an affordable food type currently stocked on this shelf.
func get_food_offer_for_guest(guest: Guest) -> FoodItemData:
	if item_shelf.stocking_in_progress:
		return null
	var selected_food: FoodItemData
	var best_value: float = -1.0
	for item: ShelfItemVisual in item_shelf.stocked_items:
		if not is_instance_valid(item) or not item.data is FoodItemData:
			continue
		var food_data := item.data as FoodItemData
		if food_data.retail_price > guest.budget:
			continue
		var value := food_data.hunger_satiation / maxf(food_data.retail_price, 0.01)
		if value > best_value:
			best_value = value
			selected_food = food_data
	return selected_food


## Remove one stocked item for a guest to carry to a cash register.
## Payment happens at checkout, not here.
func take_food_for_guest(guest: Guest) -> FoodItemData:
	var food_data := get_food_offer_for_guest(guest)
	if food_data == null:
		return null
	for item: ShelfItemVisual in item_shelf.stocked_items:
		if not is_instance_valid(item) or item.data != food_data:
			continue
		return food_data if item_shelf.remove_item(item) else null
	return null


## Put an unpaid item back on the shelf. Returns false when it no longer fits.
func return_food(food_data: FoodItemData) -> bool:
	return item_shelf.add_item(food_data)


## Transfer items from a box to the shelf, one animated item at a time.

