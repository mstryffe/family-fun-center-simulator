class_name CashRegister
extends Attraction

## A checkout counter. Guests queue here with purchases and the player rings them up.
## Purchases are described by the guest (see Guest.get_checkout_total), so new
## purchase kinds such as tokens or attraction access can be added on the guest side.

signal checkout_completed(guest: Guest, total: float)
## Emitted when a customer hands over cash and the player must make change.
signal cash_payment_started(transaction: CashTransaction)

## Sale waiting for the player to count back change, or null.
var active_transaction: CashTransaction
## Customer paying for active_transaction.
var paying_guest: Guest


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
	if active_transaction != null:
		return "Register - making change"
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
	if active_transaction != null:
		_show_player_feedback("Finish making change first.")
		return
	var guest := get_customer_ready_for_checkout()
	if guest == null:
		_show_player_feedback("No customer is ready to check out.")
		return
	if guest.get_checkout_total() > guest.budget:
		_show_player_feedback("Customer could not afford %s." % guest.get_checkout_summary())
		guest.cancel_checkout()
		return
	begin_cash_payment(guest)


## Have the guest pay in bills. The guest is charged once the player gives correct change.
func begin_cash_payment(guest: Guest) -> CashTransaction:
	var transaction := CashTransaction.new(
		guest.get_checkout_total(),
		guest.budget,
		guest.get_checkout_summary()
	)
	active_transaction = transaction
	paying_guest = guest
	transaction.completed.connect(_on_transaction_completed.bind(transaction))
	transaction.cancelled.connect(_on_transaction_cancelled.bind(transaction))
	var player := get_tree().get_first_node_in_group("player")
	if player and player.has_method("open_cash_payment"):
		player.open_cash_payment(transaction)
	cash_payment_started.emit(transaction)
	return transaction


func _on_transaction_completed(transaction: CashTransaction) -> void:
	if transaction != active_transaction:
		return
	var guest := paying_guest
	_clear_active_transaction()
	if not is_instance_valid(guest) or not guest.is_ready_for_checkout(self):
		_show_player_feedback("The customer left before paying.")
		return
	var summary := guest.get_checkout_summary()
	if checkout_guest(guest):
		_show_player_feedback("Sold %s for %s. Gave %s change." % [
			summary,
			CashTransaction.format_cents(transaction.total_cents),
			CashTransaction.format_cents(transaction.get_change_due_cents()),
		])
	else:
		_show_player_feedback("Customer could not afford %s." % summary)


func _on_transaction_cancelled(transaction: CashTransaction) -> void:
	if transaction != active_transaction:
		return
	_clear_active_transaction()
	_show_player_feedback("Checkout cancelled.")


func _clear_active_transaction() -> void:
	active_transaction = null
	paying_guest = null


## If the paying customer gives up and leaves the line, abandon their sale.
func remove_guest_from_queue(guest: Guest) -> void:
	super.remove_guest_from_queue(guest)
	if active_transaction != null and guest == paying_guest:
		var transaction := active_transaction
		_clear_active_transaction()
		transaction.cancel()
		_show_player_feedback("The customer got tired of waiting and left.")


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
