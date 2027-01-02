class_name SpaceBackground
extends Node2D

const TEX_NEBULA_WISP := preload("res://assets/sprites/background/nebula_wisp_01.png")
const TEX_NEBULA_CLOUD := preload("res://assets/sprites/background/nebula_cloud_02.png")
const TEX_GALAXIES := [
	preload("res://assets/sprites/background/distant_galaxy_01.png"),
	preload("res://assets/sprites/background/distant_galaxy_02.png"),
	preload("res://assets/sprites/background/distant_galaxy_03.png"),
]
const TEX_GIANT_PLANET := preload("res://assets/sprites/background/giant_planet_arc_01.png")
const TEX_STATION := preload("res://assets/sprites/background/derelict_station_01.png")
const TEX_ASTEROIDS := [
	preload("res://assets/sprites/background/asteroid_cluster_01.png"),
	preload("res://assets/sprites/background/asteroid_cluster_02.png"),
	preload("res://assets/sprites/background/asteroid_cluster_03.png"),
]

const MIN_VIEW_SPAN := Vector2(2800.0, 1800.0)
const GIANT_PLANET_HUE_SHIFTS := [0.0, -0.14, 0.09, -0.07, 0.16]

var _world_center := Vector2.ZERO
var _camera: Camera2D
var _layers: Array[SpaceBackgroundLayer] = []
var _twinkle_layers: Array[SpaceBackgroundLayer] = []
var _backdrop_layer: CanvasLayer


func _process(delta: float) -> void:
	for layer in _twinkle_layers:
		layer.advance(delta)

	if _camera == null or not is_instance_valid(_camera):
		return

	var cam_pos := _camera.get_screen_center_position()
	var offset_from_center := cam_pos - _world_center
	for layer in _layers:
		layer.position = offset_from_center * (1.0 - layer.parallax_factor)


func configure(bounds: Rect2, level_number: int, camera: Camera2D, sector_override: int = -1) -> void:
	_clear_layers()
	_camera = camera
	_world_center = bounds.get_center()

	var theme := SpaceBackgroundTheme.for_level(level_number, sector_override)
	var rng := RandomNumberGenerator.new()
	rng.seed = 104729 + level_number * 997

	_build_backdrop(theme)
	_build_far_stars(bounds, theme, rng)
	_build_galaxies(bounds, theme, rng)
	_build_distant_moons(bounds, theme, rng)
	_build_nebulae(bounds, theme, rng)
	_build_giant_planet(bounds, level_number, theme, rng)
	_build_mid_stars(bounds, theme, rng)
	_build_nav_grid(bounds, theme, rng)
	_build_silhouettes(bounds, theme, rng)
	_build_near_dust(bounds, theme, rng)


func _clear_layers() -> void:
	if _backdrop_layer != null and is_instance_valid(_backdrop_layer):
		_backdrop_layer.queue_free()
		_backdrop_layer = null
	for layer in _layers:
		if is_instance_valid(layer):
			layer.queue_free()
	_layers.clear()
	_twinkle_layers.clear()


func _layer_rect(bounds: Rect2, factor: float, margin: float = 360.0) -> Rect2:
	var min_span := MIN_VIEW_SPAN
	if is_inside_tree():
		min_span = min_span.max(get_viewport_rect().size / 0.65)
	var half_span := (min_span * 0.5).lerp(bounds.size * 0.5, factor) + Vector2.ONE * margin
	return Rect2(_world_center - half_span, half_span * 2.0)


func _create_layer(layer_name: String, factor: float) -> SpaceBackgroundLayer:
	var layer := SpaceBackgroundLayer.new()
	layer.name = layer_name
	layer.parallax_factor = factor
	add_child(layer)
	_layers.append(layer)
	return layer


func _build_backdrop(theme: SpaceBackgroundTheme) -> void:
	_backdrop_layer = CanvasLayer.new()
	_backdrop_layer.name = "Backdrop"
	_backdrop_layer.layer = -100
	add_child(_backdrop_layer)

	var gradient := Gradient.new()
	gradient.colors = PackedColorArray([
		theme.base_color.darkened(0.08),
		theme.gradient_color,
		theme.base_color,
	])
	gradient.offsets = PackedFloat32Array([0.0, 0.52, 1.0])

	var tex := GradientTexture2D.new()
	tex.gradient = gradient
	tex.width = 256
	tex.height = 256
	tex.fill = GradientTexture2D.FILL_LINEAR
	tex.fill_from = Vector2(0.15, 0.0)
	tex.fill_to = Vector2(0.85, 1.0)

	var rect := TextureRect.new()
	rect.texture = tex
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop_layer.add_child(rect)


func _build_far_stars(bounds: Rect2, theme: SpaceBackgroundTheme, rng: RandomNumberGenerator) -> void:
	var factor := 0.05
	var rect := _layer_rect(bounds, factor)
	var layer := _create_layer("FarStars", factor)
	var count := roundi(260.0 * _area_scale(rect))

	for i in count:
		var color := theme.star_color.lightened(0.22)
		color.a = rng.randf_range(0.16, 0.34)
		layer.stars.append({
			"pos": _rand_point(rect, rng),
			"radius": rng.randf_range(0.85, 1.55),
			"color": color,
			"phase": 0.0,
			"twinkle_speed": 0.0,
		})

	var cluster_count := rng.randi_range(2, 3)
	for c in cluster_count:
		var center := _rand_point(rect.grow(-240.0), rng)
		var spread := rng.randf_range(110.0, 210.0)
		var members := rng.randi_range(22, 30)
		for m in members:
			var angle := rng.randf_range(0.0, TAU)
			var dist := pow(rng.randf(), 0.75) * spread
			var color := theme.star_color.lightened(0.28)
			color.a = rng.randf_range(0.18, 0.38)
			layer.stars.append({
				"pos": center + Vector2.from_angle(angle) * dist,
				"radius": rng.randf_range(0.7, 1.45),
				"color": color,
				"phase": 0.0,
				"twinkle_speed": 0.0,
			})


func _build_galaxies(bounds: Rect2, theme: SpaceBackgroundTheme, rng: RandomNumberGenerator) -> void:
	var factor := 0.08
	var rect := _layer_rect(bounds, factor, 120.0)
	var layer := _create_layer("Galaxies", factor)
	var points := _jittered_grid_points(rect.grow(-180.0), 3, 1, rng)
	var tex_order := _shuffled_indices(TEX_GALAXIES.size(), rng)
	var add_mat := CanvasItemMaterial.new()
	add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD

	for i in points.size():
		var sprite := Sprite2D.new()
		sprite.texture = TEX_GALAXIES[tex_order[i % tex_order.size()]]
		sprite.material = add_mat
		sprite.position = points[i]
		sprite.rotation = rng.randf_range(-PI, PI)
		sprite.flip_h = rng.randf() < 0.5
		sprite.scale = Vector2.ONE * rng.randf_range(0.42, 0.70)
		var tint := theme.nebula_secondary.lerp(theme.star_color, 0.30)
		tint.a = rng.randf_range(0.14, 0.24)
		sprite.modulate = tint
		layer.add_child(sprite)


func _build_distant_moons(bounds: Rect2, theme: SpaceBackgroundTheme, rng: RandomNumberGenerator) -> void:
	var factor := 0.10
	var rect := _layer_rect(bounds, factor, 160.0)
	var layer := _create_layer("DistantMoons", factor)
	var points := _jittered_grid_points(rect.grow(-200.0), 3, 1, rng)
	var slot_order := _shuffled_indices(points.size(), rng)
	var moon_count := rng.randi_range(2, 3)

	for i in moon_count:
		var body_color := theme.planet_tint.darkened(0.20)
		body_color.a = rng.randf_range(0.24, 0.36)
		var rim_color := theme.star_color
		rim_color.a = rng.randf_range(0.22, 0.34)
		layer.distant_moons.append({
			"pos": points[slot_order[i]],
			"radius": rng.randf_range(12.0, 28.0),
			"body_color": body_color,
			"rim_color": rim_color,
			"lit_angle": rng.randf_range(-PI, PI),
		})


func _build_nebulae(bounds: Rect2, theme: SpaceBackgroundTheme, rng: RandomNumberGenerator) -> void:
	var factor := 0.12
	var rect := _layer_rect(bounds, factor, 240.0)
	var layer := _create_layer("Nebulae", factor)
	var points := _jittered_grid_points(rect.grow(-160.0), 2, 2, rng)
	var add_mat := CanvasItemMaterial.new()
	add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD

	for i in points.size():
		var sprite := Sprite2D.new()
		sprite.texture = TEX_NEBULA_WISP if i % 2 == 0 else TEX_NEBULA_CLOUD
		sprite.material = add_mat
		sprite.position = points[i]
		sprite.rotation = rng.randf_range(-PI, PI)
		sprite.scale = Vector2.ONE * rng.randf_range(1.3, 2.2)
		var tint := (theme.nebula_primary if i % 2 == 0 else theme.nebula_secondary).lightened(0.14)
		tint.a = rng.randf_range(0.28, 0.42)
		sprite.modulate = tint
		layer.add_child(sprite)


func _build_giant_planet(bounds: Rect2, level_number: int, theme: SpaceBackgroundTheme, rng: RandomNumberGenerator) -> void:
	var factor := 0.04
	var layer := _create_layer("GiantPlanet", factor)

	var corner_signs := [Vector2(1, 1), Vector2(-1, 1), Vector2(-1, -1), Vector2(1, -1)]
	var rotations := [0.0, PI * 0.5, PI, -PI * 0.5]
	var corner_idx := rng.randi_range(0, 3)
	var sign_vec: Vector2 = corner_signs[corner_idx]
	var scale_val := rng.randf_range(1.42, 1.65)

	var view_size := get_viewport_rect().size.max(Vector2(1920.0, 1080.0))
	var half_view := view_size / (0.74 * 2.0)
	var max_camera_shift := bounds.size * 0.5 * factor
	var outer_corner := half_view + max_camera_shift + Vector2(120.0, 120.0)
	var half_sprite := 512.0 * scale_val

	var sprite := Sprite2D.new()
	sprite.texture = TEX_GIANT_PLANET
	sprite.rotation = rotations[corner_idx]
	sprite.scale = Vector2.ONE * scale_val
	sprite.position = _world_center + Vector2(
		(outer_corner.x - half_sprite) * sign_vec.x,
		(outer_corner.y - half_sprite) * sign_vec.y
	)

	var hue_delta: float = GIANT_PLANET_HUE_SHIFTS[posmod(maxi(level_number, 1) - 1, GIANT_PLANET_HUE_SHIFTS.size())]
	var base_tint := theme.planet_tint.lightened(0.22)
	sprite.modulate = Color.from_hsv(
		wrapf(base_tint.h + hue_delta, 0.0, 1.0),
		base_tint.s,
		base_tint.v,
		rng.randf_range(0.65, 0.80)
	)
	layer.add_child(sprite)


func _build_mid_stars(bounds: Rect2, theme: SpaceBackgroundTheme, rng: RandomNumberGenerator) -> void:
	var factor := 0.18
	var rect := _layer_rect(bounds, factor)
	var static_layer := _create_layer("MidStars", factor)
	var twinkle_layer := _create_layer("MidStarsTwinkle", factor)
	var count := roundi(90.0 * _area_scale(rect))

	for i in count:
		var color := theme.star_color.lightened(0.32)
		color.a = rng.randf_range(0.24, 0.48)
		var twinkles := rng.randf() < 0.12
		var target_layer := twinkle_layer if twinkles else static_layer
		if twinkles:
			twinkle_layer.has_twinkle = true
		target_layer.stars.append({
			"pos": _rand_point(rect, rng),
			"radius": rng.randf_range(1.4, 2.2),
			"color": color,
			"phase": rng.randf_range(0.0, TAU),
			"twinkle_speed": rng.randf_range(0.6, 1.2) if twinkles else 0.0,
		})

	var bright_count := rng.randi_range(8, 12)
	for i in bright_count:
		var color := theme.star_color.lightened(0.48)
		color.a = rng.randf_range(0.50, 0.70)
		twinkle_layer.has_twinkle = true
		twinkle_layer.bright_stars.append({
			"pos": _rand_point(rect.grow(-120.0), rng),
			"radius": rng.randf_range(1.9, 2.5),
			"color": color,
			"flare_len": rng.randf_range(6.0, 10.5),
			"phase": rng.randf_range(0.0, TAU),
			"twinkle_speed": rng.randf_range(0.5, 1.0),
		})

	if twinkle_layer.has_twinkle:
		_twinkle_layers.append(twinkle_layer)


func _build_nav_grid(bounds: Rect2, theme: SpaceBackgroundTheme, rng: RandomNumberGenerator) -> void:
	var factor := 0.22
	var rect := _layer_rect(bounds, factor, 200.0)
	var layer := _create_layer("NavGrid", factor)
	var arc_points := _jittered_grid_points(rect.grow(-220.0), 3, 1, rng)

	for center in arc_points:
		var start_angle := rng.randf_range(-PI, PI)
		var sweep := rng.randf_range(0.50, 1.15)
		var color := theme.nav_accent
		color.a = rng.randf_range(0.09, 0.14)
		layer.arcs.append({
			"center": center,
			"radius": rng.randf_range(620.0, 1500.0),
			"start_angle": start_angle,
			"end_angle": start_angle + sweep,
			"color": color,
			"width": 1.3,
			"ticks": rng.randi_range(4, 7),
		})

	var guide_count := 3
	for i in guide_count:
		var p1 := _rand_point(rect.grow(-180.0), rng)
		var angle := rng.randf_range(-PI, PI)
		var length := rng.randf_range(500.0, 980.0)
		var color := theme.nav_accent
		color.a = rng.randf_range(0.07, 0.11)
		layer.guide_lines.append({
			"from": p1,
			"to": p1 + Vector2.from_angle(angle) * length,
			"color": color,
			"width": 1.1,
			"dash": 14.0,
		})


func _build_silhouettes(bounds: Rect2, theme: SpaceBackgroundTheme, rng: RandomNumberGenerator) -> void:
	var factor := 0.30
	var rect := _layer_rect(bounds, factor, 180.0)
	var layer := _create_layer("Silhouettes", factor)
	var points := _jittered_grid_points(rect.grow(-160.0), 4, 2, rng)
	var cell_order := _shuffled_indices(points.size(), rng)
	var asteroid_order := _shuffled_indices(TEX_ASTEROIDS.size(), rng)
	var tint := theme.silhouette_tint.lightened(0.18)

	for i in cell_order.size():
		var pos := points[cell_order[i]]
		if i < 2:
			_add_silhouette_sprite(layer, TEX_STATION, pos, tint, rng, 0.44, 0.68, 0.34, 0.48, false)
		else:
			var tex_idx := asteroid_order[(i - 2) % asteroid_order.size()]
			_add_silhouette_sprite(layer, TEX_ASTEROIDS[tex_idx], pos, tint, rng, 0.36, 0.78, 0.28, 0.44, true)


func _add_silhouette_sprite(
	layer: SpaceBackgroundLayer,
	texture: Texture2D,
	pos: Vector2,
	base_tint: Color,
	rng: RandomNumberGenerator,
	min_scale: float,
	max_scale: float,
	min_alpha: float,
	max_alpha: float,
	allow_flip_v: bool
) -> void:
	var sprite := Sprite2D.new()
	sprite.texture = texture
	sprite.position = pos
	sprite.rotation = rng.randf_range(-PI, PI)
	sprite.flip_h = rng.randf() < 0.5
	sprite.flip_v = allow_flip_v and rng.randf() < 0.5
	sprite.scale = Vector2.ONE * rng.randf_range(min_scale, max_scale)
	var tint := base_tint
	tint.a = rng.randf_range(min_alpha, max_alpha)
	sprite.modulate = tint
	layer.add_child(sprite)


func _build_near_dust(bounds: Rect2, theme: SpaceBackgroundTheme, rng: RandomNumberGenerator) -> void:
	var factor := 0.50
	var rect := _layer_rect(bounds, factor)
	var layer := _create_layer("NearDust", factor)
	var count := roundi(65.0 * _area_scale(rect))

	for i in count:
		var color := theme.dust_color.lightened(0.15)
		color.a = rng.randf_range(0.12, 0.20)
		layer.stars.append({
			"pos": _rand_point(rect, rng),
			"radius": rng.randf_range(1.0, 1.8),
			"color": color,
			"phase": 0.0,
			"twinkle_speed": 0.0,
		})


func _jittered_grid_points(rect: Rect2, cols: int, rows: int, rng: RandomNumberGenerator) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var cell_size := Vector2(rect.size.x / float(cols), rect.size.y / float(rows))
	for row in rows:
		for col in cols:
			var cell_min := rect.position + Vector2(col * cell_size.x, row * cell_size.y)
			var pad := cell_size * 0.18
			result.append(Vector2(
				rng.randf_range(cell_min.x + pad.x, cell_min.x + cell_size.x - pad.x),
				rng.randf_range(cell_min.y + pad.y, cell_min.y + cell_size.y - pad.y)
			))
	return result


func _shuffled_indices(count: int, rng: RandomNumberGenerator) -> Array[int]:
	var indices: Array[int] = []
	for i in count:
		indices.append(i)
	for i in range(count - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := indices[i]
		indices[i] = indices[j]
		indices[j] = tmp
	return indices


func _rand_point(rect: Rect2, rng: RandomNumberGenerator) -> Vector2:
	return Vector2(
		rng.randf_range(rect.position.x, rect.end.x),
		rng.randf_range(rect.position.y, rect.end.y)
	)


func _area_scale(rect: Rect2) -> float:
	return clampf(rect.get_area() / (3500.0 * 2500.0), 1.0, 2.8)
