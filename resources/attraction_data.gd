class_name AttractionData
extends Resource

## Data entry for a placable attraction.
@export var attraction_id: String = ""
@export var display_name: String = "Arcade Machine"
@export var purchase_price: float = 500.0
@export var play_price: float = 2.0
@export var capacity: int = 1
@export var duration_seconds: float = 8.0
@export var footprint_size: Vector3 = Vector3(1.2, 1.8, 0.7)
@export var reliability: float = 1.0
@export var upkeep_per_day: float = 5.0
@export var scene: PackedScene
