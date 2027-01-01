class_name JumpChargeBar
extends Control

const TRACK_COLOR := Color("06131f", 0.72)
const RIM_DIM_COLOR := Color("78dce8", 0.30)
const RIM_READY_COLOR := Color("4de8a8", 0.72)
const DIM_COLOR := Color("3e6378", 0.58)
const READY_START_COLOR := Color("4de8a8", 0.96)
const READY_END_COLOR := Color("f2be54", 1.0)
const FLASH_GLOW_COLOR := Color("8ef5c8", 0.38)
const THRESHOLD_COLOR := Color(0.94, 0.98, 1.0, 0.90)

@export var segment_count: int = 12
@export var base_distance: float = 74.0
@export var wing_half_width: float = 29.0
@export var chevron_depth: float = 13.0
@export var track_thickness: float = 11.0
@export var fill_thickness: float = 6.5
@export var segment_gap_ratio: float = 0.018
@export var active_alpha: float = 0.78

var minimum_charge_ratio := 0.0
var charge_ratio := 0.0
var launch_direction := Vector2.UP
var pulse_time := 0.0
var was_ready := false
var ready_flash := 0.0


func _ready() -> void:
	modulate.a = 0.0
	queue_redraw()


func _process(delta: float) -> void:
	var is_charging := charge_ratio > 0.001
	var target_alpha := active_alpha if is_charging else 0.0
	var fade_speed := 18.0 if is_charging else 12.0
	modulate.a = lerpf(modulate.a, target_alpha, minf(delta * fade_speed, 1.0))
	if not is_charging and modulate.a < 0.005:
		modulate.a = 0.0

	if ready_flash > 0.0:
		ready_flash = maxf(ready_flash - delta * 5.5, 0.0)
		queue_redraw()

	if charge_ratio >= 0.999:
		pulse_time += delta
		queue_redraw()
	elif pulse_time > 0.0:
		pulse_time = 0.0
		queue_redraw()


func _draw() -> void:
	if modulate.a <= 0.005 and charge_ratio <= 0.001:
		return

	var center := size * 0.5
	var dir := launch_direction.normalized() if not launch_direction.is_zero_approx() else Vector2.UP
	var perp := Vector2(-dir.y, dir.x)
	var p_left := center + dir * base_distance - perp * wing_half_width
	var p_tip := center + dir * (base_distance + chevron_depth)
	var p_right := center + dir * base_distance + perp * wing_half_width

	var half_track := track_thickness * 0.5
	var is_ready := charge_ratio >= minimum_charge_ratio and charge_ratio > 0.001

	if ready_flash > 0.0:
		var glow_poly := _build_strip_polygon(0.0, 1.0, half_track + 3.5 * ready_flash, p_left, p_tip, p_right, dir)
		draw_colored_polygon(glow_poly, Color(FLASH_GLOW_COLOR, FLASH_GLOW_COLOR.a * ready_flash))

	var track_poly := _build_strip_polygon(0.0, 1.0, half_track, p_left, p_tip, p_right, dir)
	draw_colored_polygon(track_poly, TRACK_COLOR)

	var rim_color := RIM_READY_COLOR if is_ready else RIM_DIM_COLOR
	var outline := track_poly.duplicate()
	outline.append(track_poly[0])
	draw_polyline(outline, rim_color, 1.2, true)

	for side_pt: Vector2 in [p_left, p_right]:
		var wing_out := (side_pt - p_tip).normalized()
		var b_top := side_pt + wing_out * 3.5 + dir * (half_track + 1.0)
		var b_bot := side_pt + wing_out * 3.5 - dir * (half_track + 1.0)
		var hook := -wing_out * 2.5
		draw_polyline(PackedVector2Array([b_top + hook, b_top, b_bot, b_bot + hook]), rim_color, 1.2, true)

	var count := maxi(segment_count, 1)
	var step := 1.0 / float(count)
	var half_gap := minf(segment_gap_ratio * 0.5, step * 0.35)
	var half_fill := (fill_thickness + 1.4 * ready_flash) * 0.5
	var pulse_boost := 0.10 * (0.5 + 0.5 * sin(pulse_time * 9.0)) if charge_ratio >= 0.999 else 0.0

	for i in range(count):
		var seg_fill := clampf(charge_ratio * float(count) - float(i), 0.0, 1.0)
		if seg_fill <= 0.0:
			continue

		var u0 := float(i) * step + half_gap
		var u1 := float(i + 1) * step - half_gap
		var seg_u1 := lerpf(u0, u1, seg_fill)
		if seg_u1 - u0 < 0.005:
			continue

		var color := DIM_COLOR
		if is_ready:
			var t := float(i) / maxf(float(count - 1), 1.0)
			color = READY_START_COLOR.lerp(READY_END_COLOR, t)
			if ready_flash > 0.0:
				color = color.lightened(ready_flash * 0.28)
		if pulse_boost > 0.0:
			color = color.lightened(pulse_boost)

		var seg_poly := _build_strip_polygon(u0, seg_u1, half_fill, p_left, p_tip, p_right, dir)
		draw_colored_polygon(seg_poly, color)

	var p_thresh := _sample_chevron(minimum_charge_ratio, p_left, p_tip, p_right)
	draw_line(p_thresh - dir * (half_track + 2.5), p_thresh + dir * (half_track + 2.5), THRESHOLD_COLOR, 2.2, true)

	var mid_u := lerpf(minimum_charge_ratio, 1.0, 0.5)
	var p_mid := _sample_chevron(mid_u, p_left, p_tip, p_right)
	draw_line(p_mid - dir * (half_track + 1.5), p_mid + dir * (half_track + 1.5), Color(0.94, 0.98, 1.0, 0.50), 1.5, true)

	var tri_base := p_tip + dir * (half_track + 2.5)
	var tri_tip := p_tip + dir * (half_track + 8.5)
	var tri_color := READY_START_COLOR if is_ready else RIM_DIM_COLOR
	if is_ready and ready_flash > 0.0:
		tri_color = tri_color.lightened(ready_flash * 0.28)
	draw_colored_polygon(PackedVector2Array([tri_base - perp * 5.0, tri_tip, tri_base + perp * 5.0]), tri_color)

	if is_ready:
		var eff_ratio := clampf(inverse_lerp(minimum_charge_ratio, 1.0, charge_ratio), 0.0, 1.0)
		var dot_span := lerpf(18.0, 68.0, pow(eff_ratio, 1.3))
		var dot_origin := p_tip + dir * (half_track + 14.0)
		var dot_color := READY_START_COLOR.lerp(READY_END_COLOR, eff_ratio)
		for idx in 3:
			var frac := float(idx + 1) / 3.0
			var dot_pos := dot_origin + dir * (dot_span * frac)
			var dot_radius := lerpf(2.6, 1.7, frac)
			draw_circle(dot_pos, dot_radius, Color(dot_color, lerpf(0.85, 0.50, frac)))


func _sample_chevron(u: float, p_left: Vector2, p_tip: Vector2, p_right: Vector2) -> Vector2:
	var t := clampf(u, 0.0, 1.0)
	if t <= 0.5:
		return p_left.lerp(p_tip, t * 2.0)
	return p_tip.lerp(p_right, (t - 0.5) * 2.0)


func _build_strip_polygon(u0: float, u1: float, half_h: float, p_left: Vector2, p_tip: Vector2, p_right: Vector2, dir: Vector2) -> PackedVector2Array:
	var top := PackedVector2Array()
	var bot := PackedVector2Array()
	var offset := dir * half_h

	var samples := PackedFloat32Array([u0])
	if u0 + 0.002 < 0.5 and u1 - 0.002 > 0.5:
		samples.append(0.5)
	samples.append(u1)

	for u in samples:
		var pt := _sample_chevron(u, p_left, p_tip, p_right)
		top.append(pt + offset)
		bot.append(pt - offset)

	var poly := PackedVector2Array()
	for pt in top:
		poly.append(pt)
	for idx in range(bot.size() - 1, -1, -1):
		poly.append(bot[idx])
	return poly


func set_minimum_charge_ratio(ratio: float) -> void:
	minimum_charge_ratio = clampf(ratio, 0.0, 1.0)
	queue_redraw()


func set_charge_ratio(ratio: float) -> void:
	charge_ratio = clampf(ratio, 0.0, 1.0)
	var is_ready := charge_ratio >= minimum_charge_ratio and charge_ratio > 0.001
	if is_ready and not was_ready:
		ready_flash = 1.0
	if charge_ratio <= 0.001:
		was_ready = false
		ready_flash = 0.0
	else:
		was_ready = is_ready
	queue_redraw()


func set_launch_direction(direction: Vector2) -> void:
	if direction.is_zero_approx():
		return
	var next_dir := direction.normalized()
	if next_dir.is_equal_approx(launch_direction):
		return
	launch_direction = next_dir
	queue_redraw()


func hide_immediately() -> void:
	modulate.a = 0.0
	pulse_time = 0.0
	was_ready = false
	ready_flash = 0.0
	queue_redraw()
