class_name ReputationSystem
extends Node

signal rating_changed(rating: float)

var rating: float = 3.0


func add_satisfaction(amount: float) -> void:
	rating = clampf(rating + amount, 1.0, 5.0)
	rating_changed.emit(rating)


func to_dict() -> Dictionary:
	return {"rating": rating}


func from_dict(data: Dictionary) -> void:
	rating = clampf(float(data.get("rating", 3.0)), 1.0, 5.0)
	rating_changed.emit(rating)
