@tool
class_name Planet
extends Node2D

@export var definition: PlanetDef:
	set(value):
		if definition != null and definition.changed.is_connected(_apply_definition):
			definition.changed.disconnect(_apply_definition)

		definition = value

		if definition != null:
			definition.changed.connect(_apply_definition)

		if is_node_ready():
			_apply_definition()

@onready var sprite: Sprite2D = $Sprite2D
@onready var surface_body: StaticBody2D = $Surface
@onready var surface_shape: CollisionShape2D = $Surface/CollisionShape2D
@onready var field_shape: CollisionShape2D = $GravityField/CollisionShape2D
@onready var gravity_field: Area2D = $GravityField

static var _visible_radius_cache: Dictionary = {}

var radius: float
var angular_speed: float
var gravity_strength: float
var rotation_time := 0.0
var last_rotation_delta := 0.0


static func get_sprite_scale_for(planet_def: PlanetDef) -> float:
	if planet_def == null or planet_def.texture == null:
		return 1.0

	var texture := planet_def.texture
	var cache_key := texture.resource_path
	if cache_key.is_empty():
		cache_key = str(texture.get_instance_id())

	var min_visible_radius_px: float
	if _visible_radius_cache.has(cache_key):
		min_visible_radius_px = _visible_radius_cache[cache_key]
	else:
		min_visible_radius_px = _measure_min_visible_radius(texture)
		_visible_radius_cache[cache_key] = min_visible_radius_px

	if min_visible_radius_px > 0.0:
		return planet_def.radius / min_visible_radius_px

	var texture_size := texture.get_size()
	var source_diameter := maxf(texture_size.x, texture_size.y)
	if source_diameter > 0.0:
		return planet_def.visual_diameter / source_diameter
	return 1.0


static func _measure_min_visible_radius(texture: Texture2D) -> float:
	var image := texture.get_image()
	if image == null or image.is_empty():
		return 0.0

	var width := image.get_width()
	var height := image.get_height()
	var center := Vector2(width, height) * 0.5
	var max_distance := int(ceil(center.length()))
	var min_visible_radius := INF

	for degree in 360:
		var direction := Vector2.RIGHT.rotated(deg_to_rad(degree))
		for distance in range(max_distance, -1, -1):
			var pixel := Vector2i(center + direction * distance)
			if pixel.x < 0 or pixel.y < 0 or pixel.x >= width or pixel.y >= height:
				continue
			if image.get_pixelv(pixel).a >= 0.5:
				min_visible_radius = minf(min_visible_radius, float(distance))
				break

	return 0.0 if is_inf(min_visible_radius) else min_visible_radius

func _ready() -> void:
	if definition != null and not definition.changed.is_connected(_apply_definition):
		definition.changed.connect(_apply_definition)

	_apply_definition()

	if Engine.is_editor_hint():
		return

	gravity_field.body_entered.connect(_on_gravity_field_body_entered)
	gravity_field.body_exited.connect(_on_gravity_field_body_exited)

func _apply_definition() -> void:
	if definition == null or not is_node_ready():
		return

	radius = definition.radius
	angular_speed = _speed_at(rotation_time)
	gravity_strength = definition.gravity_strength
	queue_redraw()

	sprite.texture = definition.texture

	if definition.texture != null:
		sprite.scale = Vector2.ONE * get_sprite_scale_for(definition)

	(surface_shape.shape as CircleShape2D).radius = definition.radius
	(field_shape.shape as CircleShape2D).radius = definition.field_radius

func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return

	var next_time := rotation_time + delta
	last_rotation_delta = get_rotation_delta(delta)
	rotation += last_rotation_delta
	rotation_time = next_time
	angular_speed = _speed_at(rotation_time)
	if definition.reversal_rate > 0.0:
		queue_redraw()


func _speed_at(time: float) -> float:
	if definition.reversal_rate <= 0.0:
		return definition.angular_speed
	return definition.angular_speed * (0.25 + 0.75 * cos(time * definition.reversal_rate + definition.reversal_phase))


func get_rotation_delta(duration: float) -> float:
	if definition.reversal_rate <= 0.0:
		return definition.angular_speed * duration
	var rate := definition.reversal_rate
	var phase := rotation_time * rate + definition.reversal_phase
	return definition.angular_speed * (
		0.25 * duration + 0.75 * (sin(phase + duration * rate) - sin(phase)) / rate
	)


func is_reversal_warning() -> bool:
	if definition == null or definition.reversal_rate <= 0.0:
		return false
	var speed := _speed_at(rotation_time)
	var future_speed := _speed_at(rotation_time + 0.45)
	return speed * future_speed <= 0.0 or absf(speed) < absf(definition.angular_speed) * 0.12


func _draw() -> void:
	if definition == null or definition.reversal_rate <= 0.0:
		return
	var speed := _speed_at(rotation_time)
	var warning := is_reversal_warning()
	var color := Color("#ffc857") if warning else Color("#78dce8")
	var ring_radius := definition.radius + 15.0
	draw_arc(Vector2.ZERO, ring_radius, -2.25, -0.9, 32, color, 4.0, true)
	var direction := 1.0 if speed >= 0.0 else -1.0
	var tip := Vector2.UP * ring_radius + Vector2.RIGHT * direction * 14.0
	draw_colored_polygon(PackedVector2Array([
		tip + Vector2.RIGHT * direction * 8.0,
		tip + Vector2.LEFT * direction * 5.0 + Vector2.UP * 8.0,
		tip + Vector2.LEFT * direction * 5.0 + Vector2.DOWN * 8.0,
	]), color)
	
# Линейная тангенциальная скорость поверхности в заданной точке (v = ω × r)
func get_surface_velocity_at(point: Vector2) -> Vector2:
	var r_vec := point - global_position
	return Vector2(-r_vec.y, r_vec.x) * angular_speed
	
# Когда герой влетает в зону притяжения
func _on_gravity_field_body_entered(body: Node2D) -> void:
	if body.has_method("register_gravity_field"):
		body.register_gravity_field(self)

# Когда герой вылетает из зоны притяжения
func _on_gravity_field_body_exited(body: Node2D) -> void:
	if body.has_method("unregister_gravity_field"):
		body.unregister_gravity_field(self)

func get_gravity_at(point: Vector2) -> Vector2:
	var field_radius := (field_shape.shape as CircleShape2D).radius
	var offset := global_position - point
	var distance := offset.length()

	if distance >= field_radius or distance == 0.0:
		return Vector2.ZERO

	var strength := gravity_strength * (
		1.0 - smoothstep(radius, field_radius, distance)
	)
	return offset.normalized() * strength
