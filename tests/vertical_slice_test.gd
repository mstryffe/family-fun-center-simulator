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
	var arcade_scene := load("res://scenes/world/arcade_machine.tscn") as PackedScene
	var arcade := arcade_scene.instantiate() as Attraction
	arcade.data = arcade_data
	arcade.position = Vector3(0.0, 0.9, -1.5)
	add_child(arcade)

	var guest := Guest.new()
	guest.position = Vector3(0.0, 0.0, 2.5)
	add_child(guest)
	var income_before_guest_play: float = Economy.income_today
	await get_tree().create_timer(12.0).timeout
	assert(Economy.income_today >= income_before_guest_play + arcade_data.play_price)
	assert(is_instance_valid(guest))

	print("Vertical slice smoke test passed")
	get_tree().quit(0)
