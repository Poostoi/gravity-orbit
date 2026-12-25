@tool
class_name PlanetDef
extends Resource

@export_group("Visual")
@export var texture: Texture2D:
	set(value):
		texture = value
		changed.emit()

@export var visual_diameter: float = 384.0:
	set(value):
		visual_diameter = value
		changed.emit()

@export_group("Physics")
@export var radius: float = 192.0:
	set(value):
		radius = value
		changed.emit()

@export var field_radius: float = 427.0:
	set(value):
		field_radius = value
		changed.emit()

@export var gravity_strength: float = 1200.0:
	set(value):
		gravity_strength = value
		changed.emit()

@export var angular_speed: float = 0.5:
	set(value):
		angular_speed = value
		changed.emit()

@export var reversal_rate: float = 0.0:
	set(value):
		reversal_rate = value
		changed.emit()

@export var reversal_phase: float = 0.0:
	set(value):
		reversal_phase = value
		changed.emit()

@export_group("Archetype")
@export var crumble_time: float = 0.0:
	set(value):
		crumble_time = value
		changed.emit()

@export var respawn_time: float = 3.0:
	set(value):
		respawn_time = value
		changed.emit()

@export var is_repulsor: bool = false:
	set(value):
		is_repulsor = value
		changed.emit()
