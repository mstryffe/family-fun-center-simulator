class_name EconomySystem
extends Node

signal money_changed(amount: float)
signal transaction_recorded(description: String, amount: float)

@export var starting_money: float = 2500.0

var money: float = 2500.0
var income_today: float = 0.0
var expenses_today: float = 0.0


func _ready() -> void:
	money = starting_money


func add_income(amount: float, description: String) -> void:
	money += amount
	income_today += amount
	money_changed.emit(money)
	transaction_recorded.emit(description, amount)


func add_expense(amount: float, description: String) -> bool:
	if money < amount:
		return false
	money -= amount
	expenses_today += amount
	money_changed.emit(money)
	transaction_recorded.emit(description, -amount)
	return true


func begin_day() -> void:
	income_today = 0.0
	expenses_today = 0.0


func to_dict() -> Dictionary:
	return {
		"money": money,
		"income_today": income_today,
		"expenses_today": expenses_today,
	}


func from_dict(data: Dictionary) -> void:
	money = float(data.get("money", starting_money))
	income_today = float(data.get("income_today", 0.0))
	expenses_today = float(data.get("expenses_today", 0.0))
	money_changed.emit(money)
