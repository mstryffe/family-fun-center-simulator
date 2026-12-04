extends Node

func _ready() -> void:
	assert(Economy.add_expense(100.0, "Test expense"))
	assert(Economy.money == 2400.0)
	Economy.add_income(25.0, "Test income")
	assert(Economy.money == 2425.0)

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

	print("Vertical slice smoke test passed")
	get_tree().quit(0)
