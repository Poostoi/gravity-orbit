class_name GravityFields
extends Node2D

const FIELD_SHADER := preload("res://shaders/gravity_field.gdshader")
const NORMAL_COLOR := Color("#78dce8")
const HEAVY_COLOR := Color("#f2be54")
const REPULSOR_COLOR := Color("#f06595")
const VISIBILITY_EPSILON := 0.008
const ARC_SEGMENTS := 48

var _entries: Array[Dictionary] = []


func setup(planet_nodes: Array[Planet]) -> void:
	_entries.clear()
	for child in get_children():
		child.queue_free()

	for planet in planet_nodes:
		if planet == null or planet.field_shape == null:
			continue
		var circle := planet.field_shape.shape as CircleShape2D
		if circle == null:
			continue
		var field_radius := circle.radius
		if field_radius <= planet.radius + 10.0:
			continue

		var is_rep := planet.is_repulsor()
		var g := planet.gravity_strength
		var tier := 2 if is_rep else (0 if g < 1200.0 else (1 if g <= 1900.0 else 2))
		var tier_f := float(tier) * 0.5
		var color := REPULSOR_COLOR if is_rep else (HEAVY_COLOR if tier == 2 else NORMAL_COLOR)

		var rect := ColorRect.new()
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rect.position = planet.global_position - Vector2.ONE * field_radius
		rect.size = Vector2.ONE * (field_radius * 2.0)

		var mat := ShaderMaterial.new()
		mat.shader = FIELD_SHADER
		mat.set_shader_parameter("field_color", Vector3(color.r, color.g, color.b))
		mat.set_shader_parameter("inner_ratio", clampf(planet.radius / maxf(field_radius, 1.0), 0.05, 0.95))
		mat.set_shader_parameter("strength_tier", tier_f)
		mat.set_shader_parameter("visibility", 0.78)
		rect.material = mat
		add_child(rect)

		_entries.append({
			"planet": planet,
			"rect": rect,
			"is_repulsor": is_rep,
			"field_radius": field_radius,
			"strength_tier": tier,
			"material": mat,
			"visibility": 0.78,
			"applied_visibility": 0.78,
		})
	queue_redraw()


func update_reactivity(hero: Hero, delta: float) -> void:
	if hero == null or _entries.is_empty():
		return

	var hero_pos := hero.global_position
	var state := hero.hero_state
	var current_planet := hero.current_surface_planet
	var q := clampf(hero.charge_time / maxf(hero.max_charge_time, 0.001), 0.0, 1.0)
	var blend := minf(delta * 8.0, 1.0)
	var needs_redraw := false

	for entry in _entries:
		var planet: Planet = entry["planet"]
		if not is_instance_valid(planet):
			continue
		var rect: ColorRect = entry["rect"]
		var broken := planet.is_broken()
		if rect.visible == broken:
			rect.visible = not broken
			needs_redraw = true
		if broken:
			continue

		var is_current := planet == current_planet
		if planet.is_moving():
			rect.position = planet.global_position - Vector2.ONE * float(entry["field_radius"])
			needs_redraw = true
		var dist := hero_pos.distance_to(planet.global_position)
		var near := 1.0 - smoothstep(1300.0, 2700.0, dist)

		var target_vis := 0.55
		if state == Hero.HeroState.FLYING or state == Hero.HeroState.LAUNCHING:
			target_vis = 0.95 if hero.active_planets.has(planet) else lerpf(0.45, 0.72, near)
		elif state == Hero.HeroState.GROUNDED or state == Hero.HeroState.LANDING:
			target_vis = 0.78 if is_current else lerpf(0.48, 0.78, near)
		elif state == Hero.HeroState.CHARGING:
			target_vis = lerpf(0.78, 1.0, q) if is_current else lerpf(0.52, lerpf(0.78, 1.0, q), near)

		var current_vis: float = entry["visibility"]
		var next_vis := lerpf(current_vis, target_vis, blend)
		if absf(next_vis - target_vis) < 0.002:
			next_vis = target_vis
		entry["visibility"] = next_vis

		var applied_vis: float = entry["applied_visibility"]
		var at_target := is_equal_approx(next_vis, target_vis) and not is_equal_approx(applied_vis, next_vis)
		if absf(next_vis - applied_vis) >= VISIBILITY_EPSILON or at_target:
			needs_redraw = true
			entry["applied_visibility"] = next_vis
			(entry["material"] as ShaderMaterial).set_shader_parameter("visibility", next_vis)

	if needs_redraw:
		queue_redraw()


func _draw() -> void:
	for entry in _entries:
		var planet: Planet = entry["planet"]
		if not is_instance_valid(planet) or not planet.is_moving():
			continue
		var def := planet.definition
		var path_col := Color("#a995f5", 0.38)
		if def.orbit_axis_b.is_zero_approx():
			var p_start := to_local(planet.get_orbit_origin() - def.orbit_axis_a)
			var p_end := to_local(planet.get_orbit_origin() + def.orbit_axis_a)
			draw_dashed_line(p_start, p_end, path_col, 2.0, 10.0, true)
			draw_circle(p_start, 4.0, path_col)
			draw_circle(p_end, 4.0, path_col)
		else:
			var steps := 32
			for i in steps:
				if i % 2 == 1:
					continue
				var t0 := def.orbit_period * float(i) / float(steps)
				var t1 := def.orbit_period * float(i + 1) / float(steps)
				draw_line(to_local(planet.get_orbit_position_at(t0)), to_local(planet.get_orbit_position_at(t1)), path_col, 2.0, true)

	for entry in _entries:
		var visibility: float = entry["visibility"]
		if visibility <= 0.003:
			continue
		var planet: Planet = entry["planet"]
		if not is_instance_valid(planet) or planet.is_broken():
			continue

		var center := to_local(planet.global_position)
		var field_radius: float = entry["field_radius"]
		var tier: int = entry["strength_tier"]
		var is_rep: bool = entry.get("is_repulsor", false)
		var base_color := REPULSOR_COLOR if is_rep else (HEAVY_COLOR if tier == 2 else NORMAL_COLOR)
		var base_alpha := 0.14 if tier == 0 else (0.20 if tier == 1 else 0.28)
		var line_width := 1.2 if tier == 0 else (1.3 if tier == 1 else 1.5)
		var aa := not OS.has_feature("web")
		draw_arc(center, field_radius, 0.0, TAU, ARC_SEGMENTS, Color(base_color, base_alpha * visibility), line_width, aa)
		if is_rep and field_radius > 20.0:
			draw_arc(center, field_radius - 10.0, 0.0, TAU, ARC_SEGMENTS, Color(base_color, base_alpha * 0.65 * visibility), 1.0, aa)
