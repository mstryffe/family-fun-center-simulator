extends CharacterBody3D

signal interaction_completed(target: Node)

@export var movement_speed: float = 5.0
@export_range(0.0005, 0.01, 0.0005) var mouse_sensitivity: float = 0.0025
@export_range(60.0, 89.0, 1.0) var look_limit_degrees: float = 85.0

@onready var head: Node3D = $Head
@onready var interaction_ray: RayCast3D = $Head/Camera3D/InteractionRay
@onready var interaction_prompt: Label = $HUD/InteractionPrompt
@onready var interaction_feedback: Label = $HUD/InteractionFeedback

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var current_interactable: Interactable
var ui_owns_mouse: bool = false
var ui_movement_locked: bool = false


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	interaction_ray.add_exception(self)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not ui_owns_mouse:
		Input.mouse_mode = (
			Input.MOUSE_MODE_VISIBLE
			if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
			else Input.MOUSE_MODE_CAPTURED
		)
	elif event is InputEventMouseButton and event.pressed and not ui_owns_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_apply_mouse_look(event.relative)

	if event.is_action_pressed("interact") and not event.is_echo():
		_interact_with_target()


func _apply_mouse_look(relative_motion: Vector2) -> void:
	rotate_y(-relative_motion.x * mouse_sensitivity)
	head.rotate_x(-relative_motion.y * mouse_sensitivity)
	head.rotation.x = clampf(
		head.rotation.x,
		deg_to_rad(-look_limit_degrees),
		deg_to_rad(look_limit_degrees)
	)


func _physics_process(delta: float) -> void:
	if ui_movement_locked:
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return

	if not is_on_floor():
		velocity.y -= gravity * delta

	var input_direction := Input.get_vector(
		"move_left",
		"move_right",
		"move_forward",
		"move_back"
	)
	var move_direction := (transform.basis * Vector3(input_direction.x, 0.0, input_direction.y)).normalized()
	velocity.x = move_direction.x * movement_speed
	velocity.z = move_direction.z * movement_speed

	move_and_slide()
	_update_interaction_target()


func _update_interaction_target() -> void:
	var target := _get_interactable_under_crosshair()
	if target == current_interactable:
		return

	current_interactable = target
	interaction_prompt.visible = current_interactable != null
	if current_interactable != null:
		interaction_prompt.text = "E - " + current_interactable.get_interaction_prompt()


func _get_interactable_under_crosshair() -> Interactable:
	if not interaction_ray.is_colliding():
		return null

	var collider := interaction_ray.get_collider()
	if collider is Interactable:
		return collider
	return null


func _interact_with_target() -> void:
	if current_interactable == null or not is_instance_valid(current_interactable):
		return

	current_interactable.interact()
	interaction_completed.emit(current_interactable)
	interaction_feedback.text = "Interacted with " + current_interactable.get_interaction_prompt()
	interaction_feedback.visible = true
