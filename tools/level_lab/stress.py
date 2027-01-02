from __future__ import annotations

import hashlib
import math
import os
import random
import time
from collections import deque
from concurrent.futures import ProcessPoolExecutor
from dataclasses import dataclass, field
from typing import Any

import numpy as np

from .analyzer import analyze_level
from .models import (
    HERO_MAX_CHARGE_TIME,
    HERO_MIN_JUMP_TIME,
    HERO_SURFACE_CLEARANCE,
    HERO_TANGENTIAL_CAP,
    HERO_TANGENTIAL_FACTOR,
    MAX_APPROACH_FLIGHT_TIME,
    MAX_VOID_FLIGHT_TIME,
    MIN_APPROACH_SPEED,
    PHYSICS_STEP,
    EdgeWindow,
    LevelSpec,
)
from .physics import (
    TAU,
    FastPhysicsWorld,
    angle_diff,
    calculate_charge_ratio,
    calculate_jump_speed,
    calculate_world_bounds,
    clamp,
    launch_boost_for_angle,
    planet_orbit_pos,
    planet_orbit_vel,
    planet_rotation_delta,
    planet_speed_at,
)

BOT_ARCHETYPES: tuple[str, ...] = (
    "speedrunner",
    "collector",
    "full_charge_cheeser",
    "cautious_explorer",
    "chaos_fuzzer",
)

HUMAN_BOT_ARCHETYPES: tuple[str, ...] = (
    "speedrunner",
    "collector",
    "cautious_explorer",
)

DEATH_CAUSES: tuple[str, ...] = (
    "oob",
    "void_timeout",
    "giant_trap_loop",
    "fragile_crumble",
    "overshoot",
)


@dataclass(frozen=True)
class PilotProfile:
    name: str
    angle_jitter_min_deg: float
    angle_jitter_max_deg: float
    charge_error_rel: float
    reaction_ms_min: float
    reaction_ms_max: float
    overhold_prob: float
    overhold_extra_min_s: float
    overhold_extra_max_s: float


PILOT_PROFILES: dict[str, PilotProfile] = {
    "novice": PilotProfile(
        name="novice",
        angle_jitter_min_deg=8.0,
        angle_jitter_max_deg=12.0,
        charge_error_rel=0.15,
        reaction_ms_min=150.0,
        reaction_ms_max=250.0,
        overhold_prob=0.22,
        overhold_extra_min_s=0.25,
        overhold_extra_max_s=0.55,
    ),
    "regular": PilotProfile(
        name="regular",
        angle_jitter_min_deg=4.0,
        angle_jitter_max_deg=6.0,
        charge_error_rel=0.07,
        reaction_ms_min=80.0,
        reaction_ms_max=130.0,
        overhold_prob=0.06,
        overhold_extra_min_s=0.12,
        overhold_extra_max_s=0.28,
    ),
    "expert": PilotProfile(
        name="expert",
        angle_jitter_min_deg=1.5,
        angle_jitter_max_deg=2.5,
        charge_error_rel=0.025,
        reaction_ms_min=30.0,
        reaction_ms_max=60.0,
        overhold_prob=0.01,
        overhold_extra_min_s=0.05,
        overhold_extra_max_s=0.12,
    ),
}

PILOT_NAMES: tuple[str, ...] = ("novice", "regular", "expert")


@dataclass(frozen=True)
class NavOption:
    target_idx: int
    angle_deg: float
    charge_time: float
    window_deg: float


@dataclass
class StressNavModel:
    name_to_idx: dict[str, int]
    start_idx: int
    finish_idx: int
    lantern_indices: tuple[int, ...]
    bounds: tuple[float, float, float, float]
    adj: dict[int, list[int]]
    dist_hops: dict[int, dict[int, int]]
    best_edges: dict[tuple[int, int], EdgeWindow]
    full_charge_opts: dict[tuple[int, int], NavOption]
    safe_opts: dict[tuple[int, int], NavOption]
    min_hops_theoretical: int


@dataclass(frozen=True)
class BotDecision:
    target_idx: int
    target_angle_rad: float
    charge_time: float
    chasing_lantern: bool = False
    is_chaos: bool = False


@dataclass(frozen=True)
class FlightOutcome:
    status: str  # "land", "self_land", "oob", "void_timeout"
    hit_idx: int
    land_angle_rad: float
    flight_time_s: float
    flight_dist_px: float
    overshot_target: bool


@dataclass
class RunResult:
    bot: str
    pilot: str
    won: bool
    lives_lost: int
    clear_time_s: float
    total_time_s: float
    hops: int
    shortcut_win: bool
    lanterns_lit: int
    lanterns_total: int
    lantern_deaths: int
    stuck_time_sec: float
    self_landing_loops: int
    frustrated: bool
    route: tuple[str, ...]
    deaths_by_planet: dict[str, int] = field(default_factory=dict)
    death_causes: dict[str, int] = field(default_factory=dict)
    failed_edges: dict[str, int] = field(default_factory=dict)
    deaths_by_planet_cause: dict[str, dict[str, int]] = field(default_factory=dict)


def _longest_circular_run_deg(mask: np.ndarray, step_deg: float) -> tuple[float, float]:
    n = len(mask)
    if n == 0 or not np.any(mask):
        return (0.0, 0.0)
    if np.all(mask):
        return (360.0, 0.0)
    doubled = np.concatenate([mask, mask])
    best_len = 0
    best_start = 0
    cur_len = 0
    cur_start = 0
    for i, flag in enumerate(doubled):
        if flag:
            if cur_len == 0:
                cur_start = i
            cur_len += 1
            if cur_len > best_len and cur_len <= n:
                best_len = cur_len
                best_start = cur_start
        else:
            cur_len = 0
    center_idx = (best_start + (best_len - 1) * 0.5) % n
    return (best_len * step_deg, center_idx * step_deg)


def build_nav_model(spec: LevelSpec, angle_step_deg: float = 3.0) -> StressNavModel:
    analysis = analyze_level(spec, angle_step_deg=angle_step_deg, trace_routes=False)
    planets = spec.planets
    name_to_idx = {p.name: i for i, p in enumerate(planets)}
    start_idx = name_to_idx[spec.start_planet]
    finish_idx = name_to_idx[spec.finish_planet]
    lantern_indices = tuple(name_to_idx[n] for n in spec.lantern_planets if n in name_to_idx)
    bounds = calculate_world_bounds(spec)

    best_edges: dict[tuple[int, int], EdgeWindow] = {}
    all_edges_by_src: dict[int, list[tuple[int, float, float]]] = {i: [] for i in range(len(planets))}
    for (s_name, t_name), edge in analysis.edges.items():
        si = name_to_idx[s_name]
        ti = name_to_idx[t_name]
        best_edges[(si, ti)] = edge
        if edge.window_deg >= 3.0:
            all_edges_by_src[si].append((ti, edge.window_deg, edge.flight_distance_px))

    # Build playable navigation graph: prefer >=9 deg & <=1550px, fallback >=6 deg & <=1700px, then >=6 deg, then >=3 deg
    adj: dict[int, list[int]] = {i: [] for i in range(len(planets))}
    for si in range(len(planets)):
        cands = all_edges_by_src.get(si, [])
        wide_near = [ti for ti, w, d in cands if w >= 9.0 and d <= 1550.0]
        if wide_near:
            adj[si] = wide_near
        else:
            med_near = [ti for ti, w, d in cands if w >= 6.0 and d <= 1700.0]
            if med_near:
                adj[si] = med_near
            else:
                med = [ti for ti, w, _ in cands if w >= 6.0]
                adj[si] = med if med else [ti for ti, _, _ in cands]

    def _compute_dist_hops(graph: dict[int, list[int]]) -> dict[int, dict[int, int]]:
        dh: dict[int, dict[int, int]] = {}
        for src_i in range(len(planets)):
            dmap = {src_i: 0}
            q: deque[int] = deque([src_i])
            while q:
                u = q.popleft()
                for v in graph.get(u, []):
                    if v not in dmap:
                        dmap[v] = dmap[u] + 1
                        q.append(v)
            dh[src_i] = dmap
        return dh

    # If finish or any lantern is unreachable on playable edges, selectively add relaxed edges
    dist_hops = _compute_dist_hops(adj)
    required_targets = [finish_idx, *lantern_indices]
    for min_w, max_d in ((6.0, 1750.0), (6.0, 99999.0), (3.0, 99999.0)):
        missing = [t for t in required_targets if dist_hops.get(start_idx, {}).get(t, 999) >= 999]
        if not missing:
            break
        added = False
        for si in range(len(planets)):
            for ti, w, d in all_edges_by_src.get(si, []):
                if w >= min_w and d <= max_d and ti not in adj[si]:
                    adj[si].append(ti)
                    added = True
        if added:
            dist_hops = _compute_dist_hops(adj)

    # Precompute full-charge and safe partial-charge options via FastPhysicsWorld
    world = FastPhysicsWorld(spec)
    step = max(angle_step_deg, 3.0)
    angles_deg = np.arange(0.0, 360.0, step, dtype=np.float64)
    angles_rad = np.deg2rad(angles_deg)
    num_a = len(angles_deg)
    safe_charges = (0.45, 0.75, 1.10)

    full_charge_opts: dict[tuple[int, int], NavOption] = {}
    safe_opts: dict[tuple[int, int], NavOption] = {}

    for si, src in enumerate(planets):
        if src.is_repulsor or si == finish_idx:
            continue
        # Full charge scan
        full_c = HERO_MAX_CHARGE_TIME if not src.is_fragile else max(0.35, src.crumble_time * 0.85)
        res_full = world.simulate_batch(si, angles_rad, np.full(num_a, full_c, dtype=np.float64))
        for ti in np.unique(res_full.hit_index):
            ti_int = int(ti)
            if ti_int < 0 or ti_int == si:
                continue
            win_deg, center_deg = _longest_circular_run_deg(res_full.hit_index == ti_int, step)
            if win_deg > 0.0:
                full_charge_opts[(si, ti_int)] = NavOption(
                    target_idx=ti_int,
                    angle_deg=center_deg,
                    charge_time=full_c,
                    window_deg=win_deg,
                )

        # Safe partial charge scan
        valid_safe = [c for c in safe_charges if not (src.is_fragile and c > max(0.35, src.crumble_time - 0.45))]
        if not valid_safe:
            valid_safe = [0.45]
        a_tiled = np.tile(angles_rad, len(valid_safe))
        c_tiled = np.repeat(np.array(valid_safe, dtype=np.float64), num_a)
        res_safe = world.simulate_batch(si, a_tiled, c_tiled)
        for ci, c_time in enumerate(valid_safe):
            hits = res_safe.hit_index[ci * num_a : (ci + 1) * num_a]
            for ti in np.unique(hits):
                ti_int = int(ti)
                if ti_int < 0 or ti_int == si:
                    continue
                win_deg, center_deg = _longest_circular_run_deg(hits == ti_int, step)
                if win_deg <= 0.0:
                    continue
                prev = safe_opts.get((si, ti_int))
                if prev is None or win_deg > prev.window_deg:
                    safe_opts[(si, ti_int)] = NavOption(
                        target_idx=ti_int,
                        angle_deg=center_deg,
                        charge_time=c_time,
                        window_deg=win_deg,
                    )

    min_hops_th = dist_hops.get(start_idx, {}).get(finish_idx, -1)
    return StressNavModel(
        name_to_idx=name_to_idx,
        start_idx=start_idx,
        finish_idx=finish_idx,
        lantern_indices=lantern_indices,
        bounds=bounds,
        adj=adj,
        dist_hops=dist_hops,
        best_edges=best_edges,
        full_charge_opts=full_charge_opts,
        safe_opts=safe_opts,
        min_hops_theoretical=min_hops_th,
    )


def _has_planet_ahead(
    px: float,
    py: float,
    vx: float,
    vy: float,
    p_xs: list[float],
    p_ys: list[float],
    spec: LevelSpec,
) -> bool:
    spd = math.hypot(vx, vy)
    if spd < MIN_APPROACH_SPEED:
        return False
    dx_u = vx / spd
    dy_u = vy / spd
    for i, planet in enumerate(spec.planets):
        if planet.is_repulsor:
            continue
        to_x = p_xs[i] - px
        to_y = p_ys[i] - py
        along = to_x * dx_u + to_y * dy_u
        if along <= 0.0:
            continue
        perp_sq = max(to_x * to_x + to_y * to_y - along * along, 0.0)
        rad_sq = planet.field_radius * planet.field_radius
        if perp_sq <= rad_sq:
            entry_d = max(along - math.sqrt(max(rad_sq - perp_sq, 0.0)), 0.0)
            if (entry_d / spd) <= MAX_APPROACH_FLIGHT_TIME:
                return True
    return False


def simulate_jump(
    spec: LevelSpec,
    bounds: tuple[float, float, float, float],
    source_idx: int,
    angle_rad: float,
    charge_time: float,
    omega: float,
    launch_time: float,
    intended_target_idx: int = -1,
    max_steps: int = 420,
) -> FlightOutcome:
    planets = spec.planets
    src = planets[source_idx]
    dir_x = math.cos(angle_rad)
    dir_y = math.sin(angle_rad)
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

    min_x, min_y, max_x, max_y = bounds
    any_moving = any(p.is_moving for p in planets)
    base_xs = [p.x for p in planets]
    base_ys = [p.y for p in planets]
    field_r_sq = [p.field_radius * p.field_radius for p in planets]
    land_r_sq = [(p.radius + HERO_SURFACE_CLEARANCE) ** 2 for p in planets]
    field_spans = [max(p.field_radius - p.radius, 1e-6) for p in planets]
    surf_r_sq = surf_r * surf_r
    surf_clear_sq = (surf_r + 4.0) ** 2

    cleared = False
    flight_dist = 0.0
    void_timer = 0.0

    # Track overshoot relative to intended target
    track_overshoot = intended_target_idx >= 0 and intended_target_idx != source_idx and charge_ratio >= 0.50
    min_tgt_dist = float("inf")
    passed_near = False
    overshot_flag = False
    tgt_thresh = planets[intended_target_idx].field_radius * 2.1 if track_overshoot else 0.0

    p_xs = base_xs
    p_ys = base_ys

    for step in range(max_steps):
        if any_moving:
            t_step = launch_time + step * PHYSICS_STEP
            p_xs = []
            p_ys = []
            for p in planets:
                ox_p, oy_p = planet_orbit_pos(p, t_step)
                p_xs.append(ox_p)
                p_ys.append(oy_p)

        ax = 0.0
        ay = 0.0
        in_any = False
        for i, p in enumerate(planets):
            ox = p_xs[i] - px
            oy = p_ys[i] - py
            d_sq = ox * ox + oy * oy
            if 0.0 < d_sq < field_r_sq[i]:
                in_any = True
                d = math.sqrt(d_sq)
                u = clamp((d - p.radius) / field_spans[i], 0.0, 1.0)
                s = p.gravity_strength * (1.0 - u * u * (3.0 - 2.0 * u))
                if p.is_repulsor:
                    s = -s
                inv_d = s / d
                ax += ox * inv_d
                ay += oy * inv_d

        vx += ax * PHYSICS_STEP
        vy += ay * PHYSICS_STEP
        px += vx * PHYSICS_STEP
        py += vy * PHYSICS_STEP
        flight_dist += math.hypot(vx, vy) * PHYSICS_STEP
        elapsed = (step + 1) * PHYSICS_STEP

        if track_overshoot:
            dtgt = math.hypot(px - p_xs[intended_target_idx], py - p_ys[intended_target_idx])
            if dtgt < min_tgt_dist:
                min_tgt_dist = dtgt
                if dtgt <= tgt_thresh:
                    passed_near = True
            elif passed_near and dtgt > min_tgt_dist + 80.0:
                overshot_flag = True

        if px < min_x or px > max_x or py < min_y or py > max_y:
            return FlightOutcome("oob", -1, 0.0, elapsed, flight_dist, overshot_flag)

        if step % 6 == 5:
            if not in_any:
                if _has_planet_ahead(px, py, vx, vy, p_xs, p_ys, spec):
                    void_timer = 0.0
                else:
                    void_timer += 6.0 * PHYSICS_STEP
                    if void_timer >= MAX_VOID_FLIGHT_TIME:
                        return FlightOutcome("void_timeout", -1, 0.0, elapsed, flight_dist, overshot_flag)
            else:
                void_timer = 0.0

        dx_src = px - p_xs[source_idx]
        dy_src = py - p_ys[source_idx]
        d_src_sq = dx_src * dx_src + dy_src * dy_src
        if not cleared and d_src_sq > surf_clear_sq:
            cleared = True
        if cleared and d_src_sq <= surf_r_sq:
            land_ang = math.atan2(py - p_ys[source_idx], px - p_xs[source_idx])
            return FlightOutcome("self_land", source_idx, land_ang, elapsed, flight_dist, False)

        for i, p in enumerate(planets):
            if i == source_idx or p.is_repulsor:
                continue
            dx_i = px - p_xs[i]
            dy_i = py - p_ys[i]
            if dx_i * dx_i + dy_i * dy_i <= land_r_sq[i]:
                land_ang = math.atan2(dy_i, dx_i)
                return FlightOutcome("land", i, land_ang, elapsed, flight_dist, False)

    return FlightOutcome("void_timeout", -1, 0.0, max_steps * PHYSICS_STEP, flight_dist, overshot_flag)


def _geom_angle_rad(spec: LevelSpec, src_idx: int, dst_idx: int, t_sim: float) -> float:
    sx, sy = planet_orbit_pos(spec.planets[src_idx], t_sim)
    tx, ty = planet_orbit_pos(spec.planets[dst_idx], t_sim)
    return math.atan2(ty - sy, tx - sx)


def _pick_neighbor_toward(
    cur_idx: int,
    goal_idx: int,
    nav: StressNavModel,
    rng: random.Random,
    prefer_safe: bool = False,
    spec: LevelSpec | None = None,
    prefer_playable: bool = True,
) -> int:
    nbrs = nav.adj.get(cur_idx, [])
    if not nbrs:
        return goal_idx
    if goal_idx in nbrs and not prefer_safe:
        direct_edge = nav.best_edges.get((cur_idx, goal_idx))
        if not prefer_playable or (direct_edge is not None and direct_edge.window_deg >= 9.0):
            return goal_idx

    best_score = float("inf")
    candidates: list[int] = []
    for n in nbrs:
        d = nav.dist_hops.get(n, {}).get(goal_idx, 999)
        score = float(d)
        edge = nav.best_edges.get((cur_idx, n))
        win = edge.window_deg if edge is not None else 3.0
        if prefer_playable:
            if win < 6.0:
                score += 4.0
            elif win < 9.0:
                score += 1.5
        if prefer_safe and spec is not None:
            np_spec = spec.planets[n]
            penalty = 0.0
            if np_spec.is_fragile:
                penalty += 0.6
            if np_spec.is_giant:
                penalty += 0.4
            if np_spec.is_reversing:
                penalty += 0.35
            if win < 12.0:
                penalty += (12.0 - win) * 0.45
            score += penalty - min(win, 30.0) * 0.02
        if score < best_score - 1e-6:
            best_score = score
            candidates = [n]
        elif abs(score - best_score) <= 1e-6:
            candidates.append(n)
    return rng.choice(candidates) if candidates else nbrs[0]


def decide_action(
    bot_name: str,
    cur_idx: int,
    t_sim: float,
    lit_lanterns: set[int],
    spec: LevelSpec,
    nav: StressNavModel,
    rng: random.Random,
) -> BotDecision:
    cur_p = spec.planets[cur_idx]
    finish_idx = nav.finish_idx
    nbrs = nav.adj.get(cur_idx, [])

    if bot_name == "speedrunner":
        tgt = _pick_neighbor_toward(cur_idx, finish_idx, nav, rng)
        edge = nav.best_edges.get((cur_idx, tgt))
        if edge is not None:
            return BotDecision(tgt, math.radians(edge.best_angle_deg), edge.best_charge_time)
        return BotDecision(tgt, _geom_angle_rad(spec, cur_idx, tgt, t_sim), 1.30)

    if bot_name == "collector":
        unlit = [
            li for li in nav.lantern_indices
            if li not in lit_lanterns and nav.dist_hops.get(cur_idx, {}).get(li, 999) < 999
        ]
        if unlit:
            best_l = min(unlit, key=lambda li: nav.dist_hops[cur_idx][li])
            tgt = _pick_neighbor_toward(cur_idx, best_l, nav, rng)
            edge = nav.best_edges.get((cur_idx, tgt))
            if edge is not None:
                return BotDecision(tgt, math.radians(edge.best_angle_deg), edge.best_charge_time, chasing_lantern=True)
            return BotDecision(tgt, _geom_angle_rad(spec, cur_idx, tgt, t_sim), 1.20, chasing_lantern=True)
        tgt = _pick_neighbor_toward(cur_idx, finish_idx, nav, rng)
        edge = nav.best_edges.get((cur_idx, tgt))
        if edge is not None:
            return BotDecision(tgt, math.radians(edge.best_angle_deg), edge.best_charge_time)
        return BotDecision(tgt, _geom_angle_rad(spec, cur_idx, tgt, t_sim), 1.30)

    if bot_name == "full_charge_cheeser":
        tgt = _pick_neighbor_toward(cur_idx, finish_idx, nav, rng, prefer_playable=False)
        # 92% full charge 95-100%, 8% slightly lower
        if rng.random() < 0.92:
            c_time = HERO_MAX_CHARGE_TIME * rng.uniform(0.95, 1.0)
        else:
            c_time = HERO_MAX_CHARGE_TIME * rng.uniform(0.78, 0.92)
        if cur_p.is_fragile:
            c_time = min(c_time, max(0.35, cur_p.crumble_time * 0.92))
        opt = nav.full_charge_opts.get((cur_idx, tgt))
        if opt is not None:
            ang = math.radians(opt.angle_deg)
        else:
            edge = nav.best_edges.get((cur_idx, tgt))
            ang = math.radians(edge.best_angle_deg) if edge is not None else _geom_angle_rad(spec, cur_idx, tgt, t_sim)
        return BotDecision(tgt, ang, c_time)

    if bot_name == "cautious_explorer":
        tgt = _pick_neighbor_toward(cur_idx, finish_idx, nav, rng, prefer_safe=True, spec=spec)
        safe = nav.safe_opts.get((cur_idx, tgt))
        if safe is not None:
            return BotDecision(tgt, math.radians(safe.angle_deg), safe.charge_time)
        edge = nav.best_edges.get((cur_idx, tgt))
        if edge is not None:
            c_time = min(edge.best_charge_time, 1.35) if edge.window_deg >= 8.0 else edge.best_charge_time
            return BotDecision(tgt, math.radians(edge.best_angle_deg), c_time)
        return BotDecision(tgt, _geom_angle_rad(spec, cur_idx, tgt, t_sim), 0.90)

    # chaos_fuzzer
    tgt = rng.choice(nbrs) if (nbrs and rng.random() < 0.8) else finish_idx
    edge = nav.best_edges.get((cur_idx, tgt))
    if edge is not None and rng.random() < 0.65:
        base_ang = math.radians(edge.best_angle_deg) + math.radians(rng.uniform(-18.0, 18.0))
    else:
        base_ang = rng.uniform(-math.pi, math.pi)

    roll = rng.random()
    if cur_p.is_fragile:
        c_time = cur_p.crumble_time * rng.uniform(0.82, 1.08)
    elif roll < 0.35:
        c_time = rng.uniform(HERO_MIN_JUMP_TIME, 0.45)
    elif roll < 0.70:
        c_time = rng.uniform(1.85, HERO_MAX_CHARGE_TIME)
    else:
        c_time = rng.uniform(0.50, 1.75)

    return BotDecision(tgt, base_ang, c_time, is_chaos=True)


def _advance_angle_with_wait(
    planet_idx: int,
    spec: LevelSpec,
    cur_angle_rad: float,
    target_angle_rad: float,
    t_sim: float,
    charge_time: float,
    reaction_s: float,
    is_chaos: bool,
) -> tuple[float, float, float]:
    """Wait on planet surface until rotation reaches target_angle_rad (plus reaction), return (release_ang, release_t, stay_time)."""
    p = spec.planets[planet_idx]
    # Sample rotation over up to 4.5s at 30 Hz to find release moment matching target_angle_rad
    dt = 1.0 / 30.0
    ang = cur_angle_rad
    t = t_sim

    # Chaos fuzzer on pendulum intentionally jumps near reversal
    if is_chaos and p.is_reversing:
        for step in range(90):
            om = planet_speed_at(p, t)
            if abs(om) < abs(p.angular_speed) * 0.35 and step * dt >= charge_time:
                return ang, t, step * dt
            ang += planet_rotation_delta(p, t, dt)
            t += dt

    best_t = t_sim + charge_time
    best_ang = cur_angle_rad + planet_rotation_delta(p, t_sim, charge_time)
    best_diff = float("inf")

    max_wait_steps = 135  # 4.5s
    min_wait_steps = max(1, int(math.ceil(charge_time / dt)))
    for step in range(1, max_wait_steps + 1):
        ang += planet_rotation_delta(p, t, dt)
        t += dt
        if step >= min_wait_steps:
            diff = abs(angle_diff(ang, target_angle_rad))
            if diff < best_diff:
                best_diff = diff
                best_ang = ang
                best_t = t
            if diff <= 0.09:  # ~5 deg
                break

    # Apply human reaction delay after aiming window
    final_ang = best_ang + planet_rotation_delta(p, best_t, reaction_s)
    final_t = best_t + reaction_s
    stay_time = final_t - t_sim
    return final_ang, final_t, stay_time


def _plan_dynamic_release(
    planet_idx: int,
    target_idx: int,
    spec: LevelSpec,
    bounds: tuple[float, float, float, float],
    cur_angle_rad: float,
    target_angle_rad: float,
    t_sim: float,
    nominal_charge: float,
    jitter_rad: float,
    charge_err: float,
    reaction_s: float,
    fragile_elapsed: float,
) -> tuple[float, float, float, float]:
    """Human-like timing on pendulums, moving orbits, and fragile ice."""
    src_p = spec.planets[planet_idx]
    tgt_p = spec.planets[target_idx]
    is_dynamic = src_p.is_reversing or src_p.is_moving or tgt_p.is_moving
    max_fragile_wait = max(0.05, src_p.crumble_time - fragile_elapsed - 0.18) if src_p.is_fragile else 999.0

    if not is_dynamic:
        eff_charge = clamp(nominal_charge * charge_err, HERO_MIN_JUMP_TIME, HERO_MAX_CHARGE_TIME)
        if src_p.is_fragile:
            eff_charge = min(eff_charge, max_fragile_wait)
        rel_ang, rel_t, stay_time = _advance_angle_with_wait(
            planet_idx, spec, cur_angle_rad, target_angle_rad + jitter_rad,
            t_sim, eff_charge, reaction_s, False,
        )
        return rel_ang, rel_t, stay_time, eff_charge

    if src_p.is_moving or tgt_p.is_moving:
        horizon = min(max(src_p.orbit_period, tgt_p.orbit_period, 6.0) + 1.0, 18.0)
        dt = 1.0 / 12.0
    else:
        horizon = 4.8
        dt = 1.0 / 20.0
    if src_p.is_fragile:
        horizon = min(horizon, max_fragile_wait)

    charge_cands: list[float] = [nominal_charge]
    for c in (0.75, 1.15):
        if all(abs(c - prev) > 0.20 for prev in charge_cands):
            charge_cands.append(c)
    charge_cands = charge_cands[:2]
    if src_p.is_fragile:
        charge_cands = [min(c, max_fragile_wait) for c in charge_cands]

    max_steps = max(1, int(math.ceil(horizon / dt)))
    ang = cur_angle_rad
    t = t_sim

    found_t = -1.0
    found_ang = cur_angle_rad
    found_c = nominal_charge
    min_fallback_wait = min(nominal_charge, horizon)
    fallback_t = t_sim + min_fallback_wait
    fallback_ang = cur_angle_rad + planet_rotation_delta(src_p, t_sim, min_fallback_wait)
    fallback_diff = float("inf")

    for step in range(1, max_steps + 1):
        ang += planet_rotation_delta(src_p, t, dt)
        t += dt
        elapsed_wait = step * dt
        if elapsed_wait < HERO_MIN_JUMP_TIME:
            continue

        sx, sy = planet_orbit_pos(src_p, t)
        tx, ty = planet_orbit_pos(tgt_p, t)
        dist = math.hypot(tx - sx, ty - sy)
        geom_ang = math.atan2(ty - sy, tx - sx)
        diff_geom = abs(angle_diff(ang, geom_ang))
        diff_aim = diff_geom if (src_p.is_moving or tgt_p.is_moving) else min(diff_geom, abs(angle_diff(ang, target_angle_rad)))

        if elapsed_wait >= min_fallback_wait and diff_aim < fallback_diff:
            fallback_diff = diff_aim
            fallback_t = t
            fallback_ang = ang

        if (src_p.is_moving or tgt_p.is_moving) and dist > 1700.0:
            continue
        if diff_aim > 0.36:
            continue

        omega_now = planet_speed_at(src_p, t)
        for c_cand in charge_cands:
            if elapsed_wait < c_cand:
                continue
            out = simulate_jump(
                spec, bounds, planet_idx, ang, c_cand, omega_now, t,
                intended_target_idx=target_idx, max_steps=280,
            )
            if out.status == "land" and out.hit_idx == target_idx:
                # Step +1 if still inside window to aim closer to center
                next_t = t + dt
                next_ang = ang + planet_rotation_delta(src_p, t, dt)
                if not src_p.is_fragile or (elapsed_wait + dt) <= max_fragile_wait:
                    out2 = simulate_jump(
                        spec, bounds, planet_idx, next_ang, c_cand, planet_speed_at(src_p, next_t), next_t,
                        intended_target_idx=target_idx, max_steps=280,
                    )
                    if out2.status == "land" and out2.hit_idx == target_idx:
                        found_t, found_ang, found_c = next_t, next_ang, c_cand
                        break
                found_t, found_ang, found_c = t, ang, c_cand
                break
        if found_t >= 0.0:
            break

    base_t = found_t if found_t >= 0.0 else fallback_t
    base_ang = found_ang if found_t >= 0.0 else fallback_ang
    base_c = found_c if found_t >= 0.0 else nominal_charge

    final_t = base_t + reaction_s
    final_ang = base_ang + jitter_rad + planet_rotation_delta(src_p, base_t, reaction_s)
    stay_time = final_t - t_sim
    eff_charge = clamp(base_c * charge_err, HERO_MIN_JUMP_TIME, HERO_MAX_CHARGE_TIME)
    if src_p.is_fragile:
        eff_charge = min(eff_charge, max_fragile_wait)
    if stay_time >= HERO_MIN_JUMP_TIME:
        eff_charge = min(eff_charge, stay_time)
    eff_charge = max(eff_charge, HERO_MIN_JUMP_TIME)
    return final_ang, final_t, stay_time, eff_charge


def simulate_run(
    spec: LevelSpec,
    nav: StressNavModel,
    bot_name: str,
    pilot_name: str,
    run_seed: int,
) -> RunResult:
    rng = random.Random(run_seed)
    pilot = PILOT_PROFILES[pilot_name]
    planets = spec.planets

    lives = 3
    checkpoint_idx = nav.start_idx
    checkpoint_angle = -math.pi / 2.0
    cur_idx = nav.start_idx
    cur_angle = -math.pi / 2.0
    t_sim = rng.uniform(0.0, 2.0)

    lit_lanterns: set[int] = set()
    deaths_by_planet: dict[str, int] = {}
    death_causes: dict[str, int] = {}
    failed_edges: dict[str, int] = {}
    deaths_by_planet_cause: dict[str, dict[str, int]] = {}
    lantern_deaths = 0
    stuck_time_sec = 0.0
    self_landing_loops = 0
    self_land_streak = 0
    consecutive_deaths_planet = 0
    last_death_planet_idx = -1
    fragile_elapsed = 0.0
    frustrated = False
    route_names: list[str] = [planets[cur_idx].name]

    hops = 0
    max_hops = 32
    max_sim_time = 150.0
    won = False

    def record_death(planet_idx: int, target_idx: int, cause: str, chasing_lantern: bool) -> None:
        nonlocal lives, cur_idx, cur_angle, self_land_streak, consecutive_deaths_planet, last_death_planet_idx, frustrated, lantern_deaths
        pname = planets[planet_idx].name
        tname = planets[target_idx].name if 0 <= target_idx < len(planets) else "?"
        edge_key = f"{pname} -> {tname}"
        deaths_by_planet[pname] = deaths_by_planet.get(pname, 0) + 1
        death_causes[cause] = death_causes.get(cause, 0) + 1
        failed_edges[edge_key] = failed_edges.get(edge_key, 0) + 1
        p_causes = deaths_by_planet_cause.setdefault(pname, {})
        p_causes[cause] = p_causes.get(cause, 0) + 1
        if chasing_lantern:
            lantern_deaths += 1
        if planet_idx == last_death_planet_idx:
            consecutive_deaths_planet += 1
        else:
            last_death_planet_idx = planet_idx
            consecutive_deaths_planet = 1
        if consecutive_deaths_planet >= 2:
            frustrated = True
        lives -= 1
        self_land_streak = 0
        fragile_elapsed = 0.0
        if lives > 0:
            cur_idx = checkpoint_idx
            cur_angle = checkpoint_angle

    while lives > 0 and hops < max_hops and t_sim < max_sim_time:
        cur_p = planets[cur_idx]
        decision = decide_action(bot_name, cur_idx, t_sim, lit_lanterns, spec, nav, rng)

        # Pilot errors: angle jitter, charge error, reaction delay, overhold risk
        jitter_mag = rng.uniform(pilot.angle_jitter_min_deg, pilot.angle_jitter_max_deg)
        jitter_rad = math.radians(rng.choice((-1.0, 1.0)) * jitter_mag)
        charge_err = 1.0 + rng.uniform(-pilot.charge_error_rel, pilot.charge_error_rel)
        reaction_s = rng.uniform(pilot.reaction_ms_min, pilot.reaction_ms_max) / 1000.0
        if (cur_p.is_fragile or cur_p.is_reversing) and rng.random() < pilot.overhold_prob:
            reaction_s += rng.uniform(pilot.overhold_extra_min_s, pilot.overhold_extra_max_s)

        if decision.is_chaos or bot_name == "full_charge_cheeser":
            eff_charge = clamp(decision.charge_time * charge_err, HERO_MIN_JUMP_TIME, HERO_MAX_CHARGE_TIME)
            release_ang, release_t, stay_time = _advance_angle_with_wait(
                cur_idx,
                spec,
                cur_angle,
                decision.target_angle_rad + jitter_rad,
                t_sim,
                eff_charge,
                reaction_s,
                decision.is_chaos,
            )
        else:
            release_ang, release_t, stay_time, eff_charge = _plan_dynamic_release(
                cur_idx,
                decision.target_idx,
                spec,
                nav.bounds,
                cur_angle,
                decision.target_angle_rad,
                t_sim,
                decision.charge_time,
                jitter_rad,
                charge_err,
                reaction_s,
                fragile_elapsed,
            )

        # Fragile crumble check before takeoff (cumulative across self-landings on same planet)
        if cur_p.is_fragile and (fragile_elapsed + stay_time) > cur_p.crumble_time:
            rem_crumble = max(0.0, cur_p.crumble_time - fragile_elapsed)
            t_sim += rem_crumble
            stuck_time_sec += rem_crumble
            record_death(cur_idx, decision.target_idx, "fragile_crumble", decision.chasing_lantern)
            continue
        if cur_p.is_fragile:
            fragile_elapsed += stay_time

        t_sim = release_t
        omega_launch = planet_speed_at(cur_p, release_t)
        outcome = simulate_jump(
            spec,
            nav.bounds,
            cur_idx,
            release_ang,
            eff_charge,
            omega_launch,
            release_t,
            intended_target_idx=decision.target_idx,
        )
        t_sim += outcome.flight_time_s
        hops += 1

        if outcome.status == "land":
            hit_idx = outcome.hit_idx
            hit_p = planets[hit_idx]
            cur_idx = hit_idx
            cur_angle = outcome.land_angle_rad
            self_land_streak = 0
            fragile_elapsed = 0.0
            consecutive_deaths_planet = 0
            last_death_planet_idx = -1
            if not route_names or route_names[-1] != hit_p.name:
                route_names.append(hit_p.name)

            if not hit_p.is_fragile and not hit_p.is_moving:
                checkpoint_idx = hit_idx
                checkpoint_angle = outcome.land_angle_rad

            if hit_idx in nav.lantern_indices:
                lit_lanterns.add(hit_idx)

            if hit_idx == nav.finish_idx:
                won = True
                break

        elif outcome.status == "self_land":
            self_landing_loops += 1
            self_land_streak += 1
            stuck_time_sec += stay_time + outcome.flight_time_s
            cur_angle = outcome.land_angle_rad
            if cur_p.is_giant and self_land_streak >= 3:
                record_death(cur_idx, decision.target_idx, "giant_trap_loop", decision.chasing_lantern)

        else:
            cause = "overshoot" if outcome.overshot_target else outcome.status
            record_death(cur_idx, decision.target_idx, cause, decision.chasing_lantern)

    if not won and lives > 0 and (hops >= max_hops or t_sim >= max_sim_time):
        stuck_time_sec += 5.0

    shortcut_win = won and hops <= 2
    return RunResult(
        bot=bot_name,
        pilot=pilot_name,
        won=won,
        lives_lost=3 - max(lives, 0),
        clear_time_s=t_sim if won else 0.0,
        total_time_s=t_sim,
        hops=hops,
        shortcut_win=shortcut_win,
        lanterns_lit=len(lit_lanterns),
        lanterns_total=len(nav.lantern_indices),
        lantern_deaths=lantern_deaths,
        stuck_time_sec=stuck_time_sec,
        self_landing_loops=self_landing_loops,
        frustrated=frustrated,
        route=tuple(route_names),
        deaths_by_planet=deaths_by_planet,
        death_causes=death_causes,
        failed_edges=failed_edges,
        deaths_by_planet_cause=deaths_by_planet_cause,
    )


_WORKER_SPEC: LevelSpec | None = None
_WORKER_NAV: StressNavModel | None = None


def _init_worker(spec: LevelSpec, nav: StressNavModel) -> None:
    global _WORKER_SPEC, _WORKER_NAV
    _WORKER_SPEC = spec
    _WORKER_NAV = nav


def _run_chunk(tasks: list[tuple[str, str, int]]) -> list[RunResult]:
    assert _WORKER_SPEC is not None and _WORKER_NAV is not None
    return [simulate_run(_WORKER_SPEC, _WORKER_NAV, bot, pilot, rseed) for bot, pilot, rseed in tasks]


def _derive_run_seed(master_seed: int, run_idx: int) -> int:
    digest = hashlib.blake2b(f"{master_seed}:{run_idx}".encode("ascii"), digest_size=8).digest()
    return int.from_bytes(digest, "little")


def _build_alerts(report: dict[str, Any]) -> list[dict[str, str]]:
    alerts: list[dict[str, str]] = []
    winrate = report["winrate"]
    human_pilots = report.get("human_pilot_winrates", {})
    expert_human_wr = human_pilots.get("expert", report["pilot_winrates"].get("expert", 0.0))
    novice_human_wr = human_pilots.get("novice", report["pilot_winrates"].get("novice", 0.0))
    cheese_wr = report["cheese_winrate"]
    frust = report["frustration_index"]
    shortcut = report["shortcut_rate"]
    lantern_cost = report["lantern_death_cost"]
    causes = report["death_causes"]

    if winrate < 0.35:
        alerts.append({"severity": "high", "code": "LOW_OVERALL_WINRATE", "message": f"Overall winrate is low ({winrate:.1%})"})
    if expert_human_wr < 0.70:
        alerts.append({"severity": "high", "code": "EXPERT_STRUGGLING", "message": f"Human-like expert bots only win {expert_human_wr:.1%} of runs"})
    if novice_human_wr < 0.15 and expert_human_wr >= 0.65:
        alerts.append({"severity": "medium", "code": "NOVICE_WALL", "message": f"Steep difficulty cliff: novice={novice_human_wr:.1%} vs expert={expert_human_wr:.1%}"})
    if cheese_wr >= 0.65:
        alerts.append({"severity": "high", "code": "FULL_CHARGE_CHEESE", "message": f"FullChargeCheeser wins {cheese_wr:.1%} — partial charge dosing is bypassed"})
    if shortcut >= 0.05:
        alerts.append({"severity": "high", "code": "SHORTCUT_DETECTED", "message": f"Bots finished in <=2 hops in {shortcut:.1%} of runs"})
    if frust >= 0.25:
        alerts.append({"severity": "medium", "code": "HIGH_FRUSTRATION", "message": f"Frustration index is {frust:.1%} (2+ consecutive deaths on same planet)"})
    if report["death_hotspots"]:
        top_planet, top_share = next(iter(report["death_hotspots"].items()))
        if top_share >= 0.45:
            alerts.append({"severity": "medium", "code": "DEATH_HOTSPOT", "message": f"Planet '{top_planet}' accounts for {top_share:.1%} of all deaths"})
    if (
        report.get("human_total_deaths", 0) >= 10
        and report.get("human_winrate", 0.0) < 0.90
        and report.get("human_edge_failures")
    ):
        top_edge, top_edge_share = next(iter(report["human_edge_failures"].items()))
        if top_edge_share >= 0.35:
            alerts.append({"severity": "medium", "code": "BOTTLENECK_EDGE", "message": f"Human transition '{top_edge}' accounts for {top_edge_share:.1%} of human bot deaths"})
    if causes.get("giant_trap_loop", 0.0) >= 0.15:
        alerts.append({"severity": "medium", "code": "GIANT_TRAP_DEATHS", "message": f"Giant trap loops cause {causes['giant_trap_loop']:.1%} of deaths"})
    if lantern_cost >= 0.8:
        alerts.append({"severity": "low", "code": "EXPENSIVE_LANTERNS", "message": f"Lantern chasing costs {lantern_cost:.2f} deaths per collector run"})
    return alerts


def aggregate_results(
    spec: LevelSpec,
    nav: StressNavModel,
    results: list[RunResult],
    runs: int,
    seed: int,
    workers: int,
    elapsed_s: float,
) -> dict[str, Any]:
    total = max(len(results), 1)
    wins = sum(1 for r in results if r.won)
    winrate = wins / total
    avg_lives_lost = sum(r.lives_lost for r in results) / total

    clear_times = [r.clear_time_s for r in results if r.won and r.clear_time_s > 0.0]
    median_clear = float(np.median(clear_times)) if clear_times else 0.0
    p90_clear = float(np.percentile(clear_times, 90)) if clear_times else 0.0

    # Pilot x Bot matrix
    matrix: dict[str, dict[str, float]] = {}
    pilot_winrates: dict[str, float] = {}
    human_pilot_winrates: dict[str, float] = {}
    bot_winrates: dict[str, float] = {}
    for p_name in PILOT_NAMES:
        p_runs = [r for r in results if r.pilot == p_name]
        pilot_winrates[p_name] = round(sum(1 for r in p_runs if r.won) / max(len(p_runs), 1), 4)
        hp_runs = [r for r in p_runs if r.bot in HUMAN_BOT_ARCHETYPES]
        human_pilot_winrates[p_name] = round(sum(1 for r in hp_runs if r.won) / max(len(hp_runs), 1), 4)
        matrix[p_name] = {}
        for b_name in BOT_ARCHETYPES:
            cell = [r for r in p_runs if r.bot == b_name]
            matrix[p_name][b_name] = round(sum(1 for r in cell if r.won) / max(len(cell), 1), 4)

    human_reg_exp = [r for r in results if r.pilot in ("regular", "expert") and r.bot in HUMAN_BOT_ARCHETYPES]
    human_winrate = round(sum(1 for r in human_reg_exp if r.won) / max(len(human_reg_exp), 1), 4)

    for b_name in BOT_ARCHETYPES:
        b_runs = [r for r in results if r.bot == b_name]
        bot_winrates[b_name] = round(sum(1 for r in b_runs if r.won) / max(len(b_runs), 1), 4)

    # Death hotspots, causes, failed edges & per-planet diagnostics
    planet_deaths: dict[str, int] = {}
    cause_counts: dict[str, int] = {c: 0 for c in DEATH_CAUSES}
    edge_counts: dict[str, int] = {}
    human_edge_counts: dict[str, int] = {}
    planet_cause_counts: dict[str, dict[str, int]] = {}
    total_deaths = 0
    human_total_deaths = 0
    for r in results:
        is_human = r.bot in HUMAN_BOT_ARCHETYPES
        for pname, cnt in r.deaths_by_planet.items():
            planet_deaths[pname] = planet_deaths.get(pname, 0) + cnt
            total_deaths += cnt
            if is_human:
                human_total_deaths += cnt
        for c, cnt in r.death_causes.items():
            cause_counts[c] = cause_counts.get(c, 0) + cnt
        for ekey, cnt in r.failed_edges.items():
            edge_counts[ekey] = edge_counts.get(ekey, 0) + cnt
            if is_human:
                human_edge_counts[ekey] = human_edge_counts.get(ekey, 0) + cnt
        for pname, cmap in r.deaths_by_planet_cause.items():
            dst_map = planet_cause_counts.setdefault(pname, {})
            for c, cnt in cmap.items():
                dst_map[c] = dst_map.get(c, 0) + cnt

    death_hotspots = {
        k: round(v / max(total_deaths, 1), 4)
        for k, v in sorted(planet_deaths.items(), key=lambda item: (-item[1], item[0]))
    }
    death_causes = {
        c: round(cause_counts.get(c, 0) / max(total_deaths, 1), 4)
        for c in DEATH_CAUSES
    }
    edge_failures = {
        k: round(v / max(total_deaths, 1), 4)
        for k, v in sorted(edge_counts.items(), key=lambda item: (-item[1], item[0]))[:8]
    }
    human_edge_failures = {
        k: round(v / max(human_total_deaths, 1), 4)
        for k, v in sorted(human_edge_counts.items(), key=lambda item: (-item[1], item[0]))[:8]
    }
    planet_diagnostics = {
        pname: {
            "share": round(cnt / max(total_deaths, 1), 4),
            "total": cnt,
            "causes": {
                c: round(cc / max(cnt, 1), 4)
                for c, cc in sorted(planet_cause_counts.get(pname, {}).items(), key=lambda item: (-item[1], item[0]))
            },
        }
        for pname, cnt in sorted(planet_deaths.items(), key=lambda item: (-item[1], item[0]))
    }

    # Route usage share
    route_counts: dict[str, int] = {}
    for r in results:
        if r.won:
            key = " -> ".join(r.route)
            route_counts[key] = route_counts.get(key, 0) + 1
    total_won_routes = max(sum(route_counts.values()), 1)
    route_usage_share = {
        k: round(v / total_won_routes, 4)
        for k, v in sorted(route_counts.items(), key=lambda item: (-item[1], item[0]))[:8]
    }

    collector_runs = [r for r in results if r.bot == "collector"]
    if nav.lantern_indices and collector_runs:
        lantern_collection_rate = sum(r.lanterns_lit / max(r.lanterns_total, 1) for r in collector_runs) / len(collector_runs)
        lantern_death_cost = sum(r.lantern_deaths for r in collector_runs) / len(collector_runs)
    else:
        lantern_collection_rate = 0.0
        lantern_death_cost = 0.0

    report: dict[str, Any] = {
        "level_name": spec.name,
        "design_id": spec.design_id,
        "level_number": spec.level_number,
        "runs": runs,
        "seed": seed,
        "workers": workers,
        "elapsed_seconds": round(elapsed_s, 3),
        "runs_per_second": round(runs / max(elapsed_s, 1e-6), 1),
        "min_hops_theoretical": nav.min_hops_theoretical,
        "winrate": round(winrate, 4),
        "human_winrate": human_winrate,
        "pilot_winrates": pilot_winrates,
        "human_pilot_winrates": human_pilot_winrates,
        "bot_winrates": bot_winrates,
        "pilot_bot_matrix": matrix,
        "avg_lives_lost": round(avg_lives_lost, 3),
        "median_clear_time_s": round(median_clear, 2),
        "p90_clear_time_s": round(p90_clear, 2),
        "total_deaths": total_deaths,
        "human_total_deaths": human_total_deaths,
        "death_hotspots": death_hotspots,
        "death_causes": death_causes,
        "edge_failures": edge_failures,
        "human_edge_failures": human_edge_failures,
        "planet_diagnostics": planet_diagnostics,
        "avg_stuck_time_sec": round(sum(r.stuck_time_sec for r in results) / total, 3),
        "avg_self_landing_loops": round(sum(r.self_landing_loops for r in results) / total, 3),
        "frustration_index": round(sum(1 for r in results if r.frustrated) / total, 4),
        "cheese_winrate": bot_winrates.get("full_charge_cheeser", 0.0),
        "route_usage_share": route_usage_share,
        "lantern_collection_rate": round(lantern_collection_rate, 4),
        "lantern_death_cost": round(lantern_death_cost, 3),
        "shortcut_rate": round(sum(1 for r in results if r.shortcut_win) / total, 4),
    }
    report["alerts"] = _build_alerts(report)
    return report


def run_stress_suite(
    spec: LevelSpec,
    runs: int = 1000,
    seed: int = 20261227,
    workers: int = 4,
    angle_step_deg: float = 3.0,
) -> dict[str, Any]:
    if runs <= 0:
        raise ValueError("runs must be >= 1")
    t0 = time.monotonic()
    nav = build_nav_model(spec, angle_step_deg=angle_step_deg)

    combos = [(b, p) for p in PILOT_NAMES for b in BOT_ARCHETYPES]
    tasks: list[tuple[str, str, int]] = []
    for i in range(runs):
        bot_name, pilot_name = combos[i % len(combos)]
        tasks.append((bot_name, pilot_name, _derive_run_seed(seed, i)))

    eff_workers = max(1, min(workers, os.cpu_count() or 1))
    if eff_workers == 1 or runs < 64:
        results = [simulate_run(spec, nav, b, p, s) for b, p, s in tasks]
    else:
        chunk_size = max(16, (runs + eff_workers * 4 - 1) // (eff_workers * 4))
        chunks = [tasks[i : i + chunk_size] for i in range(0, len(tasks), chunk_size)]
        results = []
        with ProcessPoolExecutor(max_workers=eff_workers, initializer=_init_worker, initargs=(spec, nav)) as pool:
            for chunk_res in pool.map(_run_chunk, chunks):
                results.extend(chunk_res)

    elapsed_s = time.monotonic() - t0
    return aggregate_results(spec, nav, results, runs=runs, seed=seed, workers=eff_workers, elapsed_s=elapsed_s)


def compare_stress_reports(report_a: dict[str, Any], report_b: dict[str, Any]) -> dict[str, Any]:
    scalar_keys = (
        "winrate",
        "avg_lives_lost",
        "median_clear_time_s",
        "p90_clear_time_s",
        "avg_stuck_time_sec",
        "avg_self_landing_loops",
        "frustration_index",
        "cheese_winrate",
        "lantern_collection_rate",
        "lantern_death_cost",
        "shortcut_rate",
    )
    deltas: dict[str, dict[str, float]] = {}
    for k in scalar_keys:
        va = float(report_a.get(k, 0.0))
        vb = float(report_b.get(k, 0.0))
        deltas[k] = {"a": round(va, 4), "b": round(vb, 4), "delta": round(vb - va, 4)}

    matrix_delta: dict[str, dict[str, float]] = {}
    for p_name in PILOT_NAMES:
        matrix_delta[p_name] = {}
        for b_name in BOT_ARCHETYPES:
            va = float(report_a.get("pilot_bot_matrix", {}).get(p_name, {}).get(b_name, 0.0))
            vb = float(report_b.get("pilot_bot_matrix", {}).get(p_name, {}).get(b_name, 0.0))
            matrix_delta[p_name][b_name] = round(vb - va, 4)

    codes_a = {a["code"] for a in report_a.get("alerts", [])}
    codes_b = {a["code"] for a in report_b.get("alerts", [])}
    return {
        "a_name": report_a.get("level_name", "A"),
        "b_name": report_b.get("level_name", "B"),
        "runs": report_a.get("runs", 0),
        "seed": report_a.get("seed", 0),
        "deltas": deltas,
        "pilot_bot_matrix_delta": matrix_delta,
        "resolved_alerts": sorted(codes_a - codes_b),
        "new_alerts": sorted(codes_b - codes_a),
        "persistent_alerts": sorted(codes_a & codes_b),
    }


def format_stress_markdown(report: dict[str, Any]) -> str:
    lines: list[str] = [
        f"# Stress Lab Report: {report['level_name']} ({report['design_id']})",
        "",
        f"- **Runs:** {report['runs']} | **Seed:** `{report['seed']}` | **Workers:** {report['workers']} | **Elapsed:** {report['elapsed_seconds']}s ({report['runs_per_second']} runs/s)",
        f"- **Winrate:** {report['winrate']:.1%} | **Avg lives lost:** {report['avg_lives_lost']:.2f} | **Clear time:** median {report['median_clear_time_s']:.2f}s, p90 {report['p90_clear_time_s']:.2f}s",
        f"- **Frustration index:** {report['frustration_index']:.1%} | **Cheese winrate:** {report['cheese_winrate']:.1%} | **Shortcut rate:** {report['shortcut_rate']:.1%}",
        f"- **Stuck time avg:** {report['avg_stuck_time_sec']:.2f}s | **Self-landing loops avg:** {report['avg_self_landing_loops']:.2f}",
        f"- **Lanterns (Collector):** {report['lantern_collection_rate']:.1%} collected, {report['lantern_death_cost']:.2f} deaths/run",
        "",
        "## Pilot × Bot Winrate Matrix",
        "",
        "| Pilot | " + " | ".join(BOT_ARCHETYPES) + " | Overall |",
        "|---|" + "|".join("---" for _ in BOT_ARCHETYPES) + "|---|",
    ]
    mat = report["pilot_bot_matrix"]
    hpw = report.get("human_pilot_winrates", {})
    for p_name in PILOT_NAMES:
        row = [f"{mat[p_name][b]:.1%}" for b in BOT_ARCHETYPES]
        h_str = f" (human {hpw.get(p_name, 0.0):.1%})" if hpw else ""
        lines.append(f"| {p_name} | " + " | ".join(row) + f" | {report['pilot_winrates'][p_name]:.1%}{h_str} |")

    if report.get("human_edge_failures"):
        lines.extend(["", "## Top Human Failing Transitions", ""])
        for edge_str, share in report["human_edge_failures"].items():
            lines.append(f"- `{share:.1%}`: {edge_str}")
    elif report.get("edge_failures"):
        lines.extend(["", "## Top Failing Transitions", ""])
        for edge_str, share in report["edge_failures"].items():
            lines.append(f"- `{share:.1%}`: {edge_str}")

    lines.extend(["", "## Death Causes & Hotspots", ""])
    lines.append("| Cause | Share | | Planet Hotspot | Share |")
    lines.append("|---|---|---|---|---|")
    causes_items = list(report["death_causes"].items())
    hotspot_items = list(report["death_hotspots"].items())[:len(causes_items)]
    for i in range(max(len(causes_items), len(hotspot_items))):
        c_str = f"{causes_items[i][0]} | {causes_items[i][1]:.1%}" if i < len(causes_items) else " | "
        h_str = f"{hotspot_items[i][0]} | {hotspot_items[i][1]:.1%}" if i < len(hotspot_items) else " | "
        lines.append(f"| {c_str} | | {h_str} |")

    if report["route_usage_share"]:
        lines.extend(["", "## Route Usage Share", ""])
        for route_str, share in report["route_usage_share"].items():
            lines.append(f"- `{share:.1%}`: {route_str}")

    lines.extend(["", "## Diagnostics / Alerts", ""])
    if report["alerts"]:
        for al in report["alerts"]:
            lines.append(f"- **[{al['severity'].upper()}] {al['code']}:** {al['message']}")
    else:
        lines.append("- No critical issues detected.")
    return "\n".join(lines) + "\n"


def format_compare_markdown(comp: dict[str, Any]) -> str:
    lines: list[str] = [
        f"# Counterfactual A/B Comparison: `{comp['a_name']}` vs `{comp['b_name']}`",
        "",
        f"- **Runs:** {comp['runs']} | **Seed:** `{comp['seed']}`",
        "",
        "| Metric | A | B | Delta (B - A) |",
        "|---|---|---|---|",
    ]
    for k, d in comp["deltas"].items():
        lines.append(f"| `{k}` | {d['a']:.4f} | {d['b']:.4f} | {d['delta']:+.4f} |")

    lines.extend([
        "",
        "## Pilot × Bot Delta (B - A)",
        "",
        "| Pilot | " + " | ".join(BOT_ARCHETYPES) + " |",
        "|---|" + "|".join("---" for _ in BOT_ARCHETYPES) + "|",
    ])
    for p_name in PILOT_NAMES:
        row = [f"{comp['pilot_bot_matrix_delta'][p_name][b]:+.1%}" for b in BOT_ARCHETYPES]
        lines.append(f"| {p_name} | " + " | ".join(row) + " |")

    lines.extend([
        "",
        "## Alert Changes",
        "",
        f"- **Resolved:** {', '.join(comp['resolved_alerts']) if comp['resolved_alerts'] else 'none'}",
        f"- **New:** {', '.join(comp['new_alerts']) if comp['new_alerts'] else 'none'}",
        f"- **Persistent:** {', '.join(comp['persistent_alerts']) if comp['persistent_alerts'] else 'none'}",
    ])
    return "\n".join(lines) + "\n"
