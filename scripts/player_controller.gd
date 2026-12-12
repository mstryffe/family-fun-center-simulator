class_name PlayerController
extends CharacterBody3D

signal interaction_completed(target: Node)

@export var movement_speed: float = 5.0
@export_range(0.0005, 0.01, 0.0005) var mouse_sensitivity: float = 0.0025
@export_range(60.0, 89.0, 1.0) var look_limit_degrees: float = 85.0

const TRASH_SCENE: PackedScene = preload("res://scenes/world/trash.tscn")

@onready var head: Node3D = $Head
@onready var interaction_ray: RayCast3D = $Head/Camera3D/InteractionRay
@onready var interaction_prompt: Label = $HUD/InteractionPrompt
@onready var interaction_feedback: Label = $HUD/InteractionFeedback

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var current_interactable: Interactable
var ui_owns_mouse: bool = false
var ui_movement_locked: bool = false
var repair_movement_locked: bool = false
var carried_trash: bool = false
var carried_trash_visual: MeshInstance3D
var carried_item_box: ItemBox
var stocking_item_box: bool = false
var cash_change_panel: CashChangePanel


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	interaction_ray.add_exception(self)
	add_to_group("player")
	_create_carried_trash_visual()
	_refresh_carry_status()


func _create_carried_trash_visual() -> void:
	carried_trash_visual = MeshInstance3D.new()
	carried_trash_visual.name = "CarriedTrashVisual"
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.12
	cylinder.bottom_radius = 0.12
	cylinder.height = 0.08
	carried_trash_visual.mesh = cylinder
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.65, 0.5, 0.25, 1.0)
	carried_trash_visual.material_override = material
	carried_trash_visual.position = Vector3(0.35, -0.3, -0.8)
	carried_trash_visual.rotation_degrees = Vector3(25.0, 0.0, 20.0)
	carried_trash_visual.visible = false
	$Head/Camera3D.add_child(carried_trash_visual)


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

	if event.is_action_pressed("interact") and not event.is_echo() and not is_making_change():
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
	if ui_movement_locked or repair_movement_locked:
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

	if carried_trash and not current_interactable is TrashCan:
		_drop_carried_trash()
		return

	var target := current_interactable
	var item_shelf := _find_item_shelf(target)
	if carried_item_box != null and item_shelf != null:
		await _stock_carried_item_box(item_shelf)
		interaction_completed.emit(target)
		return
	var attraction := target as Attraction
	var is_repairing := attraction != null and attraction.state == Attraction.State.BROKEN
	if is_repairing:
		repair_movement_locked = true

	target.interact()
	interaction_completed.emit(target)
	if not target is ItemBox and not target is CashRegister:
		show_interaction_feedback("Interacted with " + target.get_interaction_prompt())

	if is_repairing:
		await attraction.repaired
		repair_movement_locked = false


func _find_item_shelf(node: Node) -> ItemShelf:
	if node is ItemShelf:
		return node as ItemShelf
	for child: Node in node.get_children():
		var item_shelf := _find_item_shelf(child)
		if item_shelf != null:
			return item_shelf
	return null


func pick_up_item_box(box: ItemBox) -> bool:
	if carried_item_box != null or carried_trash or not is_instance_valid(box):
		return false
	var camera := get_node_or_null("Head/Camera3D") as Camera3D
	if camera == null:
		push_error("Player requires a Camera3D to carry an item box")
		return false
	carried_item_box = box
	box.reparent(camera, true)
	box.position = Vector3(0.42, -0.38, -0.82)
	box.rotation_degrees = Vector3(18.0, 0.0, 12.0)
	box.set_held(true)
	show_interaction_feedback("Picked up box of " + box.data.display_name)
	return true


func clear_carried_item_box() -> void:
	if is_instance_valid(carried_item_box):
		carried_item_box.set_held(false)
		carried_item_box.queue_free()
	carried_item_box = null


func _stock_carried_item_box(item_shelf: ItemShelf) -> void:
	if stocking_item_box or not is_instance_valid(carried_item_box):
		return
	stocking_item_box = true
	var box := carried_item_box
	var stocked_count := await item_shelf.stock_from_box(box)
	if not is_instance_valid(box) or not is_instance_valid(item_shelf):
		stocking_item_box = false
		return
	if stocked_count <= 0:
		show_interaction_feedback("The shelf is full or does not accept this item type.")
	elif box.get_item_count() == 0:
		carried_item_box = null
		box.queue_free()
		show_interaction_feedback("Stocked %d %s items." % [stocked_count, box.data.display_name])
	else:
		show_interaction_feedback("Stocked %d %s items." % [stocked_count, box.data.display_name])
	stocking_item_box = false


## Open the register drawer so the player can click bills to make change.
func open_cash_payment(transaction: CashTransaction) -> void:
	if cash_change_panel == null:
		cash_change_panel = CashChangePanel.new()
		cash_change_panel.closed.connect(_on_cash_change_panel_closed)
		$HUD.add_child(cash_change_panel)
	cash_change_panel.open(transaction)
	ui_owns_mouse = true
	ui_movement_locked = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Whether the register drawer is open.
func is_making_change() -> bool:
	return cash_change_panel != null and cash_change_panel.visible


func _on_cash_change_panel_closed() -> void:
	ui_owns_mouse = false
	ui_movement_locked = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func show_interaction_feedback(message: String) -> void:
	interaction_feedback.text = message
	interaction_feedback.visible = true


func _drop_carried_trash() -> void:
	if not carried_trash:
		return

	var trash := TRASH_SCENE.instantiate() as Trash
	get_parent().add_child(trash)
	trash.global_position = global_position - global_basis.z * 0.75
	trash.global_position.y = 0.05
	carried_trash = false
	_refresh_carry_status()
	interaction_feedback.text = "Dropped trash"
	interaction_feedback.visible = true


func pick_up_trash() -> bool:
	if carried_trash or carried_item_box != null:
		return false
	carried_trash = true
	_refresh_carry_status()
	interaction_feedback.text = "Picked up trash"
	interaction_feedback.visible = true
	return true


func try_dispose_trash() -> bool:
	if not carried_trash:
		return false
	carried_trash = false
	_refresh_carry_status()
	interaction_feedback.text = "Trash disposed"
	interaction_feedback.visible = true
	return true


func _refresh_carry_status() -> void:
	if carried_trash_visual:
		carried_trash_visual.visible = carried_trash
