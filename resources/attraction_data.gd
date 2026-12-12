class_name AttractionData
extends Resource

enum AttractionType { RIDE, SNACK_BAR, CASH_REGISTER }

## Data entry for a placable attraction.
@export var attraction_id: String = ""
@export var display_name: String = "Arcade Machine"
## Determines how guests use this attraction.
@export var attraction_type: AttractionType = AttractionType.RIDE
@export var purchase_price: float = 500.0
@export var play_price: float = 2.0
@export_range(0.0, 1.0, 0.01) var appeal: float = 0.75
@export_range(0.0, 100.0, 1.0) var fun_gain: float = 30.0
@export var capacity: int = 1
@export var duration_seconds: float = 8.0
@export var footprint_size: Vector3 = Vector3(1.2, 1.8, 0.7)
@export_range(0.0, 1.0, 0.01) var reliability: float = 1.0
@export_range(0.0, 1.0, 0.001) var breakdown_chance_per_game_hour: float = 0.01
@export_range(0.1, 60.0, 0.1) var repair_duration_seconds: float = 5.0
@export_range(0.5, 20.0, 0.5) var broken_proximity_radius: float = 4.0
@export var upkeep_per_day: float = 5.0
@export var scene: PackedScene
