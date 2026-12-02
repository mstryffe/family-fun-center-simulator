class_name PlacedAttraction
extends Resource

## Serializable record for an attraction placed in the world.
@export var instance_id: String = ""
@export var attraction_id: String = ""
@export var transform: Transform3D = Transform3D.IDENTITY
@export var in_use: bool = false
@export var broken: bool = false


func to_dict() -> Dictionary:
	return {
		"instance_id": instance_id,
		"attraction_id": attraction_id,
		"position": [transform.origin.x, transform.origin.y, transform.origin.z],
		"rotation_y": transform.basis.get_euler().y,
		"in_use": in_use,
		"broken": broken,
	}


static func from_dict(data: Dictionary) -> PlacedAttraction:
	var record := PlacedAttraction.new()
	record.instance_id = str(data.get("instance_id", ""))
	record.attraction_id = str(data.get("attraction_id", ""))
	var position_data: Array = data.get("position", [0.0, 0.0, 0.0])
	var position := Vector3(
		float(position_data[0]),
		float(position_data[1]),
		float(position_data[2])
	)
	var rotation_y := float(data.get("rotation_y", 0.0))
	record.transform = Transform3D(Basis(Vector3.UP, rotation_y), position)
	record.in_use = bool(data.get("in_use", false))
	record.broken = bool(data.get("broken", false))
	return record
