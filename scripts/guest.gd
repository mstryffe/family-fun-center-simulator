class_name Guest
extends CharacterBody3D

signal guest_completed

enum State {
	ARRIVING,
	CHOOSE_ACTIVITY,
	WALKING,
	WAITING,
	PLAYING,
	EATING,
	WANDERING,
	LEAVING,
}

const DEBUG_NEEDS_REFRESH_SECONDS: float = 0.25

@export var guest_type: GuestTypeData
@export var wander_bounds: Vector2 = Vector2(9.5, 9.5)
@export var exit_position: Vector3 = Vector3(0.0, 0.0, 12.5)

var wander_transform: Transform3D = Transform3D.IDENTITY
var queue_number_label: Label3D
var debug_needs_label: Label3D
var queue_number: int = 0
var state: State = State.ARRIVING
var target_attraction: Attraction
var destination: Vector3
var budget: float = 0.0
var fun: float = 0.0
var hunger: float = 0.0
var patience: float = 0.0
var visit_time_remaining: float = 0.0
var wander_wait_remaining: float = 0.0
var satisfaction_recorded: bool = false
var debug_needs_refresh_remaining: float = 0.0
var trash_drop_remaining: float = 0.0
var nearby_broken_attractions: Dictionary = {}
var broken_attraction_exposure_seconds: float = 0.0
## Unpaid item the guest is carrying to a cash register.
var carried_item: ShelfItemData
var carried_item_source: SnackBar
var carried_item_visual: ShelfItemVisual
var navigation_agent: NavigationAgent3D
var move_requested_this_frame: bool = false

const TRASH_SCENE: PackedScene = preload("res://scenes/world/trash.tscn")
const TRASH_DROP_DISTANCE: float = 2.25
const TRASH_DROP_CHANCE: float = 0.1
const TRASH_PATIENCE_DECAY_PER_SECOND: float = 6.0
## Extra walking distance (meters) a guest will accept to avoid one person in a register line.
const REGISTER_QUEUE_COST_PER_GUEST: float = 3.0
## Personal space used to steer around other guests.
const AVOIDANCE_RADIUS: float = 0.3
## Only repath when the destination moves farther than this (queue spots shift).
const REPATH_TARGET_DISTANCE: float = 0.2
const WANDER_PICK_ATTEMPTS: int = 8


func _ready() -> void:
	if guest_type == null:
		push_error("Guest requires a GuestTypeData resource")
		queue_free()
		return

	add_to_group("guest")
	trash_drop_remaining = randf_range(8.0, 18.0)
	budget = randf_range(guest_type.min_budget, guest_type.max_budget)
	fun = guest_type.starting_fun
	hunger = guest_type.starting_hunger
	patience = guest_type.starting_patience
	visit_time_remaining = randf_range(
		guest_type.min_visit_seconds,
		guest_type.max_visit_seconds
	)

	var mesh := MeshInstance3D.new()
	var capsule_mesh := CapsuleMesh.new()
	capsule_mesh.radius = 0.25
	capsule_mesh.height = 1.6
	mesh.mesh = capsule_mesh
	mesh.position.y = 0.8
	add_child(mesh)

	var collision := CollisionShape3D.new()
	var capsule_shape := CapsuleShape3D.new()
	capsule_shape.radius = 0.25
	capsule_shape.height = 1.6
	collision.shape = capsule_shape
	collision.position.y = 0.8
	add_child(collision)

	navigation_agent = NavigationAgent3D.new()
	navigation_agent.name = "NavigationAgent3D"
	navigation_agent.path_desired_distance = 0.35
	navigation_agent.target_desired_distance = 0.4
	navigation_agent.height = 1.6
	navigation_agent.radius = AVOIDANCE_RADIUS
	navigation_agent.neighbor_distance = 3.0
	navigation_agent.time_horizon_agents = 0.75
	navigation_agent.max_speed = guest_type.walk_speed
	navigation_agent.avoidance_enabled = true
	navigation_agent.velocity_computed.connect(_on_navigation_velocity_computed)
	add_child(navigation_agent)

	queue_number_label = Label3D.new()
	queue_number_label.name = "QueueNumber"
	queue_number_label.position = Vector3(0.0, 2.0, 0.0)
	queue_number_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	queue_number_label.font_size = 64
	queue_number_label.outline_size = 8
	queue_number_label.outline_modulate = Color.BLACK
	queue_number_label.modulate = Color.WHITE
	queue_number_label.visible = false
	add_child(queue_number_label)
	Global.debug_settings_changed.connect(_refresh_queue_number_visibility)

	debug_needs_label = Label3D.new()
	debug_needs_label.name = "DebugNeeds"
	debug_needs_label.position = Vector3(0.65, 1.3, 0.0)
	debug_needs_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	debug_needs_label.font_size = 28
	debug_needs_label.outline_size = 6
	debug_needs_label.outline_modulate = Color.BLACK
	debug_needs_label.modulate = Color(0.9, 0.95, 1.0, 1.0)
	debug_needs_label.visible = false
	add_child(debug_needs_label)
	Global.debug_settings_changed.connect(_refresh_debug_needs_visibility)
	_refresh_debug_needs_visibility()

	await get_tree().create_timer(0.5).timeout
	state = State.CHOOSE_ACTIVITY


func _physics_process(delta: float) -> void:
	move_requested_this_frame = false
	_run_state(delta)
	if not move_requested_this_frame:
		_stop_moving()


func _run_state(delta: float) -> void:
	if Global.debug_mode:
		debug_needs_refresh_remaining += delta
		if debug_needs_refresh_remaining >= DEBUG_NEEDS_REFRESH_SECONDS:
			debug_needs_refresh_remaining = 0.0
			_refresh_debug_needs_text()

	if state != State.ARRIVING and state != State.LEAVING:
		_update_needs(delta)
		_update_trash_drop(delta)
		visit_time_remaining -= delta
		if (
			state != State.PLAYING
			and state != State.EATING
			and (hunger >= 100.0 or patience <= 0.0 or visit_time_remaining <= 0.0)
		):
			_begin_leaving()

	match state:
		State.CHOOSE_ACTIVITY:
			_choose_activity()
		State.WALKING:
			_walk_to_destination()
		State.WAITING:
			_wait_for_attraction(delta)
		State.EATING:
			_walk_while_eating()
		State.WANDERING:
			_wait_and_choose_next_activity(delta)
		State.LEAVING:
			_walk_to_exit()


func _update_needs(delta: float) -> void:
	fun = maxf(fun - guest_type.fun_decay_per_second * delta, 0.0)
	hunger = minf(hunger + guest_type.hunger_growth_per_second * delta, 100.0)
	patience = maxf(patience - guest_type.patience_decay_per_second * delta, 0.0)
	if not nearby_broken_attractions.is_empty():
		var exposure: float = delta * nearby_broken_attractions.size()
		patience = maxf(
			patience - guest_type.broken_attraction_patience_penalty_per_second * exposure,
			0.0
		)
		broken_attraction_exposure_seconds += exposure
	if _is_near_ground_trash():
		patience = maxf(
			patience - TRASH_PATIENCE_DECAY_PER_SECOND * delta,
			0.0
		)


func _is_near_ground_trash() -> bool:
	for node: Node in get_tree().get_nodes_in_group("trash"):
		if not node is Trash:
			continue
		if global_position.distance_to(node.global_position) <= TRASH_DROP_DISTANCE:
			return true
	return false


func _update_trash_drop(delta: float) -> void:
	trash_drop_remaining -= delta
	if trash_drop_remaining > 0.0:
		return
	trash_drop_remaining = randf_range(12.0, 24.0)
	if randf() >= TRASH_DROP_CHANCE:
		return
	var trash := TRASH_SCENE.instantiate() as Trash
	trash.position = Vector3(
		global_position.x + randf_range(-0.35, 0.35),
		0.05,
		global_position.z + randf_range(-0.35, 0.35)
	)
	get_parent().add_child(trash)


func set_queue_number(number: int) -> void:
	queue_number = maxi(number, 0)
	_refresh_queue_number_visibility()


func _refresh_queue_number_visibility() -> void:
	if queue_number_label:
		queue_number_label.text = str(queue_number)
		queue_number_label.visible = (
			queue_number > 0 and Global.debug_mode
		)


func _refresh_debug_needs_visibility() -> void:
	if debug_needs_label:
		debug_needs_label.visible = Global.debug_mode
		_refresh_debug_needs_text()


func _refresh_debug_needs_text() -> void:
	if debug_needs_label:
		var target_name := (
			target_attraction.data.display_name
			if is_instance_valid(target_attraction) and target_attraction.data
			else "none"
		)
		debug_needs_label.text = (
			"Fun: %d%%\nHunger: %d%%\nPatience: %d%%\n%s -> %s\nHolding: %s"
			% [
				roundi(fun),
				roundi(hunger),
				roundi(patience),
				State.keys()[state],
				target_name,
				carried_item.display_name if carried_item else "nothing",
			]
		)


func _choose_activity() -> void:
	var candidates: Array[Attraction] = []
	var scores: Array[float] = []
	var total_score: float = 0.0

	for node: Node in get_tree().get_nodes_in_group("attraction"):
		if not node is Attraction:
			continue
		var attraction := node as Attraction
		var score := _score_attraction(attraction)
		if score <= 0.0:
			continue
		candidates.append(attraction)
		scores.append(score)
		total_score += score

	if candidates.is_empty() or total_score <= 0.0:
		_start_wandering()
		return

	var choice := randf() * total_score
	for index: int in range(candidates.size()):
		choice -= scores[index]
		if choice <= 0.0:
			target_attraction = candidates[index]
			if (
				target_attraction.data.attraction_type
				== AttractionData.AttractionType.SNACK_BAR
			):
				var snack_bar := _get_snack_bar(target_attraction)
				if snack_bar == null:
					_start_wandering()
					return
				destination = snack_bar.get_guest_position()
			else:
				target_attraction.enqueue_guest(self)
				_update_queue_destination()
			state = State.WALKING
			return

	_start_wandering()


func _score_snack_bar(snack_bar: SnackBar) -> float:
	if carried_item != null or _find_cash_register() == null:
		return 0.0
	var food_data := snack_bar.get_food_offer_for_guest(self)
	if food_data == null or hunger <= 0.0:
		return 0.0
	var hunger_need := hunger / 100.0
	var hunger_served := minf(food_data.hunger_satiation / maxf(hunger, 0.01), 1.0)
	var affordability := 1.0 / (
		1.0 + food_data.retail_price / maxf(budget, 0.01)
	)
	var distance := global_position.distance_to(snack_bar.global_position)
	var distance_score := 1.0 / (1.0 + distance / 5.0)
	return hunger_need * hunger_served * affordability * distance_score


func _score_attraction(attraction: Attraction) -> float:
	var data := attraction.data
	if data == null or data.attraction_type == AttractionData.AttractionType.CASH_REGISTER:
		return 0.0
	if data.attraction_type == AttractionData.AttractionType.SNACK_BAR:
		var snack_bar := _get_snack_bar(attraction)
		return _score_snack_bar(snack_bar) if snack_bar != null else 0.0
	if (
		attraction.state == Attraction.State.BROKEN
		or attraction.state == Attraction.State.REPAIRING
	):
		return 0.0
	var play_price := Economy.get_attraction_price(data.attraction_id, data.play_price)
	if play_price > budget:
		return 0.0

	var appeal := data.appeal
	if guest_type.preferred_attraction_ids.has(data.attraction_id):
		appeal = minf(appeal * 1.25, 1.0)
	var fun_need := 1.0 - fun / 100.0
	var appeal_score := appeal * lerpf(0.5, 1.0, fun_need)
	var price_score := 1.0 - play_price / maxf(budget, 0.01)
	var queue_score := 1.0 / (1.0 + float(attraction.get_queue_length()))
	queue_score *= patience / 100.0
	var distance := global_position.distance_to(attraction.global_position)
	var distance_score := 1.0 / (1.0 + distance / 5.0)
	distance_score *= 1.0 - hunger / 200.0

	var need_factor := (1.0 - hunger / 300.0) * patience / 100.0
	var weighted_score := (
		appeal_score * guest_type.appeal_weight
		+ price_score * guest_type.price_weight
		+ queue_score * guest_type.queue_weight
		+ distance_score * guest_type.distance_weight
	)
	return weighted_score * need_factor


func _update_queue_destination() -> void:
	if not is_instance_valid(target_attraction):
		return
	destination = target_attraction.get_queue_position(self)
	destination.y = global_position.y


func _get_snack_bar(attraction: Attraction) -> SnackBar:
	var snack_bar := attraction as SnackBar
	if snack_bar == null:
		push_error(
			"Attraction '%s' is typed as a snack bar but does not use a SnackBar scene"
			% attraction.data.display_name
		)
	return snack_bar


func _walk_to_destination() -> void:
	if target_attraction != null:
		if not is_instance_valid(target_attraction):
			_start_wandering()
			return
		if (
			target_attraction.data.attraction_type
			== AttractionData.AttractionType.SNACK_BAR
		):
			var snack_bar := _get_snack_bar(target_attraction)
			if snack_bar == null:
				_start_wandering()
				return
			destination = snack_bar.get_guest_position()
		else:
			_update_queue_destination()

	var direction := destination - global_position
	direction.y = 0.0
	if direction.length() <= 0.45:
		if (
			is_instance_valid(target_attraction)
			and target_attraction.data.attraction_type == AttractionData.AttractionType.SNACK_BAR
		):
			var snack_bar := _get_snack_bar(target_attraction)
			if snack_bar == null:
				_start_wandering()
				return
			_pick_up_food(snack_bar)
		elif is_instance_valid(target_attraction):
			state = State.WAITING
			_try_start_attraction()
		else:
			state = State.WANDERING
			wander_wait_remaining = randf_range(1.0, 3.0)
		return
	_navigate_to(destination)


func _wait_for_attraction(delta: float) -> void:
	if not is_instance_valid(target_attraction):
		_start_wandering()
		return
	patience = maxf(
		patience - guest_type.queue_patience_decay_per_second * delta,
		0.0
	)
	_update_queue_destination()
	var direction := destination - global_position
	direction.y = 0.0
	if direction.length() > 0.45:
		state = State.WALKING
		return
	_try_start_attraction()


func _try_start_attraction() -> void:
	if not is_instance_valid(target_attraction):
		_start_wandering()
		return
	if target_attraction.start_guest_play(self):
		_use_attraction()


func _use_attraction() -> void:
	state = State.PLAYING
	var fun_gained: float = await target_attraction.play_as_guest()
	fun = minf(fun + fun_gained, 100.0)
	target_attraction = null
	if hunger >= 100.0 or patience <= 0.0 or visit_time_remaining <= 0.0:
		_begin_leaving()
	else:
		_start_wandering()


## Return the open register with the best mix of short line and short walk.
func _find_cash_register() -> CashRegister:
	var best_register: CashRegister
	var best_cost: float = INF
	for node: Node in get_tree().get_nodes_in_group("cash_register"):
		var register := node as CashRegister
		if register == null or register.is_queued_for_deletion():
			continue
		var cost := (
			float(register.get_queue_length()) * REGISTER_QUEUE_COST_PER_GUEST
			+ global_position.distance_to(register.global_position)
		)
		if cost < best_cost:
			best_cost = cost
			best_register = register
	return best_register


func _pick_up_food(snack_bar: SnackBar) -> void:
	var register := _find_cash_register()
	if register == null:
		_start_wandering()
		return
	var food_data := snack_bar.take_food_for_guest(self)
	if food_data == null:
		_start_wandering()
		return
	carried_item = food_data
	carried_item_source = snack_bar
	carried_item_visual = ShelfItemVisual.new()
	carried_item_visual.configure(food_data)
	carried_item_visual.position = Vector3(0.28, 1.0, 0.24)
	add_child(carried_item_visual)
	target_attraction = register
	register.enqueue_guest(self)
	_update_queue_destination()
	state = State.WALKING


## Whether this guest is at the front spot of the register with something to buy.
func is_ready_for_checkout(register: CashRegister) -> bool:
	return (
		target_attraction == register
		and carried_item != null
		and state == State.WAITING
	)


func get_checkout_total() -> float:
	return carried_item.retail_price if carried_item != null else 0.0


func get_checkout_summary() -> String:
	return carried_item.display_name if carried_item != null else "nothing"


## Called by the register after payment. The guest now owns the item.
func complete_checkout() -> void:
	var food_data := carried_item as FoodItemData
	_clear_carried_item()
	target_attraction = null
	set_queue_number(0)
	if food_data != null:
		_eat_food(food_data)
	else:
		_start_wandering()


## Called by the register when the guest cannot pay. Unpaid items go back.
func cancel_checkout() -> void:
	_start_wandering()


func _return_carried_item() -> void:
	if carried_item == null:
		return
	if (
		is_instance_valid(carried_item_source)
		and not carried_item_source.is_queued_for_deletion()
		and carried_item is FoodItemData
	):
		carried_item_source.return_food(carried_item as FoodItemData)
	_clear_carried_item()


func _clear_carried_item() -> void:
	carried_item = null
	carried_item_source = null
	if is_instance_valid(carried_item_visual):
		carried_item_visual.queue_free()
	carried_item_visual = null


func _eat_food(food_data: FoodItemData) -> void:
	state = State.EATING
	target_attraction = null
	# Stroll away while eating so the guest frees up the register or counter spot.
	_pick_wander_destination()
	var food_visual := ShelfItemVisual.new()
	food_visual.configure(food_data)
	food_visual.position = Vector3(0.28, 1.0, 0.24)
	add_child(food_visual)
	await get_tree().create_timer(food_data.eat_duration_seconds).timeout
	if not is_instance_valid(self):
		return
	hunger = maxf(hunger - food_data.hunger_satiation, 0.0)
	food_visual.queue_free()
	if hunger >= 100.0 or patience <= 0.0 or visit_time_remaining <= 0.0:
		_begin_leaving()
	else:
		_start_wandering()


func _start_wandering() -> void:
	_return_carried_item()
	if is_instance_valid(target_attraction):
		target_attraction.remove_guest_from_queue(self)
	target_attraction = null
	set_queue_number(0)
	_pick_wander_destination()
	state = State.WALKING


func _pick_wander_destination() -> void:
	var map := get_world_3d().navigation_map
	var map_ready := NavigationServer3D.map_get_iteration_id(map) > 0
	for _attempt: int in range(WANDER_PICK_ATTEMPTS):
		var local_destination := Vector3(
			randf_range(-wander_bounds.x, wander_bounds.x),
			0.0,
			randf_range(-wander_bounds.y, wander_bounds.y)
		)
		destination = wander_transform * local_destination
		destination.y = global_position.y
		if not map_ready:
			return
		# Snap to walkable floor so guests never wander into an attraction.
		# Reject points that land on top of an attraction instead of the floor.
		var snapped_point := NavigationServer3D.map_get_closest_point(map, destination)
		if absf(snapped_point.y - global_position.y) < 0.3:
			destination = Vector3(snapped_point.x, global_position.y, snapped_point.z)
			return


## Walk toward the current wander destination while eating, then stand and finish.
func _walk_while_eating() -> void:
	var direction := destination - global_position
	direction.y = 0.0
	if direction.length() <= 0.45:
		return
	_navigate_to(destination)


func _wait_and_choose_next_activity(delta: float) -> void:
	wander_wait_remaining -= delta
	if wander_wait_remaining <= 0.0:
		state = State.CHOOSE_ACTIVITY


func _begin_leaving() -> void:
	_return_carried_item()
	if is_instance_valid(target_attraction):
		target_attraction.remove_guest_from_queue(self)
	target_attraction = null
	state = State.LEAVING


func _walk_to_exit() -> void:
	var direction := exit_position - global_position
	direction.y = 0.0
	if direction.length() <= 0.5:
		_record_satisfaction()
		guest_completed.emit()
		queue_free()
		return
	_navigate_to(exit_position)


func _record_satisfaction() -> void:
	if satisfaction_recorded:
		return
	satisfaction_recorded = true
	var weight_total := (
		guest_type.fun_satisfaction_weight
		+ guest_type.hunger_satisfaction_weight
		+ guest_type.patience_satisfaction_weight
	)
	if weight_total <= 0.0:
		push_warning("Guest satisfaction weights must sum to more than zero")
		return
	var satisfaction := (
		fun / 100.0 * guest_type.fun_satisfaction_weight
		+ (1.0 - hunger / 100.0) * guest_type.hunger_satisfaction_weight
		+ patience / 100.0 * guest_type.patience_satisfaction_weight
	) / weight_total
	satisfaction -= (
		broken_attraction_exposure_seconds
		* guest_type.broken_attraction_satisfaction_penalty_per_second
	)
	satisfaction = clampf(satisfaction, 0.0, 1.0)
	Reputation.add_satisfaction((satisfaction - 0.5) * guest_type.reputation_impact)


func enter_broken_attraction_range(attraction: Attraction) -> void:
	if not nearby_broken_attractions.has(attraction.instance_id):
		nearby_broken_attractions[attraction.instance_id] = true


func leave_broken_attraction_range(attraction: Attraction) -> void:
	nearby_broken_attractions.erase(attraction.instance_id)


## Follow the navmesh path toward target. Avoidance adjusts the final velocity.
func _navigate_to(target: Vector3) -> void:
	move_requested_this_frame = true
	var flat_target := Vector3(target.x, global_position.y, target.z)
	if (
		navigation_agent.target_position.distance_squared_to(flat_target)
		> REPATH_TARGET_DISTANCE * REPATH_TARGET_DISTANCE
	):
		navigation_agent.target_position = flat_target
	var next_position := navigation_agent.get_next_path_position()
	# Once the path ends (or no navmesh exists yet), head straight for the target.
	# This also covers targets just off the navmesh, such as the exit.
	if navigation_agent.is_navigation_finished():
		next_position = flat_target
	var direction := next_position - global_position
	direction.y = 0.0
	if direction.length_squared() < 0.0001:
		direction = flat_target - global_position
		direction.y = 0.0
	if direction.length_squared() < 0.0001:
		move_requested_this_frame = false
		return
	navigation_agent.velocity = direction.normalized() * guest_type.walk_speed


func _on_navigation_velocity_computed(safe_velocity: Vector3) -> void:
	if not move_requested_this_frame:
		return
	velocity = Vector3(safe_velocity.x, 0.0, safe_velocity.z)
	if velocity.length_squared() > 0.0001:
		rotation.y = atan2(velocity.x, velocity.z)
	move_and_slide()


## Standing guests report zero velocity so others treat them as still obstacles.
func _stop_moving() -> void:
	velocity = Vector3.ZERO
	if navigation_agent and navigation_agent.velocity != Vector3.ZERO:
		navigation_agent.velocity = Vector3.ZERO
