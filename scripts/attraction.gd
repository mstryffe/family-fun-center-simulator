class_name Attraction
extends Interactable

signal guest_started(instance_id: String)
signal guest_finished(instance_id: String)

@export var data: AttractionData
@export var is_placement_preview: bool = false

enum State { IDLE, IN_USE, BROKEN }

var state: State = State.IDLE
var instance_id: String = ""


func _ready() -> void:
	super._ready()
	if not is_placement_preview:
		add_to_group("attraction")
	if instance_id.is_empty():
		instance_id = "%s_%d" % [data.attraction_id if data else "attraction", get_instance_id()]
	if data:
		interaction_prompt = "Play " + data.display_name


func try_reserve() -> bool:
	if state != State.IDLE:
		return false
	state = State.IN_USE
	guest_started.emit(instance_id)
	return true


func cancel_reservation() -> void:
	if state == State.IN_USE:
		state = State.IDLE


func play_as_guest() -> void:
	var duration := data.duration_seconds if data else 8.0
	await get_tree().create_timer(duration).timeout
	if data:
		Economy.add_income(data.play_price, "Arcade play")
	Reputation.add_satisfaction(0.03)
	state = State.IDLE
	guest_finished.emit(instance_id)


func interact() -> void:
	if data == null:
		super.interact()
		return
	if state == State.IDLE:
		state = State.IN_USE
		interacted.emit(self)
		await get_tree().create_timer(data.duration_seconds).timeout
		Economy.add_income(data.play_price, data.display_name + " play")
		state = State.IDLE

