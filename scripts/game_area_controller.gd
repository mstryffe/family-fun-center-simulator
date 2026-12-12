extends Node3D

const DEBUG_MONEY_GRANT: float = 1000.0
## Navmesh voxel size. The navigation map uses the same values so they line up.
const NAV_CELL_SIZE: float = 0.1
const NAV_CELL_HEIGHT: float = 0.1
## Clearance kept between the navmesh edge and obstacles. Slightly wider than a guest.
const NAV_AGENT_RADIUS: float = 0.35
const NAV_AGENT_HEIGHT: float = 1.6
const NAV_AGENT_MAX_CLIMB: float = 0.2
## Frames to wait before rebaking so freed nodes leave the tree first.
const NAV_REBAKE_DELAY_FRAMES: int = 2

@export var buildable_attractions: Array[AttractionData] = []
@export var shelf_items: Array[ShelfItemData] = []
@export var guest_scene: PackedScene
@export var guest_spawn_interval: float = 12.0
@export var guest_spawn_position: Vector3 = Vector3(-5.0, 0.0, 7.0)
@export var guest_wander_bounds: Vector2 = Vector2(9.5, 9.5)
@export var guest_exit_position: Vector3 = Vector3(0.0, 0.0, 12.5)
@export var placement_grid_size: float = 1.0
@export var placement_bounds: Vector2 = Vector2(11.0, 11.0)
@export var placement_surface_height: float = 0.0

@onready var player: CharacterBody3D = %Player

var build_menu: PanelContainer
var debug_controls: VBoxContainer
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
var shelf_item_data_by_id: Dictionary = {}
var attraction_price_controls: Dictionary = {}
var navigation_region: NavigationRegion3D
var navigation_bake_in_progress: bool = false
var navigation_rebake_frames: int = 0


func _ready() -> void:
	_index_buildable_attractions()
	_index_shelf_items()
	_create_ui()
	_create_guest_spawner()
	_connect_signals()
	_create_navigation()
	_load_save()
	_register_current_attractions()


func _index_buildable_attractions() -> void:
	for data: AttractionData in buildable_attractions:
		if data == null:
			continue
		if data.attraction_id.is_empty() or data.scene == null:
			push_error("Buildable attractions require an ID and a scene")
			continue
		attraction_data_by_id[data.attraction_id] = data
		if data.attraction_type == AttractionData.AttractionType.RIDE:
			Economy.register_attraction_type(data)


func _index_shelf_items() -> void:
	for data: ShelfItemData in shelf_items:
		if data == null or not data.is_valid():
			continue
		if shelf_item_data_by_id.has(data.item_id):
			push_error("Duplicate shelf item ID: " + data.item_id)
			continue
		shelf_item_data_by_id[data.item_id] = data


func _connect_signals() -> void:
	Economy.money_changed.connect(_refresh_hud)
	Economy.attraction_price_changed.connect(_refresh_attraction_price_control)
	Global.debug_settings_changed.connect(_refresh_debug_controls)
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
	if navigation_rebake_frames > 0 and not navigation_bake_in_progress:
		navigation_rebake_frames -= 1
		if navigation_rebake_frames == 0:
			_bake_navigation()


func _create_navigation() -> void:
	var map := get_world_3d().navigation_map
	NavigationServer3D.map_set_cell_size(map, NAV_CELL_SIZE)
	NavigationServer3D.map_set_cell_height(map, NAV_CELL_HEIGHT)
	navigation_region = NavigationRegion3D.new()
	navigation_region.name = "GuestNavigation"
	add_child(navigation_region)
	_request_navigation_rebake()


## Rebake the guest navmesh soon. Call after attractions are added, moved, or removed.
func _request_navigation_rebake() -> void:
	navigation_rebake_frames = NAV_REBAKE_DELAY_FRAMES


func _bake_navigation() -> void:
	var navigation_mesh := NavigationMesh.new()
	navigation_mesh.cell_size = NAV_CELL_SIZE
	navigation_mesh.cell_height = NAV_CELL_HEIGHT
	navigation_mesh.agent_radius = NAV_AGENT_RADIUS
	navigation_mesh.agent_height = NAV_AGENT_HEIGHT
	navigation_mesh.agent_max_climb = NAV_AGENT_MAX_CLIMB
	# Static bodies (floor, attractions, trash cans) shape the walkable area.
	# Guests and the player are CharacterBody3D, so they are not baked in.
	# The placement ghost has collision_layer 0, so it is skipped too.
	navigation_mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	var source_geometry := NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(navigation_mesh, source_geometry, self)
	navigation_bake_in_progress = true
	NavigationServer3D.bake_from_source_geometry_data_async(
		navigation_mesh,
		source_geometry,
		_on_navigation_baked.bind(navigation_mesh)
	)


func _on_navigation_baked(navigation_mesh: NavigationMesh) -> void:
	_apply_navigation_mesh.call_deferred(navigation_mesh)


func _apply_navigation_mesh(navigation_mesh: NavigationMesh) -> void:
	navigation_bake_in_progress = false
	if is_instance_valid(navigation_region):
		navigation_region.navigation_mesh = navigation_mesh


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
	build_menu.custom_minimum_size = Vector2(380, 360)
	build_menu.visible = false
	hud.add_child(build_menu)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	build_menu.add_child(margin)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(350, 330)
	margin.add_child(scroll)
	var layout := VBoxContainer.new()
	scroll.add_child(layout)
	var title := Label.new()
	title.text = "Build & Stock Menu (F or Esc to close)"
	layout.add_child(title)
	var price_heading := Label.new()
	price_heading.text = "Guest prices per play"
	layout.add_child(price_heading)
	if attraction_data_by_id.is_empty():
		var empty_label := Label.new()
		empty_label.text = "No attractions available."
		layout.add_child(empty_label)
	else:
		for data: AttractionData in buildable_attractions:
			if data == null or not attraction_data_by_id.has(data.attraction_id):
				continue
			if data.attraction_type == AttractionData.AttractionType.RIDE:
				var price_row := HBoxContainer.new()
				var price_label := Label.new()
				price_label.text = data.display_name
				price_row.add_child(price_label)
				var price_control := SpinBox.new()
				price_control.min_value = 0.0
				price_control.max_value = 1000.0
				price_control.step = 0.25
				price_control.value = Economy.get_attraction_price(
					data.attraction_id,
					data.play_price
				)
				price_control.value_changed.connect(
					_on_attraction_price_changed.bind(data.attraction_id)
				)
				price_row.add_child(price_control)
				layout.add_child(price_row)
				attraction_price_controls[data.attraction_id] = price_control

			var button := Button.new()
			button.text = "Purchase %s - $%0.2f" % [data.display_name, data.purchase_price]
			button.pressed.connect(_start_placement.bind(data))
			layout.add_child(button)
	var stock_heading := Label.new()
	stock_heading.text = "Shelf items"
	layout.add_child(stock_heading)
	if shelf_item_data_by_id.is_empty():
		var no_items_label := Label.new()
		no_items_label.text = "No shelf items available."
		layout.add_child(no_items_label)
	else:
		for item_data: ShelfItemData in shelf_items:
			if item_data == null or not shelf_item_data_by_id.has(item_data.item_id):
				continue
			var item_button := Button.new()
			item_button.text = (
				"Buy box of %s (%d) - $%0.2f"
				% [
					item_data.display_name,
					item_data.items_per_box,
					item_data.box_purchase_price,
				]
			)
			item_button.pressed.connect(_purchase_item_box.bind(item_data))
			layout.add_child(item_button)
	debug_controls = VBoxContainer.new()
	layout.add_child(debug_controls)
	var debug_heading := Label.new()
	debug_heading.text = "Debug"
	debug_controls.add_child(debug_heading)
	var debug_money_button := Button.new()
	debug_money_button.text = "Give $1000"
	debug_money_button.pressed.connect(_grant_debug_money)
	debug_controls.add_child(debug_money_button)
	var debug_spawn_guest_button := Button.new()
	debug_spawn_guest_button.text = "Force Spawn Guest"
	debug_spawn_guest_button.pressed.connect(_force_spawn_guest)
	debug_controls.add_child(debug_spawn_guest_button)
	_refresh_debug_controls()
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
	day_summary.custom_minimum_size = Vector2(360, 300)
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
	_request_navigation_rebake()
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


func _purchase_item_box(item_data: ShelfItemData) -> void:
	if not Economy.add_expense(
		item_data.box_purchase_price,
		"Purchased box of " + item_data.display_name
	):
		player.show_interaction_feedback("Not enough money to buy this box.")
		return
	var box := ItemBox.new()
	box.setup(item_data)
	add_child(box)
	box.global_position = player.global_position - player.global_basis.z * 1.0
	box.global_position.y = 0.02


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
	_spawn_guest_instance()


func _force_spawn_guest() -> void:
	_spawn_guest_instance()


func _spawn_guest_instance() -> void:
	if guest_scene == null:
		push_error("Cannot spawn a guest without a guest scene")
		return
	var guest := guest_scene.instantiate() as Guest
	guest.position = guest_spawn_position
	guest.wander_bounds = guest_wander_bounds
	guest.exit_position = to_global(guest_exit_position)
	guest.wander_transform = global_transform
	add_child(guest)


func _grant_debug_money() -> void:
	Economy.grant_money(DEBUG_MONEY_GRANT, "Debug grant")


func _refresh_debug_controls() -> void:
	if debug_controls:
		debug_controls.visible = Global.debug_mode


func _on_attraction_price_changed(price: float, attraction_id: String) -> void:
	Economy.set_attraction_price(attraction_id, price)


func _refresh_attraction_price_control(attraction_id: String, price: float) -> void:
	var control := attraction_price_controls.get(attraction_id) as SpinBox
	if control:
		control.set_value_no_signal(price)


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
	_register_current_attractions()
	day_summary.visible = false
	_set_ui_state(false, false)


func _register_current_attractions() -> void:
	for attraction: Attraction in get_tree().get_nodes_in_group("attraction"):
		if not attraction.is_queued_for_deletion() and attraction.data:
			Economy.register_attraction_instance(
				attraction.instance_id,
				attraction.data.display_name
			)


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
	var earnings_heading := Label.new()
	earnings_heading.text = "Earnings by attraction"
	layout.add_child(earnings_heading)
	var earnings_scroll := ScrollContainer.new()
	earnings_scroll.custom_minimum_size = Vector2(320, 120)
	layout.add_child(earnings_scroll)
	var earnings_list := VBoxContainer.new()
	earnings_scroll.add_child(earnings_list)
	var attraction_ids: Array = Economy.attraction_income_today.keys()
	attraction_ids.sort()
	var name_counts: Dictionary = {}
	for attraction_id: String in attraction_ids:
		var earnings: Dictionary = Economy.attraction_income_today[attraction_id]
		var display_name: String = str(earnings.get("display_name", attraction_id))
		var instance_number: int = int(name_counts.get(display_name, 0)) + 1
		name_counts[display_name] = instance_number
		var line := Label.new()
		line.text = "%s #%d: $%0.2f" % [
			display_name,
			instance_number,
			float(earnings.get("amount", 0.0)),
		]
		earnings_list.add_child(line)
	if attraction_ids.is_empty():
		var empty_earnings := Label.new()
		empty_earnings.text = "No attraction income today."
		earnings_list.add_child(empty_earnings)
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
	for node: Node in get_tree().get_nodes_in_group("attraction"):
		if not node is Attraction:
			continue
		var attraction := node as Attraction
		var record := placed_attractions.get(attraction.instance_id) as PlacedAttraction
		if record:
			record.shelf_stock.clear()
			_collect_shelf_stock(attraction, record.shelf_stock)
	for record: PlacedAttraction in placed_attractions.values():
		records.append(record.to_dict())
	var item_boxes: Array[Dictionary] = []
	for node: Node in get_tree().get_nodes_in_group("item_box"):
		if node is ItemBox:
			item_boxes.append((node as ItemBox).to_dict())
	SaveManager.save_state(records, item_boxes)


func _collect_shelf_stock(node: Node, shelf_stock: Dictionary) -> void:
	if node is ItemShelf:
		var item_shelf := node as ItemShelf
		shelf_stock[item_shelf.shelf_id] = item_shelf.get_stocked_item_ids()
	for child: Node in node.get_children():
		_collect_shelf_stock(child, shelf_stock)


func _load_save() -> void:
	for node: Node in get_tree().get_nodes_in_group("item_shelf"):
		if node is ItemShelf and (node as ItemShelf).stocking_in_progress:
			player.show_interaction_feedback("Wait for shelf stocking to finish before loading.")
			return
	var state: Dictionary = SaveManager.load_state()
	if state.is_empty():
		return
	for old in get_tree().get_nodes_in_group("attraction"):
		old.queue_free()
	player.clear_carried_item_box()
	for old_box in get_tree().get_nodes_in_group("item_box"):
		old_box.queue_free()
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
		_restore_shelf_stock(attraction, record.shelf_stock)
		placed_attractions[record.instance_id] = record
	_restore_item_boxes(state.get("item_boxes", []))
	_request_navigation_rebake()


func _restore_shelf_stock(node: Node, shelf_stock: Dictionary) -> void:
	if node is ItemShelf:
		var item_shelf := node as ItemShelf
		var raw_ids: Variant = shelf_stock.get(item_shelf.shelf_id, [])
		if raw_ids is Array:
			var item_ids: Array[String] = []
			for raw_id: Variant in raw_ids:
				item_ids.append(str(raw_id))
			item_shelf.restore_stock(item_ids, shelf_item_data_by_id)
	for child: Node in node.get_children():
		_restore_shelf_stock(child, shelf_stock)


func _restore_item_boxes(raw_boxes: Variant) -> void:
	if not raw_boxes is Array:
		push_warning("Save data contains an invalid item box list")
		return
	for raw_box: Variant in raw_boxes:
		if not raw_box is Dictionary:
			continue
		var item_data := shelf_item_data_by_id.get(str(raw_box.get("item_id", ""))) as ShelfItemData
		if item_data == null:
			push_warning("Save data references an unknown shelf item")
			continue
		var item_count := clampi(
			int(raw_box.get("remaining_item_count", item_data.items_per_box)),
			0,
			item_data.items_per_box
		)
		if item_count == 0:
			continue
		var box := ItemBox.new()
		box.setup(item_data, item_count)
		add_child(box)
		var raw_position: Variant = raw_box.get("position", [0.0, 0.02, 0.0])
		if raw_position is Array and raw_position.size() >= 3:
			box.global_position = Vector3(
				float(raw_position[0]),
				float(raw_position[1]),
				float(raw_position[2])
			)
		box.global_rotation.y = float(raw_box.get("rotation_y", 0.0))
		if bool(raw_box.get("held", false)) and not player.pick_up_item_box(box):
			push_warning("Could not restore a saved held item box; left it on the ground")
