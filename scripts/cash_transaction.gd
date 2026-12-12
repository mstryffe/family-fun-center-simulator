class_name CashTransaction
extends RefCounted

## One cash sale at a register. Tracks the bills the customer handed over and the
## bills the player counts back as change. Money is stored in whole cents so float
## rounding never makes correct change look wrong.
## The register owns the transaction; UI only reads it and calls its methods.

## Emitted whenever the player adds or removes change bills.
signal change_given_changed
## Emitted once the player hands over the correct change.
signal completed
## Emitted if the sale is abandoned (player cancels or customer leaves).
signal cancelled

## Bill values in dollars, smallest first. Customers pay with these and the player
## makes change with these.
const BILL_DENOMINATIONS: Array[int] = [1, 5, 10, 20]
const CENTS_PER_DOLLAR: int = 100
## Round amounts customers like to pay with when they hand over extra money.
const ROUND_PAYMENT_STEPS: Array[int] = [5, 10, 20]

## Price of the purchase in cents.
var total_cents: int = 0
## Bills the customer paid with, in dollars, largest first.
var tendered_bills: Array[int] = []
## Bills the player has counted back so far, in dollars, in the order given.
var change_bills: Array[int] = []
## Short description of what is being bought.
var summary: String = ""
var is_finished: bool = false


func _init(total: float = 0.0, customer_budget: float = 0.0, item_summary: String = "") -> void:
	total_cents = maxi(roundi(total * CENTS_PER_DOLLAR), 0)
	summary = item_summary
	tendered_bills = choose_tendered_bills(total_cents, customer_budget)


## Pick a believable set of bills for a customer to pay [param cents] with.
## Customers either pay the smallest whole-dollar amount or round up to $5/$10/$20,
## but never hand over more than they can afford.
static func choose_tendered_bills(cents: int, budget: float) -> Array[int]:
	var minimum_dollars := ceili(float(cents) / CENTS_PER_DOLLAR)
	var options: Array[int] = [minimum_dollars]
	for step: int in ROUND_PAYMENT_STEPS:
		var rounded := ceili(float(cents) / (step * CENTS_PER_DOLLAR)) * step
		if rounded > minimum_dollars and rounded <= budget and not options.has(rounded):
			options.append(rounded)
	return make_bills(options.pick_random())


## Split a whole-dollar amount into the fewest bills, largest first.
static func make_bills(dollars: int) -> Array[int]:
	var bills: Array[int] = []
	var remaining := maxi(dollars, 0)
	for index: int in range(BILL_DENOMINATIONS.size() - 1, -1, -1):
		var bill := BILL_DENOMINATIONS[index]
		while remaining >= bill:
			bills.append(bill)
			remaining -= bill
	return bills


## Format cents as a dollar string such as "$14.75".
static func format_cents(cents: int) -> String:
	return "$%0.2f" % (float(cents) / CENTS_PER_DOLLAR)


static func sum_bills(bills: Array[int]) -> int:
	var total := 0
	for bill: int in bills:
		total += bill
	return total


func get_tendered_cents() -> int:
	return sum_bills(tendered_bills) * CENTS_PER_DOLLAR


## Total change owed to the customer, in cents.
func get_change_due_cents() -> int:
	return maxi(get_tendered_cents() - total_cents, 0)


## Whole-dollar part of the change, which the player must count out in bills.
@warning_ignore("integer_division")
func get_bill_change_due() -> int:
	return get_change_due_cents() / CENTS_PER_DOLLAR


## Leftover cents the register drops as coins automatically (bills cannot make them).
func get_coin_change_cents() -> int:
	return get_change_due_cents() % CENTS_PER_DOLLAR


func get_change_given() -> int:
	return sum_bills(change_bills)


## Dollars still owed in bills. Negative when the player has given too much.
func get_change_remaining() -> int:
	return get_bill_change_due() - get_change_given()


func is_change_correct() -> bool:
	return get_change_remaining() == 0


## Add a bill to the change. Returns false for unknown bills or finished sales.
func add_change_bill(bill: int) -> bool:
	if is_finished or not BILL_DENOMINATIONS.has(bill):
		return false
	change_bills.append(bill)
	change_given_changed.emit()
	return true


func remove_last_change_bill() -> void:
	if is_finished or change_bills.is_empty():
		return
	change_bills.pop_back()
	change_given_changed.emit()


func clear_change() -> void:
	if is_finished or change_bills.is_empty():
		return
	change_bills.clear()
	change_given_changed.emit()


## Hand the change to the customer. Only succeeds when the change is exact.
func complete() -> bool:
	if is_finished or not is_change_correct():
		return false
	is_finished = true
	completed.emit()
	return true


func cancel() -> void:
	if is_finished:
		return
	is_finished = true
	cancelled.emit()
