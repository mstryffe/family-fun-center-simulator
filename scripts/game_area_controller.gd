extends Node3D

@export var buildable_attractions: Array[AttractionData] = []
@export var guest_scene: PackedScene
@export var guest_spawn_interval: float = 12.0
@export var guest_spawn_position: Vector3 = Vector3(-5.0, 0.0, 7.0)
@export var placement_grid_size: float = 1.0
@export var placement_bounds: Vector2 = Vector2(11.0, 11.0)
@export var placement_surface_height: float = 0.0

@onready var player: CharacterBody3D = %Player

var build_menu: PanelContainer
var hud: CanvasLayer
var money_label: Label
var clock_label: Label
var rating_label: Label
var day_summary: PanelContainer
var placement_status: Label
var ghost: Attraction
var valid_placement_material: StandardMaterial3D
var invalid_placement_material: StandardMaterial3D
var placement_active: bool = false
var placement_valid: bool = false
var last_displayed_placement_valid: bool = false
var placement_rotation: float = 0.0
var selected_attraction_data: AttractionData
var placed_attractions: Dictionary = {}
var attraction_data_by_id: Dictionary = {}


func _ready() -> void:
	_index_buildable_attractions()
	_create_ui()
	_create_guest_spawner()
	_connect_signals()
	_load_save()


func _index_buildable_attractions() -> void:
	for data: AttractionData in buildable_attractions:
		if data == null:
			continue
		if data.attraction_id.is_empty() or data.scene == null:
			push_error("Buildable attractions require an ID and a scene")
			continue
		attraction_data_by_id[data.attraction_id] = data


func _connect_signals() -> void:
	Economy.money_changed.connect(_refresh_hud)
	GameClock.hour_changed.connect(_refresh_clock)
	GameClock.day_started.connect(_on_day_started)
	GameClock.day_ended.connect(_on_day_ended)
	Reputation.rating_changed.connect(_refresh_rating)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("build_menu") and not event.is_echo():
		if placement_active:
			_cancel_placement()
		_set_menu_visible(not build_menu.visible)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel") and not event.is_echo():
		if placement_active:
			_cancel_placement()
		elif build_menu.visible:
			_set_menu_visible(false)
		else:
			return
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("rotate_placement") and placement_active:
		placement_rotation = wrapf(placement_rotation + PI / 2.0, 0.0, TAU)
	elif event.is_action_pressed("place_object") and placement_active:
		_confirm_placement()
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if placement_active:
		_update_ghost()


func _create_ui() -> void:
	hud = CanvasLayer.new()
	add_child(hud)
	money_label = Label.new()
	money_label.position = Vector2(16, 16)
	hud.add_child(money_label)
	clock_label = Label.new()
	clock_label.position = Vector2(16, 48)
	hud.add_child(clock_label)
	rating_label = Label.new()
	rating_label.position = Vector2(16, 80)
	hud.add_child(rating_label)
	_refresh_hud(Economy.money)
	_refresh_clock(GameClock.hour)
	_refresh_rating(Reputation.rating)

	build_menu = PanelContainer.new()
	build_menu.position = Vector2(16, 112)
	build_menu.custom_minimum_size = Vector2(280, 220)
	build_menu.visible = false
	hud.add_child(build_menu)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	build_menu.add_child(margin)
	var layout := VBoxContainer.new()
	margin.add_child(layout)
	var title := Label.new()
	title.text = "Build Menu (F or Esc to close)"
	layout.add_child(title)
	if attraction_data_by_id.is_empty():
		var empty_label := Label.new()
		empty_label.text = "No attractions available."
		layout.add_child(empty_label)
	else:
		for data: AttractionData in buildable_attractions:
			if data == null or not attraction_data_by_id.has(data.attraction_id):
				continue
			var button := Button.new()
			button.text = "Purchase %s - $%0.2f" % [data.display_name, data.purchase_price]
			button.pressed.connect(_start_placement.bind(data))
			layout.add_child(button)
	var save_button := Button.new()
	save_button.text = "Save"
	save_button.pressed.connect(_save)
	layout.add_child(save_button)
	var load_button := Button.new()
	load_button.text = "Load"
	load_button.pressed.connect(_load_save)
	layout.add_child(load_button)

	placement_status = Label.new()
	placement_status.position = Vector2(16, 112)
	placement_status.visible = false
	hud.add_child(placement_status)

	day_summary = PanelContainer.new()
	day_summary.position = Vector2(420, 220)
	day_summary.size = Vector2(300, 180)
	day_summary.visible = false
	hud.add_child(day_summary)


func _create_ghost(data: AttractionData) -> bool:
	var instance := data.scene.instantiate()
	if not instance is Attraction:
		push_error("Buildable attraction scene must use the Attraction script")
		instance.free()
		return false
	ghost = instance as Attraction
	ghost.data = data
	ghost.is_placement_preview = true
	ghost.collision_layer = 0
	ghost.collision_mask = 0
	_disable_preview_collisions(ghost)
	ghost.visible = false
	add_child(ghost)
	valid_placement_material = _create_placement_material(Color(0.1, 0.9, 0.2, 0.65))
	invalid_placement_material = _create_placement_material(Color(0.95, 0.1, 0.1, 0.65))
	_set_preview_material(ghost, invalid_placement_material)
	return true


func _disable_preview_collisions(node: Node) -> void:
	if node is CollisionShape3D or node is CollisionPolygon3D:
		node.set("disabled", true)
	for child: Node in node.get_children():
		_disable_preview_collisions(child)


func _create_placement_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return material


func _set_preview_material(node: Node, material: StandardMaterial3D) -> void:
	if node is MeshInstance3D:
		node.material_overlay = material
	for child: Node in node.get_children():
		_set_preview_material(child, material)


func _create_guest_spawner() -> void:
	if guest_scene == null:
		return
	var timer := Timer.new()
	timer.name = "GuestSpawner"
	timer.wait_time = guest_spawn_interval
	timer.autostart = true
	timer.timeout.connect(_spawn_guest)
	add_child(timer)


func _start_placement(data: AttractionData) -> void:
	if not _create_ghost(data):
		return
	selected_attraction_data = data
	build_menu.visible = false
	placement_active = true
	placement_rotation = 0.0
	placement_valid = false
	last_displayed_placement_valid = false
	ghost.visible = true
	placement_status.text = "WASD: move | Mouse: look | Left click: place | R: rotate | Esc: cancel"
	placement_status.visible = true
	_set_placement_state()


func _update_ghost() -> void:
	var camera := player.get_node_or_null("Head/Camera3D") as Camera3D
	if camera == null:
		return
	var viewport_center := get_viewport().get_visible_rect().size * 0.5
	var origin := camera.project_ray_origin(viewport_center)
	var normal := camera.project_ray_normal(viewport_center)
	var surface_normal := global_transform.basis.y.normalized()
	var surface_point := to_global(Vector3(0.0, placement_surface_height, 0.0))
	var floor_hit: Variant = Plane(
		surface_normal,
		surface_point.dot(surface_normal)
	).intersects_ray(origin, normal)
	if floor_hit == null:
		placement_valid = false
		ghost.visible = false
		return
	var local_hit_position := to_local(floor_hit)
	var footprint := selected_attraction_data.footprint_size
	var grid_position := Vector3(
		roundf(local_hit_position.x / placement_grid_size) * placement_grid_size,
		placement_surface_height + footprint.y * 0.5,
		roundf(local_hit_position.z / placement_grid_size) * placement_grid_size
	)
	ghost.position = grid_position
	ghost.rotation.y = placement_rotation
	ghost.visible = true
	var footprint_rotated := absf(sin(placement_rotation)) > 0.5
	var half_width: float = footprint.z * 0.5 if footprint_rotated else footprint.x * 0.5
	var half_depth: float = footprint.x * 0.5 if footprint_rotated else footprint.z * 0.5
	placement_valid = (
		absf(grid_position.x) + half_width <= placement_bounds.x
		and absf(grid_position.z) + half_depth <= placement_bounds.y
		and not _overlaps_placed()
	)
	if placement_valid != last_displayed_placement_valid:
		_set_preview_material(
			ghost,
			valid_placement_material if placement_valid else invalid_placement_material
		)
		last_displayed_placement_valid = placement_valid


func _overlaps_placed() -> bool:
	var shape := BoxShape3D.new()
	shape.size = selected_attraction_data.footprint_size
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform = ghost.global_transform
	query.exclude = [player.get_rid(), ghost.get_rid()]
	return not get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func _confirm_placement() -> void:
	if not placement_valid:
		return
	if not Economy.add_expense(
		selected_attraction_data.purchase_price,
		"Placed " + selected_attraction_data.display_name
	):
		placement_status.text = "Not enough money to place this attraction."
		return
	var attraction := selected_attraction_data.scene.instantiate() as Attraction
	attraction.data = selected_attraction_data
	attraction.position = ghost.position
	attraction.rotation.y = placement_rotation
	add_child(attraction)
	var record := PlacedAttraction.new()
	record.instance_id = attraction.instance_id
	record.attraction_id = selected_attraction_data.attraction_id
	record.transform = attraction.transform
	placed_attractions[record.instance_id] = record
	placement_active = false
	ghost.visible = false
	placement_status.visible = false
	_set_ui_state(false, false)
	ghost.queue_free()
	ghost = null
	selected_attraction_data = null


func _cancel_placement() -> void:
	placement_active = false
	placement_valid = false
	ghost.visible = false
	placement_status.visible = false
	_set_ui_state(false, false)
	ghost.queue_free()
	ghost = null
	selected_attraction_data = null


func _set_menu_visible(visible: bool) -> void:
	build_menu.visible = visible
	_set_ui_state(visible, visible)


func _set_placement_state() -> void:
	player.set("ui_owns_mouse", true)
	player.set("ui_movement_locked", false)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _set_ui_state(mouse_visible: bool, movement_locked: bool) -> void:
	player.set("ui_owns_mouse", mouse_visible)
	player.set("ui_movement_locked", movement_locked)
	Input.mouse_mode = (
		Input.MOUSE_MODE_VISIBLE
		if mouse_visible
		else Input.MOUSE_MODE_CAPTURED
	)


func _spawn_guest() -> void:
	if not GameClock.is_open:
		return
	var guest := guest_scene.instantiate() as Guest
	guest.position = guest_spawn_position
	add_child(guest)


func _refresh_hud(_amount: float = 0.0) -> void:
	if money_label:
		money_label.text = "Money: $%0.2f" % Economy.money


func _refresh_clock(_hour: float) -> void:
	if clock_label:
		clock_label.text = "Day %d - %02d:00" % [GameClock.day, int(GameClock.hour)]


func _refresh_rating(_rating: float) -> void:
	if rating_label:
		rating_label.text = "Rating: %.1f / 5" % Reputation.rating


func _on_day_started(day: int) -> void:
	Economy.begin_day()
	day_summary.visible = false
	_set_ui_state(false, false)


func _on_day_ended(day: int) -> void:
	_set_ui_state(true, true)
	day_summary.visible = true
	for child in day_summary.get_children():
		child.queue_free()
	var layout := VBoxContainer.new()
	day_summary.add_child(layout)
	layout.add_child(Label.new())
	layout.get_child(0).text = "End of Day %d" % day
	var income := Label.new()
	income.text = "Income: $%0.2f" % Economy.income_today
	layout.add_child(income)
	var expenses := Label.new()
	expenses.text = "Expenses: $%0.2f" % Economy.expenses_today
	layout.add_child(expenses)
	var rating := Label.new()
	rating.text = "Rating: %.1f / 5" % Reputation.rating
	layout.add_child(rating)
	var continue_button := Button.new()
	continue_button.text = "Start Next Day"
	continue_button.pressed.connect(_advance_day)
	layout.add_child(continue_button)


func _advance_day() -> void:
	day_summary.visible = false
	_set_ui_state(false, false)
	GameClock.advance_day()


func _save() -> void:
	var records: Array[Dictionary] = []
	for record: PlacedAttraction in placed_attractions.values():
		records.append(record.to_dict())
	SaveManager.save_state(records)


func _load_save() -> void:
	var state: Dictionary = SaveManager.load_state()
	if state.is_empty():
		return
	for old in get_tree().get_nodes_in_group("attraction"):
		old.queue_free()
	placed_attractions.clear()
	var records: Array = state.get("placed_attractions", [])
	for raw_record in records:
		if not raw_record is Dictionary:
			continue
		var record := PlacedAttraction.from_dict(raw_record)
		var data: AttractionData = attraction_data_by_id.get(record.attraction_id)
		if data == null:
			continue
		var attraction := data.scene.instantiate() as Attraction
		attraction.data = data
		attraction.instance_id = record.instance_id
		attraction.transform = record.transform
		add_child(attraction)
		placed_attractions[record.instance_id] = record
