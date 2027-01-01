from __future__ import annotations

import math
from dataclasses import dataclass

import numpy as np

from .models import (
    HERO_CHARGE_EXPONENT,
    HERO_MAX_CHARGE_TIME,
    HERO_MAX_JUMP_SPEED,
    HERO_MIN_JUMP_SPEED,
    HERO_MIN_JUMP_TIME,
    HERO_SURFACE_CLEARANCE,
    HERO_TANGENTIAL_CAP,
    HERO_TANGENTIAL_FACTOR,
    MAX_APPROACH_FLIGHT_TIME,
    MAX_VOID_FLIGHT_TIME,
    MIN_APPROACH_SPEED,
    PHYSICS_STEP,
    LevelSpec,
    PlanetSpec,
)

TAU = math.tau


def clamp(v: float, lo: float, hi: float) -> float:
    return lo if v < lo else (hi if v > hi else v)


def angle_diff(a: float, b: float) -> float:
    d = (b - a + math.pi) % TAU - math.pi
    return d


def calculate_charge_ratio(charge_time: float) -> float:
    if charge_time < HERO_MIN_JUMP_TIME:
        return 0.0
    linear = clamp(
        (charge_time - HERO_MIN_JUMP_TIME) / (HERO_MAX_CHARGE_TIME - HERO_MIN_JUMP_TIME),
        0.0,
        1.0,
    )
    return linear**HERO_CHARGE_EXPONENT


def calculate_jump_speed(charge_time: float) -> float:
    if charge_time < HERO_MIN_JUMP_TIME:
        return 0.0
    ratio = calculate_charge_ratio(charge_time)
    return HERO_MIN_JUMP_SPEED + (HERO_MAX_JUMP_SPEED - HERO_MIN_JUMP_SPEED) * ratio


def planet_speed_at(planet: PlanetSpec, t: float) -> float:
    if planet.reversal_rate <= 0.0:
        return planet.angular_speed
    return planet.angular_speed * (0.25 + 0.75 * math.cos(t * planet.reversal_rate + planet.reversal_phase))


def planet_rotation_delta(planet: PlanetSpec, t0: float, duration: float) -> float:
    if planet.reversal_rate <= 0.0:
        return planet.angular_speed * duration
    rate = planet.reversal_rate
    phase = t0 * rate + planet.reversal_phase
    return planet.angular_speed * (
        0.25 * duration + 0.75 * (math.sin(phase + duration * rate) - math.sin(phase)) / rate
    )


def planet_orbit_pos(planet: PlanetSpec, t: float) -> tuple[float, float]:
    if not planet.is_moving:
        return (planet.x, planet.y)
    omega = TAU / planet.orbit_period
    phi = t * omega + planet.orbit_phase
    s, c = math.sin(phi), math.cos(phi)
    return (
        planet.x + planet.orbit_axis_a[0] * s + planet.orbit_axis_b[0] * c,
        planet.y + planet.orbit_axis_a[1] * s + planet.orbit_axis_b[1] * c,
    )


def planet_orbit_vel(planet: PlanetSpec, t: float) -> tuple[float, float]:
    if not planet.is_moving:
        return (0.0, 0.0)
    omega = TAU / planet.orbit_period
    phi = t * omega + planet.orbit_phase
    s, c = math.sin(phi), math.cos(phi)
    return (
        (planet.orbit_axis_a[0] * c - planet.orbit_axis_b[0] * s) * omega,
        (planet.orbit_axis_a[1] * c - planet.orbit_axis_b[1] * s) * omega,
    )


def launch_boost_for_angle(planet: PlanetSpec, angle_rad: float) -> float:
    if not planet.has_launch_sector:
        return 1.0
    sector = math.radians(planet.launch_sector_angle_deg)
    half = math.radians(planet.launch_sector_half_width_deg)
    if abs(angle_diff(angle_rad, sector)) <= half:
        return planet.launch_sector_boost
    return 1.0


def calculate_world_bounds(spec: LevelSpec) -> tuple[float, float, float, float]:
    if not spec.planets:
        return (0.0, 0.0, 1920.0, 1080.0)
    min_x = float("inf")
    min_y = float("inf")
    max_x = float("-inf")
    max_y = float("-inf")
    for p in spec.planets:
        sx = abs(p.orbit_axis_a[0]) + abs(p.orbit_axis_b[0]) if p.is_moving else 0.0
        sy = abs(p.orbit_axis_a[1]) + abs(p.orbit_axis_b[1]) if p.is_moving else 0.0
        ex = p.field_radius + sx
        ey = p.field_radius + sy
        min_x = min(min_x, p.x - ex)
        min_y = min(min_y, p.y - ey)
        max_x = max(max_x, p.x + ex)
        max_y = max(max_y, p.y + ey)
    pad = spec.map_padding
    return (min_x - pad, min_y - pad, max_x + pad, max_y + pad)


def min_surface_clearance(a: PlanetSpec, b: PlanetSpec) -> float:
    samples_a = 16 if a.is_moving else 1
    samples_b = 16 if b.is_moving else 1
    min_dist = float("inf")
    for ia in range(samples_a):
        pa = planet_orbit_pos(a, a.orbit_period * ia / samples_a) if a.is_moving else (a.x, a.y)
        for ib in range(samples_b):
            pb = planet_orbit_pos(b, b.orbit_period * ib / samples_b) if b.is_moving else (b.x, b.y)
            d = math.hypot(pa[0] - pb[0], pa[1] - pb[1])
            if d < min_dist:
                min_dist = d
    return min_dist - a.radius - b.radius


@dataclass
class BatchResult:
    hit_index: np.ndarray  # -1 = out/timeout, else planet index
    flight_dist: np.ndarray
    flight_steps: np.ndarray
    void_steps: np.ndarray
    bend_deg: np.ndarray


class FastPhysicsWorld:
    """NumPy-vectorized exact mirror of Gravity Orbit's 2D planet-gravity physics."""

    def __init__(self, spec: LevelSpec) -> None:
        self.spec = spec
        self.planets = spec.planets
        self.n = len(self.planets)
        self.bounds = calculate_world_bounds(spec)
        self.base_x = np.array([p.x for p in self.planets], dtype=np.float64)
        self.base_y = np.array([p.y for p in self.planets], dtype=np.float64)
        self.radius = np.array([p.radius for p in self.planets], dtype=np.float64)
        self.land_r = self.radius + HERO_SURFACE_CLEARANCE
        self.field_r = np.array([p.field_radius for p in self.planets], dtype=np.float64)
        self.gravity = np.array([p.gravity_strength for p in self.planets], dtype=np.float64)
        self.is_repulsor = np.array([p.is_repulsor for p in self.planets], dtype=bool)
        self.sign = np.where(self.is_repulsor, -1.0, 1.0)
        self.is_moving = np.array([p.is_moving for p in self.planets], dtype=bool)
        self.any_moving = bool(np.any(self.is_moving))
        self.ax_a_x = np.array([p.orbit_axis_a[0] for p in self.planets], dtype=np.float64)
        self.ax_a_y = np.array([p.orbit_axis_a[1] for p in self.planets], dtype=np.float64)
        self.ax_b_x = np.array([p.orbit_axis_b[0] for p in self.planets], dtype=np.float64)
        self.ax_b_y = np.array([p.orbit_axis_b[1] for p in self.planets], dtype=np.float64)
        self.orbit_omega = np.array(
            [TAU / p.orbit_period if p.is_moving else 0.0 for p in self.planets],
            dtype=np.float64,
        )
        self.orbit_phase = np.array([p.orbit_phase for p in self.planets], dtype=np.float64)

    def _positions_at(self, t: float) -> tuple[np.ndarray, np.ndarray]:
        if not self.any_moving:
            return self.base_x, self.base_y
        phi = t * self.orbit_omega + self.orbit_phase
        s = np.sin(phi)
        c = np.cos(phi)
        px = np.where(self.is_moving, self.base_x + self.ax_a_x * s + self.ax_b_x * c, self.base_x)
        py = np.where(self.is_moving, self.base_y + self.ax_a_y * s + self.ax_b_y * c, self.base_y)
        return px, py

    def simulate_batch(
        self,
        source_idx: int,
        angles_rad: np.ndarray,
        charge_times: np.ndarray,
        omega: float | None = None,
        launch_time: float = 0.0,
        max_steps: int = 420,
        ignore_launch_boost: bool = False,
        check_void_timeout: bool = True,
    ) -> BatchResult:
        src = self.planets[source_idx]
        m = len(angles_rad)
        if omega is None:
            omega = src.angular_speed

        dir_x = np.cos(angles_rad)
        dir_y = np.sin(angles_rad)

        src_x0, src_y0 = planet_orbit_pos(src, launch_time)
        src_vx0, src_vy0 = planet_orbit_vel(src, launch_time)
        surf_r = src.radius + HERO_SURFACE_CLEARANCE

        pos_x = np.full(m, src_x0, dtype=np.float64) + dir_x * surf_r
        pos_y = np.full(m, src_y0, dtype=np.float64) + dir_y * surf_r

        linear = np.clip(
            (charge_times - HERO_MIN_JUMP_TIME) / (HERO_MAX_CHARGE_TIME - HERO_MIN_JUMP_TIME),
            0.0,
            1.0,
        )
        charge_ratio = np.where(charge_times >= HERO_MIN_JUMP_TIME, linear**HERO_CHARGE_EXPONENT, 0.0)
        jump_speed = HERO_MIN_JUMP_SPEED + (HERO_MAX_JUMP_SPEED - HERO_MIN_JUMP_SPEED) * charge_ratio

        if src.has_launch_sector and not ignore_launch_boost:
            sector = math.radians(src.launch_sector_angle_deg)
            half = math.radians(src.launch_sector_half_width_deg)
            diff = np.abs(((sector - angles_rad + math.pi) % TAU) - math.pi)
            boost = np.where(diff <= half, src.launch_sector_boost, 1.0)
            eff_speed = jump_speed * boost
        else:
            eff_speed = jump_speed

        surf_vx = (-dir_y) * (surf_r * omega) + src_vx0
        surf_vy = dir_x * (surf_r * omega) + src_vy0
        tang_scale = HERO_TANGENTIAL_FACTOR * charge_ratio
        tang_x = surf_vx * tang_scale
        tang_y = surf_vy * tang_scale
        tang_len = np.hypot(tang_x, tang_y)
        cap_scale = np.where(tang_len > HERO_TANGENTIAL_CAP, HERO_TANGENTIAL_CAP / np.maximum(tang_len, 1e-9), 1.0)
        vel_x = dir_x * eff_speed + tang_x * cap_scale
        vel_y = dir_y * eff_speed + tang_y * cap_scale

        v0_angle = np.arctan2(vel_y, vel_x)
        active = np.ones(m, dtype=bool)
        cleared = np.zeros(m, dtype=bool)
        hit_index = np.full(m, -1, dtype=np.int32)
        flight_dist = np.zeros(m, dtype=np.float64)
        flight_steps = np.zeros(m, dtype=np.int32)
        void_steps = np.zeros(m, dtype=np.int32)
        void_timer = np.zeros(m, dtype=np.float64)
        bend_deg = np.zeros(m, dtype=np.float64)

        min_x, min_y, max_x, max_y = self.bounds
        landable_mask = ~self.is_repulsor
        landable_mask[source_idx] = False
        attr_mask = ~self.is_repulsor
        field_span = np.maximum(self.field_r - self.radius, 1e-6)
        field_r_sq = self.field_r * self.field_r
        land_r_sq = self.land_r * self.land_r
        attr_field_r_sq = field_r_sq[attr_mask]
        surf_r_sq = surf_r * surf_r
        surf_clear_sq = (surf_r + 4.0) * (surf_r + 4.0)

        px_arr, py_arr = self.base_x, self.base_y

        for step in range(max_steps):
            if not np.any(active):
                break
            idx = np.flatnonzero(active)
            t_step = launch_time + step * PHYSICS_STEP
            if self.any_moving:
                px_arr, py_arr = self._positions_at(t_step)

            cx = pos_x[idx][:, None]
            cy = pos_y[idx][:, None]
            ox = px_arr[None, :] - cx
            oy = py_arr[None, :] - cy
            dist_sq = ox * ox + oy * oy
            in_field = (dist_sq < field_r_sq[None, :]) & (dist_sq > 0.0)
            any_in_field = np.any(in_field, axis=1)

            if np.any(in_field):
                dist = np.sqrt(np.where(in_field, dist_sq, 1.0))
                u = np.clip((dist - self.radius[None, :]) / field_span[None, :], 0.0, 1.0)
                smooth = u * u * (3.0 - 2.0 * u)
                factor = np.where(in_field, self.sign[None, :] * self.gravity[None, :] * (1.0 - smooth) / dist, 0.0)
                ax = np.sum(ox * factor, axis=1)
                ay = np.sum(oy * factor, axis=1)
            else:
                ax = np.zeros(len(idx), dtype=np.float64)
                ay = np.zeros(len(idx), dtype=np.float64)

            vx = vel_x[idx] + ax * PHYSICS_STEP
            vy = vel_y[idx] + ay * PHYSICS_STEP
            nx = pos_x[idx] + vx * PHYSICS_STEP
            ny = pos_y[idx] + vy * PHYSICS_STEP

            step_d = np.hypot(vx, vy) * PHYSICS_STEP
            vel_x[idx] = vx
            vel_y[idx] = vy
            pos_x[idx] = nx
            pos_y[idx] = ny
            flight_dist[idx] += step_d
            flight_steps[idx] = step + 1
            void_steps[idx] += (~any_in_field).astype(np.int32)

            oob = (nx < min_x) | (nx > max_x) | (ny < min_y) | (ny > max_y)

            # Check void flight timeout every 6 physics frames (0.1s resolution)
            timed_out = np.zeros(len(idx), dtype=bool)
            if check_void_timeout and (step % 6 == 5):
                outside = ~any_in_field & ~oob
                if np.any(outside):
                    out_sub = np.flatnonzero(outside)
                    svx = vx[out_sub]
                    svy = vy[out_sub]
                    spd = np.hypot(svx, svy)
                    has_ahead = np.zeros(len(out_sub), dtype=bool)
                    fast = spd >= MIN_APPROACH_SPEED
                    if np.any(fast):
                        f_idx = np.flatnonzero(fast)
                        dx_u = (svx[f_idx] / spd[f_idx])[:, None]
                        dy_u = (svy[f_idx] / spd[f_idx])[:, None]
                        to_x = px_arr[None, attr_mask] - nx[out_sub[f_idx]][:, None]
                        to_y = py_arr[None, attr_mask] - ny[out_sub[f_idx]][:, None]
                        along = to_x * dx_u + to_y * dy_u
                        to_sq = to_x * to_x + to_y * to_y
                        perp_sq = np.maximum(to_sq - along * along, 0.0)
                        rad_sq = attr_field_r_sq[None, :]
                        hit_ray = (along > 0.0) & (perp_sq <= rad_sq)
                        entry_d = np.maximum(along - np.sqrt(np.maximum(rad_sq - perp_sq, 0.0)), 0.0)
                        valid_t = hit_ray & ((entry_d / spd[f_idx][:, None]) <= MAX_APPROACH_FLIGHT_TIME)
                        has_ahead[f_idx] = np.any(valid_t, axis=1)
                    inc_mask = out_sub[~has_ahead]
                    reset_mask = out_sub[has_ahead]
                    void_timer[idx[inc_mask]] += 6.0 * PHYSICS_STEP
                    void_timer[idx[reset_mask]] = 0.0
                    timed_out[inc_mask] = void_timer[idx[inc_mask]] >= MAX_VOID_FLIGHT_TIME
                void_timer[idx[any_in_field]] = 0.0

            dx_all = px_arr[None, :] - nx[:, None]
            dy_all = py_arr[None, :] - ny[:, None]
            dist_after_sq = dx_all * dx_all + dy_all * dy_all

            dist_src_sq = dist_after_sq[:, source_idx]
            cleared[idx] |= (~cleared[idx]) & (dist_src_sq > surf_clear_sq)
            hit_self = cleared[idx] & (dist_src_sq <= surf_r_sq)

            other_hits = (dist_after_sq <= land_r_sq[None, :]) & landable_mask[None, :]
            any_other = np.any(other_hits, axis=1)

            done_mask = oob | timed_out | hit_self | any_other
            if np.any(done_mask):
                d_local = np.flatnonzero(done_mask)
                d_global = idx[d_local]
                first_other = np.argmax(other_hits[d_local], axis=1)
                resolved_hit = np.where(
                    oob[d_local] | timed_out[d_local],
                    -1,
                    np.where(hit_self[d_local], source_idx, first_other),
                )
                hit_index[d_global] = resolved_hit
                final_ang = np.arctan2(vel_y[d_global], vel_x[d_global])
                diff_ang = np.abs(((final_ang - v0_angle[d_global] + math.pi) % TAU) - math.pi)
                bend_deg[d_global] = np.rad2deg(diff_ang)
                active[d_global] = False

        return BatchResult(
            hit_index=hit_index,
            flight_dist=flight_dist,
            flight_steps=flight_steps,
            void_steps=void_steps,
            bend_deg=bend_deg,
        )

    def trace_single(
        self,
        source_idx: int,
        angle_rad: float,
        charge_time: float,
        omega: float | None = None,
        launch_time: float = 0.0,
        max_steps: int = 420,
        sample_every: int = 4,
    ) -> tuple[int, list[tuple[float, float]], float, float, float]:
        """Trace one trajectory with polyline points (for rendering and parity tests)."""
        src = self.planets[source_idx]
        if omega is None:
            omega = src.angular_speed
        dir_x, dir_y = math.cos(angle_rad), math.sin(angle_rad)
        src_x0, src_y0 = planet_orbit_pos(src, launch_time)
        src_vx0, src_vy0 = planet_orbit_vel(src, launch_time)
        surf_r = src.radius + HERO_SURFACE_CLEARANCE

        px = src_x0 + dir_x * surf_r
        py = src_y0 + dir_y * surf_r
        charge_ratio = calculate_charge_ratio(charge_time)
        jump_speed = calculate_jump_speed(charge_time)
        eff_speed = jump_speed * launch_boost_for_angle(src, angle_rad)

        surf_vx = (-dir_y) * (surf_r * omega) + src_vx0
        surf_vy = dir_x * (surf_r * omega) + src_vy0
        tang_x = surf_vx * (HERO_TANGENTIAL_FACTOR * charge_ratio)
        tang_y = surf_vy * (HERO_TANGENTIAL_FACTOR * charge_ratio)
        tlen = math.hypot(tang_x, tang_y)
        if tlen > HERO_TANGENTIAL_CAP:
            scale = HERO_TANGENTIAL_CAP / tlen
            tang_x *= scale
            tang_y *= scale
        vx = dir_x * eff_speed + tang_x
        vy = dir_y * eff_speed + tang_y
        v0_ang = math.atan2(vy, vx)

        points: list[tuple[float, float]] = [(px, py)]
        min_x, min_y, max_x, max_y = self.bounds
        cleared = False
        flight_dist = 0.0
        void_steps = 0
        hit = -1
        total_steps = 0

        for step in range(max_steps):
            t_step = launch_time + step * PHYSICS_STEP
            p_xs, p_ys = self._positions_at(t_step)
            ax = 0.0
            ay = 0.0
            in_any = False
            for i, planet in enumerate(self.planets):
                ox = float(p_xs[i]) - px
                oy = float(p_ys[i]) - py
                d = math.hypot(ox, oy)
                if 0.0 < d < planet.field_radius:
                    in_any = True
                    u = clamp((d - planet.radius) / max(planet.field_radius - planet.radius, 1e-6), 0.0, 1.0)
                    s = planet.gravity_strength * (1.0 - u * u * (3.0 - 2.0 * u))
                    sgn = -1.0 if planet.is_repulsor else 1.0
                    ax += (ox / d) * sgn * s
                    ay += (oy / d) * sgn * s
            vx += ax * PHYSICS_STEP
            vy += ay * PHYSICS_STEP
            px += vx * PHYSICS_STEP
            py += vy * PHYSICS_STEP
            flight_dist += math.hypot(vx, vy) * PHYSICS_STEP
            total_steps = step + 1
            if not in_any:
                void_steps += 1
            if step % sample_every == 0:
                points.append((px, py))

            if px < min_x or px > max_x or py < min_y or py > max_y:
                hit = -1
                break
            d_src = math.hypot(px - float(p_xs[source_idx]), py - float(p_ys[source_idx]))
            if not cleared and d_src > surf_r + 4.0:
                cleared = True
            if cleared and d_src <= surf_r:
                hit = source_idx
                break
            for i, planet in enumerate(self.planets):
                if i != source_idx and not planet.is_repulsor:
                    if math.hypot(px - float(p_xs[i]), py - float(p_ys[i])) <= planet.radius + HERO_SURFACE_CLEARANCE:
                        hit = i
                        break
            if hit != -1:
                break

        if points[-1] != (px, py):
            points.append((px, py))
        bend = abs(math.degrees(angle_diff(v0_ang, math.atan2(vy, vx))))
        void_ratio = void_steps / max(total_steps, 1)
        return hit, points, flight_dist, void_ratio, bend
