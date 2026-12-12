class_name EconomySystem
extends Node

signal money_changed(amount: float)
signal transaction_recorded(description: String, amount: float)
signal attraction_price_changed(attraction_id: String, price: float)

@export var starting_money: float = 2500.0

var money: float = 2500.0
var income_today: float = 0.0
var expenses_today: float = 0.0
var attraction_prices: Dictionary = {}
var attraction_income_today: Dictionary = {}


func _ready() -> void:
	money = starting_money


func add_income(amount: float, description: String) -> void:
	money += amount
	income_today += amount
	money_changed.emit(money)
	transaction_recorded.emit(description, amount)


func grant_money(amount: float, description: String) -> bool:
	if not is_finite(amount) or amount <= 0.0:
		push_error("Money grants require a positive finite amount")
		return false
	money += amount
	money_changed.emit(money)
	transaction_recorded.emit(description, amount)
	return true


func add_expense(amount: float, description: String) -> bool:
	if money < amount:
		return false
	money -= amount
	expenses_today += amount
	money_changed.emit(money)
	transaction_recorded.emit(description, -amount)
	return true


func register_attraction_type(data: AttractionData) -> void:
	if data == null or data.attraction_id.is_empty():
		push_error("Cannot register an attraction without a valid ID")
		return
	if not attraction_prices.has(data.attraction_id):
		attraction_prices[data.attraction_id] = data.play_price
		attraction_price_changed.emit(data.attraction_id, data.play_price)


func get_attraction_price(attraction_id: String, default_price: float = 0.0) -> float:
	return float(attraction_prices.get(attraction_id, default_price))


func set_attraction_price(attraction_id: String, price: float) -> bool:
	if attraction_id.is_empty() or not is_finite(price) or price < 0.0:
		push_error("Attraction prices require a valid ID and a non-negative finite value")
		return false
	if attraction_prices.has(attraction_id) and get_attraction_price(attraction_id) == price:
		return true
	attraction_prices[attraction_id] = price
	attraction_price_changed.emit(attraction_id, price)
	return true


func register_attraction_instance(instance_id: String, display_name: String) -> void:
	if instance_id.is_empty() or display_name.is_empty():
		push_error("Attraction earnings require an instance ID and display name")
		return
	if not attraction_income_today.has(instance_id):
		attraction_income_today[instance_id] = {
			"display_name": display_name,
			"amount": 0.0,
		}


func record_attraction_income(
	instance_id: String,
	display_name: String,
	amount: float,
	description: String = ""
) -> void:
	register_attraction_instance(instance_id, display_name)
	add_income(amount, description if not description.is_empty() else display_name + " play")
	var earnings: Dictionary = attraction_income_today[instance_id]
	earnings["amount"] = float(earnings.get("amount", 0.0)) + amount
	attraction_income_today[instance_id] = earnings


func begin_day() -> void:
	income_today = 0.0
	expenses_today = 0.0
	attraction_income_today.clear()


func to_dict() -> Dictionary:
	return {
		"money": money,
		"income_today": income_today,
		"expenses_today": expenses_today,
		"attraction_prices": attraction_prices.duplicate(true),
		"attraction_income_today": attraction_income_today.duplicate(true),
	}


func from_dict(data: Dictionary) -> void:
	money = float(data.get("money", starting_money))
	income_today = float(data.get("income_today", 0.0))
	expenses_today = float(data.get("expenses_today", 0.0))
	var saved_prices: Variant = data.get("attraction_prices", {})
	if saved_prices is Dictionary:
		for attraction_id: Variant in saved_prices:
			var price := float(saved_prices[attraction_id])
			if is_finite(price) and price >= 0.0:
				attraction_prices[str(attraction_id)] = price
				attraction_price_changed.emit(str(attraction_id), price)
	var saved_attraction_income: Variant = data.get("attraction_income_today", {})
	if saved_attraction_income is Dictionary:
		attraction_income_today = saved_attraction_income.duplicate(true)
	money_changed.emit(money)
