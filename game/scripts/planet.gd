@tool
class_name Planet
extends Node2D

signal crumbled(planet: Planet)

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
var crumble_remaining := 0.0
var respawn_remaining := 0.0
var _broken := false
var _shake_rng := RandomNumberGenerator.new()
var _origin_position := Vector2.ZERO
var orbit_time := 0.0
var linear_velocity := Vector2.ZERO


func is_fragile() -> bool:
	return definition != null and definition.crumble_time > 0.0


func is_repulsor() -> bool:
	return definition != null and definition.is_repulsor


func is_broken() -> bool:
	return _broken


func is_moving() -> bool:
	return definition != null and definition.orbit_period > 0.0 and (not definition.orbit_axis_a.is_zero_approx() or not definition.orbit_axis_b.is_zero_approx())


func has_launch_sector() -> bool:
	return definition != null and definition.launch_sector_boost > 1.0


func get_launch_boost_for_direction(outward: Vector2) -> float:
	if not has_launch_sector() or outward.is_zero_approx():
		return 1.0
	var sector_angle := deg_to_rad(definition.launch_sector_angle_deg)
	var half_width := deg_to_rad(definition.launch_sector_half_width_deg)
	if absf(angle_difference(outward.angle(), sector_angle)) <= half_width:
		return definition.launch_sector_boost
	return 1.0


func get_orbit_origin() -> Vector2:
	return _origin_position if is_node_ready() else global_position


func get_orbit_offset_at(t: float) -> Vector2:
	if not is_moving():
		return Vector2.ZERO
	var omega := TAU / definition.orbit_period
	var phi := t * omega + definition.orbit_phase
	return definition.orbit_axis_a * sin(phi) + definition.orbit_axis_b * cos(phi)


func get_orbit_velocity_at(t: float) -> Vector2:
	if not is_moving():
		return Vector2.ZERO
	var omega := TAU / definition.orbit_period
	var phi := t * omega + definition.orbit_phase
	return (definition.orbit_axis_a * cos(phi) - definition.orbit_axis_b * sin(phi)) * omega


func get_orbit_position_at(t: float) -> Vector2:
	return get_orbit_origin() + get_orbit_offset_at(t)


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
	_origin_position = global_position
	if definition != null and not definition.changed.is_connected(_apply_definition):
		definition.changed.connect(_apply_definition)

	_apply_definition()

	if Engine.is_editor_hint():
		return

	if is_moving():
		global_position = _origin_position + get_orbit_offset_at(0.0)
		linear_velocity = get_orbit_velocity_at(0.0)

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
	surface_shape.disabled = is_repulsor() or _broken
	field_shape.disabled = _broken

func on_hero_landed() -> void:
	if is_fragile() and not _broken:
		crumble_remaining = definition.crumble_time
		queue_redraw()

func on_hero_departed() -> void:
	if is_fragile() and not _broken:
		crumble_remaining = 0.0
		sprite.position = Vector2.ZERO
		queue_redraw()

func reset_state() -> void:
	_broken = false
	crumble_remaining = 0.0
	respawn_remaining = 0.0
	orbit_time = 0.0
	if is_node_ready():
		if is_moving():
			global_position = _origin_position + get_orbit_offset_at(0.0)
			linear_velocity = get_orbit_velocity_at(0.0)
		sprite.visible = true
		sprite.position = Vector2.ZERO
		surface_shape.set_deferred("disabled", is_repulsor())
		field_shape.set_deferred("disabled", false)
		queue_redraw()

func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return

	if crumble_remaining > 0.0:
		crumble_remaining -= delta
		if crumble_remaining <= 0.0:
			_broken = true
			crumble_remaining = 0.0
			respawn_remaining = definition.respawn_time
			sprite.visible = false
			sprite.position = Vector2.ZERO
			surface_shape.set_deferred("disabled", true)
			field_shape.set_deferred("disabled", true)
			queue_redraw()
			crumbled.emit(self)
		else:
			var t := 1.0 - clampf(crumble_remaining / definition.crumble_time, 0.0, 1.0)
			var amp := lerpf(1.5, 6.0, t)
			sprite.position = Vector2(_shake_rng.randf_range(-amp, amp), _shake_rng.randf_range(-amp, amp))
			queue_redraw()
	elif _broken:
		respawn_remaining -= delta
		if respawn_remaining <= 0.0:
			reset_state()
		else:
			queue_redraw()

	if is_moving():
		orbit_time += delta
		global_position = _origin_position + get_orbit_offset_at(orbit_time)
		linear_velocity = get_orbit_velocity_at(orbit_time)

	var next_time := rotation_time + delta
	last_rotation_delta = get_rotation_delta(delta)
	rotation += last_rotation_delta
	rotation_time = next_time
	angular_speed = _speed_at(rotation_time)
	if definition.reversal_rate > 0.0 or has_launch_sector():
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
	if definition == null:
		return
	if has_launch_sector():
		_draw_launch_sector()
	if is_repulsor():
		var rep_color := Color("#f06595")
		var r := definition.radius + 14.0
		for i in 6:
			var angle := float(i) * TAU / 6.0
			var dir := Vector2.RIGHT.rotated(angle)
			var side := dir.orthogonal()
			var tip := dir * (r + 8.0)
			draw_polyline(PackedVector2Array([
				dir * r + side * 6.0,
				tip,
				dir * r - side * 6.0,
			]), rep_color, 3.0, true)
		return
	if is_fragile():
		if crumble_remaining > 0.0:
			var ratio := clampf(crumble_remaining / maxf(definition.crumble_time, 0.01), 0.0, 1.0)
			var arc_col := Color("#ff6b6b").lerp(Color("#78dce8"), ratio)
			draw_arc(Vector2.ZERO, definition.radius + 14.0, -PI * 0.5, -PI * 0.5 + TAU * ratio, 48, arc_col, 4.5, true)
		elif _broken:
			var progress := 1.0 - clampf(respawn_remaining / maxf(definition.respawn_time, 0.01), 0.0, 1.0)
			draw_arc(Vector2.ZERO, definition.radius, -PI * 0.5, -PI * 0.5 + TAU * progress, 40, Color("#78dce8", 0.35), 2.5, true)
		return
	if definition.reversal_rate <= 0.0:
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
	
# Линейная тангенциальная скорость поверхности в заданной точке (v = ω × r + v_orbit)
func get_surface_velocity_at(point: Vector2) -> Vector2:
	var r_vec := point - global_position
	return Vector2(-r_vec.y, r_vec.x) * angular_speed + linear_velocity


func _draw_launch_sector() -> void:
	draw_set_transform(Vector2.ZERO, -rotation)
	var sector_angle := deg_to_rad(definition.launch_sector_angle_deg)
	var half_width := deg_to_rad(definition.launch_sector_half_width_deg)
	var arc_radius := definition.radius + 14.0
	var sector_color := Color("#ffd166")
	draw_arc(Vector2.ZERO, arc_radius, sector_angle - half_width, sector_angle + half_width, 32, sector_color, 5.5, true)
	for offset: float in [-0.55, 0.0, 0.55]:
		var a: float = sector_angle + half_width * offset
		var dir := Vector2.RIGHT.rotated(a)
		var side := dir.orthogonal()
		var base_r := arc_radius + 7.0
		var tip := dir * (base_r + 9.0)
		draw_polyline(PackedVector2Array([
			dir * base_r + side * 6.0,
			tip,
			dir * base_r - side * 6.0,
		]), sector_color, 3.0, true)
	draw_set_transform(Vector2.ZERO, 0.0)
	
# Когда герой влетает в зону притяжения
func _on_gravity_field_body_entered(body: Node2D) -> void:
	if body.has_method("register_gravity_field"):
		body.register_gravity_field(self)

# Когда герой вылетает из зоны притяжения
func _on_gravity_field_body_exited(body: Node2D) -> void:
	if body.has_method("unregister_gravity_field"):
		body.unregister_gravity_field(self)

func get_gravity_at(point: Vector2) -> Vector2:
	if _broken:
		return Vector2.ZERO
	var field_radius := (field_shape.shape as CircleShape2D).radius
	var offset := global_position - point
	var distance := offset.length()

	if distance >= field_radius or distance == 0.0:
		return Vector2.ZERO

	var strength := gravity_strength * (
		1.0 - smoothstep(radius, field_radius, distance)
	)
	var direction := -offset.normalized() if is_repulsor() else offset.normalized()
	return direction * strength
