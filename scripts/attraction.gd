class_name Attraction
extends Interactable

signal guest_started(instance_id: String)
signal guest_finished(instance_id: String)
signal broke_down(instance_id: String)
signal repaired(instance_id: String)

@export var data: AttractionData
@export var is_placement_preview: bool = false

enum State { IDLE, IN_USE, BROKEN, REPAIRING }

const RELIABILITY_BREAKDOWN_MULTIPLIER: float = 0.1

var state: State = State.IDLE
var instance_id: String = ""
var guest_queue: Array[Guest] = []
var active_guest: Guest
var broken_proximity_area: Area3D
var broken_indicator: Label3D
var broken_overlay: StandardMaterial3D
var breakdown_timer: Timer


func _ready() -> void:
	super._ready()
	if instance_id.is_empty():
		instance_id = "%s_%d" % [data.attraction_id if data else "attraction", get_instance_id()]
	if is_placement_preview or data == null:
		return
	add_to_group("attraction")
	if data.attraction_type != AttractionData.AttractionType.RIDE:
		return

	Economy.register_attraction_instance(instance_id, data.display_name)
	_create_broken_visuals()
	_create_broken_proximity_area()
	_create_breakdown_timer()
	_refresh_interaction_prompt()
	Economy.attraction_price_changed.connect(_refresh_interaction_prompt)


func _exit_tree() -> void:
	if broken_proximity_area and broken_proximity_area.monitoring:
		for body: Node3D in broken_proximity_area.get_overlapping_bodies():
			if body is Guest:
				(body as Guest).leave_broken_attraction_range(self)


func get_interaction_prompt() -> String:
	if data == null:
		return interaction_prompt
	match state:
		State.BROKEN:
			return "Repair " + data.display_name
		State.REPAIRING:
			return "Repairing " + data.display_name
		State.IN_USE:
			return data.display_name + " in use"
	return interaction_prompt


func _refresh_interaction_prompt(attraction_id: String = "", _price: float = 0.0) -> void:
	if data == null or (not attraction_id.is_empty() and attraction_id != data.attraction_id):
		return
	var price := Economy.get_attraction_price(data.attraction_id, data.play_price)
	match state:
		State.BROKEN:
			interaction_prompt = "Repair " + data.display_name
		State.REPAIRING:
			interaction_prompt = "Repairing " + data.display_name
		State.IN_USE:
			interaction_prompt = data.display_name + " in use"
		_:
			interaction_prompt = "Play %s ($%0.2f)" % [data.display_name, price]


func _create_broken_visuals() -> void:
	broken_overlay = StandardMaterial3D.new()
	broken_overlay.albedo_color = Color(0.7, 0.12, 0.08, 1.0)
	broken_overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	broken_indicator = Label3D.new()
	broken_indicator.name = "BrokenIndicator"
	broken_indicator.text = "OUT OF ORDER"
	broken_indicator.position.y = data.footprint_size.y * 0.5 + 0.4
	broken_indicator.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	broken_indicator.font_size = 40
	broken_indicator.outline_size = 8
	broken_indicator.outline_modulate = Color.BLACK
	broken_indicator.modulate = Color(1.0, 0.2, 0.15, 1.0)
	broken_indicator.visible = false
	add_child(broken_indicator)


func _create_broken_proximity_area() -> void:
	broken_proximity_area = Area3D.new()
	broken_proximity_area.name = "BrokenProximityArea"
	broken_proximity_area.collision_layer = 0
	broken_proximity_area.collision_mask = 1
	broken_proximity_area.monitoring = false
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = data.broken_proximity_radius
	shape.shape = sphere
	broken_proximity_area.add_child(shape)
	broken_proximity_area.body_entered.connect(_on_broken_proximity_body_entered)
	broken_proximity_area.body_exited.connect(_on_broken_proximity_body_exited)
	add_child(broken_proximity_area)


func _create_breakdown_timer() -> void:
	breakdown_timer = Timer.new()
	breakdown_timer.name = "BreakdownCheckTimer"
	breakdown_timer.wait_time = GameClock.REAL_SECONDS_PER_GAME_HOUR
	breakdown_timer.timeout.connect(_check_for_breakdown)
	add_child(breakdown_timer)
	breakdown_timer.start()


func _check_for_breakdown() -> void:
	if not GameClock.is_open or state != State.IDLE or data == null:
		return
	var failure_chance := (
		data.breakdown_chance_per_game_hour
		+ (1.0 - data.reliability) * RELIABILITY_BREAKDOWN_MULTIPLIER
	)
	if randf() < clampf(failure_chance, 0.0, 1.0):
		_break_down()


func _break_down() -> void:
	if state != State.IDLE:
		return
	state = State.BROKEN
	broken_indicator.text = "OUT OF ORDER"
	broken_indicator.visible = true
	_set_mesh_overlay(broken_overlay)
	broken_proximity_area.monitoring = true
	_refresh_interaction_prompt()
	broke_down.emit(instance_id)


func _finish_repair() -> void:
	if broken_proximity_area.monitoring:
		for body: Node3D in broken_proximity_area.get_overlapping_bodies():
			if body is Guest:
				(body as Guest).leave_broken_attraction_range(self)
		broken_proximity_area.monitoring = false
	state = State.IDLE
	broken_indicator.visible = false
	_set_mesh_overlay(null)
	_refresh_interaction_prompt()
	repaired.emit(instance_id)


func _set_mesh_overlay(material: Material) -> void:
	_apply_mesh_overlay(self, material)


func _apply_mesh_overlay(node: Node, material: Material) -> void:
	if node is MeshInstance3D:
		node.material_overlay = material
	for child: Node in node.get_children():
		_apply_mesh_overlay(child, material)


func _on_broken_proximity_body_entered(body: Node3D) -> void:
	if state == State.BROKEN and body is Guest:
		(body as Guest).enter_broken_attraction_range(self)


func _on_broken_proximity_body_exited(body: Node3D) -> void:
	if body is Guest:
		(body as Guest).leave_broken_attraction_range(self)


func get_queue_length() -> int:
	return guest_queue.size() + (1 if state == State.IN_USE else 0)


func enqueue_guest(guest: Guest) -> void:
	if guest != active_guest and not guest_queue.has(guest):
		guest_queue.append(guest)
		_refresh_queue_numbers()


func get_queue_position(guest: Guest) -> Vector3:
	var queue_index := guest_queue.find(guest)
	if queue_index < 0:
		queue_index = 0
	return global_position + global_transform.basis.z * (1.0 + float(queue_index) * 0.75)


func start_guest_play(guest: Guest) -> bool:
	if state != State.IDLE or guest_queue.is_empty() or guest_queue.front() != guest:
		return false
	guest_queue.pop_front()
	state = State.IN_USE
	active_guest = guest
	guest.set_queue_number(0)
	_refresh_queue_numbers()
	_refresh_interaction_prompt()
	guest_started.emit(instance_id)
	return true


func remove_guest_from_queue(guest: Guest) -> void:
	var queue_index := guest_queue.find(guest)
	if queue_index >= 0:
		guest_queue.remove_at(queue_index)
		guest.set_queue_number(0)
		_refresh_queue_numbers()


func _refresh_queue_numbers() -> void:
	for index: int in range(guest_queue.size()):
		var guest := guest_queue[index]
		if is_instance_valid(guest):
			guest.set_queue_number(index + 1)


func play_as_guest() -> float:
	var duration := data.duration_seconds if data else 8.0
	var price := (
		Economy.get_attraction_price(data.attraction_id, data.play_price)
		if data
		else 0.0
	)
	var guest: Guest = active_guest
	await get_tree().create_timer(duration).timeout
	if data:
		Economy.record_attraction_income(instance_id, data.display_name, price)
		if is_instance_valid(guest):
			guest.budget -= price
	state = State.IDLE
	active_guest = null
	_refresh_interaction_prompt()
	guest_finished.emit(instance_id)
	return data.fun_gain if data else 0.0


func interact() -> void:
	if data == null:
		super.interact()
		return
	if state == State.BROKEN:
		state = State.REPAIRING
		broken_indicator.text = "REPAIRING"
		_refresh_interaction_prompt()
		interacted.emit(self)
		await get_tree().create_timer(data.repair_duration_seconds).timeout
		_finish_repair()
		return
	if state == State.IDLE and guest_queue.is_empty():
		state = State.IN_USE
		_refresh_interaction_prompt()
		interacted.emit(self)
		var price := Economy.get_attraction_price(data.attraction_id, data.play_price)
		await get_tree().create_timer(data.duration_seconds).timeout
		Economy.record_attraction_income(instance_id, data.display_name, price)
		state = State.IDLE
		_refresh_interaction_prompt()

