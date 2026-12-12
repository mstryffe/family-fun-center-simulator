class_name CashRegister
extends Attraction

## A checkout counter. Guests queue here with purchases and the player rings them up.
## Purchases are described by the guest (see Guest.get_checkout_total), so new
## purchase kinds such as tokens or attraction access can be added on the guest side.

signal checkout_completed(guest: Guest, total: float)


func _ready() -> void:
	super._ready()
	if is_placement_preview or data == null:
		return
	add_to_group("cash_register")
	Economy.register_attraction_instance(instance_id, data.display_name)


## Return the guest at the front of the line once they are standing at the counter.
func get_customer_ready_for_checkout() -> Guest:
	if guest_queue.is_empty():
		return null
	var guest: Guest = guest_queue.front()
	if not is_instance_valid(guest) or not guest.is_ready_for_checkout(self):
		return null
	return guest


func get_interaction_prompt() -> String:
	var guest := get_customer_ready_for_checkout()
	if guest != null:
		return "Ring up %s ($%0.2f)" % [guest.get_checkout_summary(), guest.get_checkout_total()]
	if not guest_queue.is_empty():
		return "Register - customer approaching"
	return "Register - no customers"


## Guests never use a register on their own; the player rings them up.
func start_guest_play(_guest: Guest) -> bool:
	return false


func interact() -> void:
	var guest := get_customer_ready_for_checkout()
	if guest == null:
		_show_player_feedback("No customer is ready to check out.")
		return
	var summary := guest.get_checkout_summary()
	var total := guest.get_checkout_total()
	if checkout_guest(guest):
		_show_player_feedback("Sold %s for $%0.2f" % [summary, total])
	else:
		_show_player_feedback("Customer could not afford %s." % summary)


## Charge the guest for their purchases. Returns false if they cannot pay.
func checkout_guest(guest: Guest) -> bool:
	var total := guest.get_checkout_total()
	var summary := guest.get_checkout_summary()
	if total > guest.budget:
		guest.cancel_checkout()
		return false
	remove_guest_from_queue(guest)
	guest.budget -= total
	if total > 0.0:
		Economy.record_attraction_income(
			instance_id,
			data.display_name,
			total,
			"%s - %s" % [data.display_name, summary]
		)
	guest.complete_checkout()
	interacted.emit(self)
	checkout_completed.emit(guest, total)
	return true


func _show_player_feedback(message: String) -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player and player.has_method("show_interaction_feedback"):
		player.show_interaction_feedback(message)
