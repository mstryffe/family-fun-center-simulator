class_name Guest
extends CharacterBody3D

signal guest_completed

const WALK_SPEED: float = 1.8
const MIN_VISIT_SECONDS: float = 60.0
const MAX_VISIT_SECONDS: float = 90.0
const ROOM_WANDER_LIMIT: float = 9.5
const EXIT_POSITION: Vector3 = Vector3(0.0, 0.0, 12.5)
const ACTIVITY_CHANCE_AFTER_PLAY: float = 0.6

enum State { ARRIVING, CHOOSE_ACTIVITY, WALKING, PLAYING, WANDERING, LEAVING }

var state: State = State.ARRIVING
var target_attraction: Attraction
var destination: Vector3
var visit_time_remaining: float = 0.0
var wander_wait_remaining: float = 0.0
var walking_to_attraction: bool = false
var has_played: bool = false


func _ready() -> void:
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

	visit_time_remaining = randf_range(MIN_VISIT_SECONDS, MAX_VISIT_SECONDS)
	await get_tree().create_timer(0.5).timeout
	state = State.CHOOSE_ACTIVITY


func _physics_process(delta: float) -> void:
	if state != State.ARRIVING and state != State.LEAVING and state != State.PLAYING:
		visit_time_remaining -= delta
		if visit_time_remaining <= 0.0:
			_begin_leaving()

	match state:
		State.CHOOSE_ACTIVITY:
			_choose_activity_or_wander()
		State.WALKING:
			_walk_to_destination()
		State.WANDERING:
			_wait_and_choose_next_activity(delta)
		State.LEAVING:
			_walk_to_exit()


func _choose_activity_or_wander() -> void:
	var should_try_activity: bool = not has_played or randf() < ACTIVITY_CHANCE_AFTER_PLAY
	if should_try_activity:
		for node: Node in get_tree().get_nodes_in_group("attraction"):
			if not node is Attraction:
				continue
			var attraction := node as Attraction
			if not attraction.try_reserve():
				continue
			target_attraction = attraction
			destination = attraction.global_position + attraction.global_transform.basis.z * 1.0
			walking_to_attraction = true
			state = State.WALKING
			return
	_start_wandering()


func _walk_to_destination() -> void:
	var direction := destination - global_position
	direction.y = 0.0
	if direction.length() <= 0.45:
		velocity = Vector3.ZERO
		if walking_to_attraction:
			_use_attraction()
		else:
			state = State.WANDERING
			wander_wait_remaining = randf_range(1.0, 3.0)
		return
	_move_in_direction(direction)


func _use_attraction() -> void:
	if not is_instance_valid(target_attraction):
		target_attraction = null
		_start_wandering()
		return
	state = State.PLAYING
	walking_to_attraction = false
	has_played = true
	await target_attraction.play_as_guest()
	target_attraction = null
	if visit_time_remaining <= 0.0:
		_begin_leaving()
	else:
		_start_wandering()


func _start_wandering() -> void:
	destination = Vector3(
		randf_range(-ROOM_WANDER_LIMIT, ROOM_WANDER_LIMIT),
		global_position.y,
		randf_range(-ROOM_WANDER_LIMIT, ROOM_WANDER_LIMIT)
	)
	walking_to_attraction = false
	state = State.WALKING


func _wait_and_choose_next_activity(delta: float) -> void:
	wander_wait_remaining -= delta
	if wander_wait_remaining <= 0.0:
		state = State.CHOOSE_ACTIVITY


func _begin_leaving() -> void:
	if state == State.WALKING and walking_to_attraction and is_instance_valid(target_attraction):
		target_attraction.cancel_reservation()
	target_attraction = null
	walking_to_attraction = false
	state = State.LEAVING


func _walk_to_exit() -> void:
	var direction := EXIT_POSITION - global_position
	direction.y = 0.0
	if direction.length() <= 0.5:
		guest_completed.emit()
		queue_free()
		return
	_move_in_direction(direction)


func _move_in_direction(direction: Vector3) -> void:
	var flat_direction := direction.normalized()
	velocity = flat_direction * WALK_SPEED
	rotation.y = atan2(flat_direction.x, flat_direction.z)
	move_and_slide()
