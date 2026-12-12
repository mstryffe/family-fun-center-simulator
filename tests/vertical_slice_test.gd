extends Node

func _ready() -> void:
	assert(Economy.add_expense(100.0, "Test expense"))
	assert(Economy.money == 2400.0)
	Economy.add_income(25.0, "Test income")
	assert(Economy.money == 2425.0)
	var economy_before_debug_grant: Dictionary = Economy.to_dict()
	var money_before_debug_grant: float = Economy.money
	var income_before_debug_grant: float = Economy.income_today
	assert(Economy.grant_money(1000.0, "Test debug grant"))
	assert(Economy.money == money_before_debug_grant + 1000.0)
	assert(Economy.income_today == income_before_debug_grant)
	Economy.from_dict(economy_before_debug_grant)

	var original_hour: float = GameClock.hour
	GameClock.from_dict({"day": 3, "hour": 12.0, "is_open": true})
	assert(GameClock.day == 3)
	assert(GameClock.hour == 12.0)
	GameClock.from_dict({"day": 3, "hour": original_hour, "is_open": true})

	Reputation.add_satisfaction(0.5)
	assert(Reputation.rating == 3.5)
	Reputation.from_dict({"rating": 3.0})

	var placed := PlacedAttraction.new()
	placed.instance_id = "arcade_test"
	placed.attraction_id = "arcade"
	placed.transform = Transform3D(Basis(Vector3.UP, PI / 2.0), Vector3(2.0, 0.9, -3.0))
	var restored := PlacedAttraction.from_dict(placed.to_dict())
	assert(restored.instance_id == "arcade_test")
	assert(restored.attraction_id == "arcade")
	assert(restored.transform.origin.is_equal_approx(Vector3(2.0, 0.9, -3.0)))

	var arcade_data := load("res://data/arcade.tres") as AttractionData
	assert(is_equal_approx(arcade_data.breakdown_chance_per_game_hour, 0.03))
	arcade_data.breakdown_chance_per_game_hour = 0.0
	Economy.register_attraction_type(arcade_data)
	assert(Economy.get_attraction_price("arcade", arcade_data.play_price) == arcade_data.play_price)
	Economy.set_attraction_price("arcade", 4.25)
	var economy_state := Economy.to_dict()
	Economy.set_attraction_price("arcade", 3.0)
	Economy.from_dict(economy_state)
	assert(Economy.get_attraction_price("arcade") == 4.25)

	var arcade_scene := load("res://scenes/world/arcade_machine.tscn") as PackedScene
	var arcade := arcade_scene.instantiate() as Attraction
	arcade.data = arcade_data
	arcade.position = Vector3(0.0, 0.9, -1.5)
	add_child(arcade)

	var guest_scene := load("res://scenes/actors/guest.tscn") as PackedScene
	var guest := guest_scene.instantiate() as Guest
	guest.position = Vector3(0.0, 0.0, 2.5)
	add_child(guest)
	var guest_budget_before_play: float = guest.budget
	var guest_fun_before_play: float = guest.fun
	var current_play_price := Economy.get_attraction_price("arcade", arcade_data.play_price)
	guest.budget = current_play_price - 0.01
	assert(guest._score_attraction(arcade) == 0.0)
	guest.budget = guest_budget_before_play
	var score_without_queue: float = guest._score_attraction(arcade)
	assert(score_without_queue > 0.0)
	guest.hunger = 80.0
	guest.patience = 20.0
	assert(guest._score_attraction(arcade) < score_without_queue)
	guest.hunger = guest.guest_type.starting_hunger
	guest.patience = guest.guest_type.starting_patience
	var queued_guest := guest_scene.instantiate() as Guest
	add_child(queued_guest)
	var second_queued_guest := guest_scene.instantiate() as Guest
	add_child(second_queued_guest)
	arcade.enqueue_guest(queued_guest)
	arcade.enqueue_guest(second_queued_guest)
	assert(queued_guest.queue_number == 1)
	assert(second_queued_guest.queue_number == 2)
	assert(queued_guest.queue_number_label.text == "1")
	assert(queued_guest.queue_number_label.visible)
	assert(queued_guest.debug_needs_label.visible)
	assert(queued_guest.debug_needs_label.text.contains("Fun:"))
	Global.debug_mode = false
	assert(not queued_guest.queue_number_label.visible)
	assert(not queued_guest.debug_needs_label.visible)
	Global.debug_mode = true
	assert(queued_guest.queue_number_label.visible)
	assert(queued_guest.debug_needs_label.visible)
	assert(guest._score_attraction(arcade) < score_without_queue)
	arcade.remove_guest_from_queue(queued_guest)
	assert(second_queued_guest.queue_number == 1)
	arcade.remove_guest_from_queue(second_queued_guest)
	assert(second_queued_guest.queue_number == 0)
	assert(not second_queued_guest.queue_number_label.visible)
	queued_guest.queue_free()
	second_queued_guest.queue_free()
	var income_before_guest_play: float = Economy.income_today
	await get_tree().create_timer(12.0).timeout
	assert(Economy.income_today >= income_before_guest_play + current_play_price)
	assert(is_instance_valid(guest))
	assert(guest.budget < guest_budget_before_play)
	assert(guest.fun > guest_fun_before_play)
	assert(Economy.attraction_income_today.has(arcade.instance_id))
	var arcade_earnings: Dictionary = Economy.attraction_income_today[arcade.instance_id]
	assert(float(arcade_earnings.get("amount", 0.0)) >= current_play_price)
	var daily_economy_state := Economy.to_dict()
	Economy.begin_day()
	assert(Economy.attraction_income_today.is_empty())
	Economy.from_dict(daily_economy_state)
	assert(Economy.attraction_income_today.has(arcade.instance_id))
	arcade_data.breakdown_chance_per_game_hour = 1.0
	arcade._check_for_breakdown()
	arcade_data.breakdown_chance_per_game_hour = 0.0
	assert(arcade.state == Attraction.State.BROKEN)
	assert(arcade.broken_indicator.visible)
	assert(arcade.get_interaction_prompt() == "Repair " + arcade_data.display_name)
	assert(guest._score_attraction(arcade) == 0.0)
	guest.global_position = arcade.global_position + Vector3(1.0, 0.0, 0.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert(guest.nearby_broken_attractions.has(arcade.instance_id))
	var patience_before_broken_attraction := guest.patience
	guest._update_needs(1.0)
	assert(
		patience_before_broken_attraction - guest.patience
		>= guest.guest_type.broken_attraction_patience_penalty_per_second
	)
	assert(guest.broken_attraction_exposure_seconds > 0.0)
	var player_scene := load("res://scenes/player.tscn") as PackedScene
	var player := player_scene.instantiate() as PlayerController
	add_child(player)
	arcade_data.repair_duration_seconds = 0.1
	player.current_interactable = arcade
	player._interact_with_target()
	assert(arcade.state == Attraction.State.REPAIRING)
	assert(player.repair_movement_locked)
	player.velocity = Vector3(3.0, 0.0, 3.0)
	player._physics_process(0.016)
	assert(is_zero_approx(player.velocity.x))
	assert(is_zero_approx(player.velocity.z))
	assert(arcade.get_interaction_prompt() == "Repairing " + arcade_data.display_name)
	assert(guest._score_attraction(arcade) == 0.0)
	await get_tree().create_timer(0.2).timeout
	assert(arcade.state == Attraction.State.IDLE)
	assert(not player.repair_movement_locked)
	assert(not arcade.broken_indicator.visible)
	assert(not guest.nearby_broken_attractions.has(arcade.instance_id))
	arcade_data.repair_duration_seconds = 5.0
	var rating_before_guest_satisfaction: float = Reputation.rating
	var weight_total := (
		guest.guest_type.fun_satisfaction_weight
		+ guest.guest_type.hunger_satisfaction_weight
		+ guest.guest_type.patience_satisfaction_weight
	)
	var expected_satisfaction := (
		guest.fun / 100.0 * guest.guest_type.fun_satisfaction_weight
		+ (1.0 - guest.hunger / 100.0) * guest.guest_type.hunger_satisfaction_weight
		+ guest.patience / 100.0 * guest.guest_type.patience_satisfaction_weight
	) / weight_total
	expected_satisfaction -= (
		guest.broken_attraction_exposure_seconds
		* guest.guest_type.broken_attraction_satisfaction_penalty_per_second
	)
	var expected_rating := clampf(
		rating_before_guest_satisfaction
		+ (clampf(expected_satisfaction, 0.0, 1.0) - 0.5) * guest.guest_type.reputation_impact,
		1.0,
		5.0
	)
	guest._record_satisfaction()
	assert(is_equal_approx(Reputation.rating, expected_rating))

	var trash_scene := load("res://scenes/world/trash.tscn") as PackedScene
	var trash := trash_scene.instantiate() as Trash
	trash.position = Vector3(1.0, 0.05, 1.0)
	add_child(trash)
	trash.interact()
	assert(player.carried_trash)
	assert(player.carried_trash_visual.visible)
	var trash_can_scene := load("res://scenes/world/trash_can.tscn") as PackedScene
	var trash_can := trash_can_scene.instantiate() as TrashCan
	trash_can.position = Vector3(2.0, 0.0, 1.0)
	add_child(trash_can)
	trash_can.interact()
	assert(not player.carried_trash)
	assert(not player.carried_trash_visual.visible)

	assert(player.pick_up_trash())
	player.current_interactable = arcade
	player._interact_with_target()
	assert(not player.carried_trash)
	assert(not player.carried_trash_visual.visible)
	assert(get_tree().get_nodes_in_group("trash").size() >= 1)

	var nearby_trash := trash_scene.instantiate() as Trash
	nearby_trash.position = guest.global_position
	add_child(nearby_trash)
	var patience_before_trash := guest.patience
	guest._update_needs(1.0)
	assert(guest.patience < patience_before_trash)
	nearby_trash.queue_free()

	var candy_data := load("res://data/candy_bar.tres") as FoodItemData
	assert(candy_data.is_valid())
	assert(candy_data.item_type == ShelfItemData.ItemType.FOOD)
	assert(candy_data.item_id == "candy_bar")
	assert(candy_data.retail_price == 5.0)
	assert(candy_data.eat_duration_seconds == 10.0)
	assert(candy_data.hunger_satiation == 40.0)
	assert(candy_data.items_per_box == 16)
	assert(candy_data.box_purchase_price == 40.0)
	assert(typeof(candy_data.visual_size) == TYPE_VECTOR3)
	var configured_room := (load("res://scenes/test_room.tscn") as PackedScene).instantiate()
	var configured_shelf_items: Array = configured_room.get("shelf_items")
	assert(configured_shelf_items.size() == 1)
	assert(configured_shelf_items[0] == candy_data)
	configured_room.free()

	var snack_bar_scene := load("res://scenes/world/snack_bar.tscn") as PackedScene
	var snack_bar := snack_bar_scene.instantiate() as SnackBar
	snack_bar.data = load("res://data/snack_bar.tres") as AttractionData
	add_child(snack_bar)
	assert(snack_bar.data.attraction_type == AttractionData.AttractionType.SNACK_BAR)
	assert(snack_bar.is_in_group("attraction"))
	var item_box := ItemBox.new()
	item_box.setup(candy_data)
	item_box.position = Vector3(1.0, 0.02, 0.0)
	add_child(item_box)
	assert(item_box.get_item_count() == 16)
	assert(item_box.items[0].position != item_box.items[1].position)
	assert(player.pick_up_item_box(item_box))
	assert(item_box.is_held)
	assert(not player.pick_up_trash())
	var held_box_state := item_box.to_dict()
	assert(bool(held_box_state.get("held", false)))
	assert(int(held_box_state.get("remaining_item_count", 0)) == 16)
	await player._stock_carried_item_box(snack_bar.item_shelf)
	assert(snack_bar.item_shelf.stocked_items.size() == 16)
	assert(player.carried_item_box == null)
	assert(snack_bar.item_shelf.get_stocked_item_ids().size() == 16)
	for stocked_item: ShelfItemVisual in snack_bar.item_shelf.stocked_items:
		assert(stocked_item.rotation_degrees == snack_bar.item_shelf.stocked_item_rotation_degrees)

	var prize_data := ShelfItemData.new()
	prize_data.item_id = "plush_prize_test"
	prize_data.display_name = "Plush Prize"
	prize_data.item_type = ShelfItemData.ItemType.PRIZE
	prize_data.visual_size = Vector3(0.1, 0.1, 0.1)
	prize_data.box_footprint = Vector2(0.12, 0.12)
	prize_data.shelf_footprint = Vector2(0.12, 0.12)
	prize_data.items_per_box = 1
	var prize_box := ItemBox.new()
	prize_box.setup(prize_data)
	add_child(prize_box)
	assert(snack_bar.item_shelf.accepts_item(candy_data))
	assert(not snack_bar.item_shelf.accepts_item(prize_data))
	assert(await snack_bar.item_shelf.stock_from_box(prize_box) == 0)
	assert(prize_box.get_item_count() == 1)

	var prize_shelf := ItemShelf.new()
	prize_shelf.shelf_id = "prize_shelf_test"
	prize_shelf.accepted_item_types.append(ShelfItemData.ItemType.PRIZE)
	add_child(prize_shelf)
	var accepted_prize_box := ItemBox.new()
	accepted_prize_box.setup(prize_data)
	add_child(accepted_prize_box)
	assert(await prize_shelf.stock_from_box(accepted_prize_box) == 1)
	assert(prize_shelf.get_stocked_item_ids() == ["plush_prize_test"])
	var restored_prize_shelf := ItemShelf.new()
	restored_prize_shelf.accepted_item_types.append(ShelfItemData.ItemType.PRIZE)
	add_child(restored_prize_shelf)
	restored_prize_shelf.restore_stock(
		["plush_prize_test"],
		{"plush_prize_test": prize_data}
	)
	assert(restored_prize_shelf.stocked_items.size() == 1)
	assert(restored_prize_shelf.stocked_items[0].data.item_type == ShelfItemData.ItemType.PRIZE)
	prize_box.queue_free()
	accepted_prize_box.queue_free()
	prize_shelf.queue_free()
	restored_prize_shelf.queue_free()

	var food_guest := guest_scene.instantiate() as Guest
	add_child(food_guest)
	food_guest.budget = 10.0
	food_guest.hunger = 80.0
	var food_guest_hunger_before := food_guest.hunger
	var food_guest_budget_before := food_guest.budget
	var food_income_before := Economy.income_today
	candy_data.eat_duration_seconds = 0.01
	arcade.state = Attraction.State.BROKEN
	assert(food_guest._score_attraction(snack_bar) == 0.0)
	var register_scene := load("res://scenes/world/cash_register.tscn") as PackedScene
	var register := register_scene.instantiate() as CashRegister
	register.data = load("res://data/cash_register.tres") as AttractionData
	register.position = Vector3(-3.0, 0.5, 0.0)
	add_child(register)
	assert(register.is_in_group("cash_register"))
	assert(food_guest._score_attraction(register) == 0.0)
	assert(food_guest._score_attraction(snack_bar) > 0.0)
	food_guest.state = Guest.State.CHOOSE_ACTIVITY
	food_guest._choose_activity()
	assert(food_guest.target_attraction == snack_bar)
	assert(food_guest.state == Guest.State.WALKING)
	food_guest.global_position = snack_bar.get_guest_position()
	food_guest._walk_to_destination()
	assert(food_guest.carried_item == candy_data)
	assert(food_guest.target_attraction == register)
	assert(food_guest.budget == food_guest_budget_before)
	assert(snack_bar.item_shelf.stocked_items.size() == 15)
	food_guest.global_position = register.get_queue_position(food_guest)
	food_guest._walk_to_destination()
	assert(food_guest.state == Guest.State.WAITING)
	assert(register.get_customer_ready_for_checkout() == food_guest)
	player.current_interactable = register
	player._interact_with_target()
	var sale := register.active_transaction
	assert(sale != null)
	assert(player.is_making_change())
	assert(player.ui_movement_locked)
	assert(food_guest.state == Guest.State.WAITING)
	assert(food_guest.budget == food_guest_budget_before)
	assert(sale.get_tendered_cents() >= sale.total_cents)
	for bill: int in sale.tendered_bills:
		assert(CashTransaction.BILL_DENOMINATIONS.has(bill))
	assert(sale.get_change_due_cents() == sale.get_tendered_cents() - sale.total_cents)
	for bill: int in CashTransaction.make_bills(sale.get_bill_change_due()):
		assert(sale.add_change_bill(bill))
	assert(sale.add_change_bill(1))
	assert(not sale.is_change_correct())
	assert(not sale.complete())
	sale.remove_last_change_bill()
	assert(not sale.add_change_bill(3))
	assert(sale.is_change_correct())
	assert(sale.complete())
	assert(register.active_transaction == null)
	assert(not player.is_making_change())
	assert(not player.ui_movement_locked)
	assert(food_guest.state == Guest.State.EATING)
	assert(food_guest.carried_item == null)
	assert(register.guest_queue.is_empty())
	assert(food_guest.budget == food_guest_budget_before - candy_data.retail_price)
	assert(Economy.income_today == food_income_before + candy_data.retail_price)
	assert(Economy.attraction_income_today.has(register.instance_id))
	await get_tree().create_timer(0.02).timeout
	assert(food_guest.hunger < food_guest_hunger_before - 39.0)
	candy_data.eat_duration_seconds = 10.0
	arcade.state = Attraction.State.IDLE
	assert(snack_bar.item_shelf.stocked_items.size() == 15)
	food_guest.queue_free()

	var leaving_guest := guest_scene.instantiate() as Guest
	add_child(leaving_guest)
	leaving_guest.budget = 10.0
	leaving_guest._pick_up_food(snack_bar)
	assert(snack_bar.item_shelf.stocked_items.size() == 14)
	assert(register.guest_queue.has(leaving_guest))
	leaving_guest._begin_leaving()
	assert(leaving_guest.carried_item == null)
	assert(not register.guest_queue.has(leaving_guest))
	assert(snack_bar.item_shelf.stocked_items.size() == 15)
	leaving_guest.queue_free()

	var snack_record := PlacedAttraction.new()
	snack_record.instance_id = snack_bar.instance_id
	snack_record.attraction_id = "snack_bar"
	snack_record.shelf_stock["main_shelf"] = snack_bar.item_shelf.get_stocked_item_ids()
	var restored_snack_record := PlacedAttraction.from_dict(snack_record.to_dict())
	assert((restored_snack_record.shelf_stock["main_shelf"] as Array).size() == 15)
	var migrated_save := SaveManager._migrate_state(
		{"version": 1, "placed_attractions": []}
	)
	assert(int(migrated_save.get("version", 0)) == SaveManager.SAVE_VERSION)
	assert(migrated_save.get("item_boxes", []) == [])
	var migrated_v2_save := SaveManager._migrate_state(
		{
			"version": 2,
			"placed_attractions": [
				{"stocked_food_item_ids": ["candy_bar"]},
			],
			"food_boxes": [
				{"food_item_id": "candy_bar", "remaining_item_count": 3},
			],
		}
	)
	assert(
		migrated_v2_save["placed_attractions"][0]["shelf_stock"]["main_shelf"]
		== ["candy_bar"]
	)
	assert(migrated_v2_save["item_boxes"][0]["item_id"] == "candy_bar")
	assert(not migrated_v2_save.has("food_boxes"))

	assert(CashTransaction.make_bills(37) == [20, 10, 5, 1, 1])
	var coin_sale := CashTransaction.new(4.25, 3.0, "Test")
	assert(coin_sale.tendered_bills == [5])
	assert(coin_sale.get_change_due_cents() == 75)
	assert(coin_sale.get_bill_change_due() == 0)
	assert(coin_sale.get_coin_change_cents() == 75)
	assert(coin_sale.complete())

	print("Vertical slice smoke test passed")
	get_tree().quit(0)
