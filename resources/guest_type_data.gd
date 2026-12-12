class_name GuestTypeData
extends Resource

## Data for guest budget, needs, and attraction preferences.
@export var guest_type_id: String = "family"
@export var min_budget: float = 8.0
@export var max_budget: float = 24.0
@export var min_visit_seconds: float = 60.0
@export var max_visit_seconds: float = 90.0
@export_range(0.1, 10.0, 0.1) var walk_speed: float = 1.8
@export_range(0.0, 100.0, 1.0) var starting_fun: float = 55.0
@export_range(0.0, 100.0, 1.0) var starting_hunger: float = 10.0
@export_range(0.0, 100.0, 1.0) var starting_patience: float = 100.0
@export var fun_decay_per_second: float = 0.15
@export var hunger_growth_per_second: float = 0.25
@export var patience_decay_per_second: float = 0.1
@export var queue_patience_decay_per_second: float = 0.5
@export var broken_attraction_patience_penalty_per_second: float = 2.0
@export var broken_attraction_satisfaction_penalty_per_second: float = 0.0025
@export_range(0.0, 1.0, 0.01) var appeal_weight: float = 0.35
@export_range(0.0, 1.0, 0.01) var price_weight: float = 0.25
@export_range(0.0, 1.0, 0.01) var queue_weight: float = 0.2
@export_range(0.0, 1.0, 0.01) var distance_weight: float = 0.2
@export_range(0.0, 1.0, 0.01) var fun_satisfaction_weight: float = 0.55
@export_range(0.0, 1.0, 0.01) var hunger_satisfaction_weight: float = 0.25
@export_range(0.0, 1.0, 0.01) var patience_satisfaction_weight: float = 0.2
@export var preferred_attraction_ids: Array[String] = []
@export_range(0.0, 1.0, 0.01) var reputation_impact: float = 0.08
