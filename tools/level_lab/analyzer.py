from __future__ import annotations

import math
from collections import deque
from dataclasses import dataclass, field
from typing import Any

import numpy as np

from .models import (
    CAMERA_CHARGE_ZOOM,
    CAMERA_GROUND_WORLD_BIAS,
    CAMERA_MAX_GROUND_WORLD_PULL,
    HERO_MAX_CHARGE_TIME,
    VIEWPORT_HEIGHT,
    VIEWPORT_WIDTH,
    EdgeWindow,
    LevelSpec,
    PlanetSpec,
)
from .physics import (
    FastPhysicsWorld,
    angle_diff,
    calculate_charge_ratio,
    calculate_world_bounds,
    min_surface_clearance,
    planet_orbit_pos,
    planet_rotation_delta,
    planet_speed_at,
)

CHARGE_GRID = (0.45, 0.75, 1.10, 1.50, 2.05)


def _longest_circular_run(mask: np.ndarray, step_deg: float) -> tuple[float, float]:
    """Return (window_deg, center_deg) for the longest True run on a circular degree grid."""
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


def _omega_samples(planet: PlanetSpec) -> list[float]:
    if not planet.is_reversing:
        return [planet.angular_speed]
    base = planet.angular_speed
    return [base, 0.0, -0.5 * base]


def _camera_rect_for_planet(
    planet: PlanetSpec,
    bounds: tuple[float, float, float, float],
    zoom: float = CAMERA_CHARGE_ZOOM,
) -> tuple[float, float, float, float]:
    world_cx = 0.5 * (bounds[0] + bounds[2])
    world_cy = 0.5 * (bounds[1] + bounds[3])
    px, py = planet.x, planet.y
    pull_x = (world_cx - px) * CAMERA_GROUND_WORLD_BIAS
    pull_y = (world_cy - py) * CAMERA_GROUND_WORLD_BIAS
    plen = math.hypot(pull_x, pull_y)
    if plen > CAMERA_MAX_GROUND_WORLD_PULL:
        scale = CAMERA_MAX_GROUND_WORLD_PULL / plen
        pull_x *= scale
        pull_y *= scale
    cx = px + pull_x
    cy = py + pull_y
    half_w = VIEWPORT_WIDTH / (2.0 * zoom)
    half_h = VIEWPORT_HEIGHT / (2.0 * zoom)
    return (cx - half_w, cy - half_h, cx + half_w, cy + half_h)


def _circle_intersects_rect(cx: float, cy: float, r: float, rect: tuple[float, float, float, float]) -> bool:
    clamped_x = max(rect[0], min(cx, rect[2]))
    clamped_y = max(rect[1], min(cy, rect[3]))
    return math.hypot(cx - clamped_x, cy - clamped_y) <= r


@dataclass
class AnalysisResult:
    spec: LevelSpec
    edges: dict[tuple[str, str], EdgeWindow]
    routes: list[list[str]]
    metrics: dict[str, Any]
    issues: list[str]
    quality_score: float
    passed_hard_gates: bool
    fingerprint: dict[str, Any] = field(default_factory=dict)

    def to_report_dict(self) -> dict[str, Any]:
        return {
            "name": self.spec.name,
            "design_id": self.spec.design_id,
            "level_number": self.spec.level_number,
            "macro_shape": self.spec.macro_shape,
            "passed_hard_gates": self.passed_hard_gates,
            "quality_score": round(self.quality_score, 2),
            "issues": list(self.issues),
            "metrics": self.metrics,
            "routes": self.routes[:4],
            "critical_edges": [
                self.edges[(a, b)].to_summary_dict()
                for route in self.routes[:2]
                for a, b in zip(route, route[1:])
                if (a, b) in self.edges
            ],
            "fingerprint": self.fingerprint,
        }


def analyze_level(
    spec: LevelSpec,
    angle_step_deg: float = 3.0,
    charge_grid: tuple[float, ...] = CHARGE_GRID,
    trace_routes: bool = True,
) -> AnalysisResult:
    spec.assign_archetype_textures()
    issues: list[str] = []
    schema_errors = spec.validate()
    if schema_errors:
        issues.extend(f"SCHEMA: {e}" for e in schema_errors)
        return AnalysisResult(
            spec=spec,
            edges={},
            routes=[],
            metrics={"schema_errors": schema_errors},
            issues=issues,
            quality_score=0.0,
            passed_hard_gates=False,
        )

    world = FastPhysicsWorld(spec)
    planets = spec.planets
    n = len(planets)
    name_to_idx = {p.name: i for i, p in enumerate(planets)}
    bounds = world.bounds

    # 1. Surface clearance & bounds & field overlap
    min_clear = float("inf")
    clear_violations: list[str] = []
    overlap_pairs = 0
    total_pairs = 0
    for i in range(n):
        for j in range(i + 1, n):
            total_pairs += 1
            c = min_surface_clearance(planets[i], planets[j])
            min_clear = min(min_clear, c)
            if c <= 150.0:
                clear_violations.append(f"{planets[i].name}-{planets[j].name} ({c:.0f}px)")
            dist = math.hypot(planets[i].x - planets[j].x, planets[i].y - planets[j].y)
            if dist < planets[i].field_radius + planets[j].field_radius:
                overlap_pairs += 1

    fields_in_bounds = True
    for p in planets:
        if (
            p.x - p.field_radius < bounds[0]
            or p.x + p.field_radius > bounds[2]
            or p.y - p.field_radius < bounds[1]
            or p.y + p.field_radius > bounds[3]
        ):
            fields_in_bounds = False

    # 2. Build Reachability Graph via vectorized sweeps
    angles_deg = np.arange(0.0, 360.0, angle_step_deg, dtype=np.float64)
    angles_rad = np.deg2rad(angles_deg)
    num_a = len(angles_deg)

    edges: dict[tuple[str, str], EdgeWindow] = {}
    trap_checks: list[dict[str, Any]] = []
    catapult_checks: list[dict[str, Any]] = []
    pendulum_checks: list[dict[str, Any]] = []

    for si, src in enumerate(planets):
        if src.is_repulsor or src.name == spec.finish_planet:
            continue

        valid_charges = [
            c for c in charge_grid if not (src.is_fragile and c > max(0.35, src.crumble_time - 0.55))
        ]
        if not valid_charges:
            valid_charges = [charge_grid[0]]

        # Determine phase times only if source is moving or a moving planet is within reach
        phase_times = [0.0]
        if world.any_moving:
            near_moving = src.is_moving or any(
                p.is_moving and math.hypot(p.x - src.x, p.y - src.y) <= 2200.0 for p in planets
            )
            if near_moving:
                moving_planets = [p for p in planets if p.is_moving]
                period = src.orbit_period if src.is_moving else max(p.orbit_period for p in moving_planets)
                is_loop_orbit = any(
                    (abs(p.orbit_axis_a[0]) > 1e-3 or abs(p.orbit_axis_a[1]) > 1e-3)
                    and (abs(p.orbit_axis_b[0]) > 1e-3 or abs(p.orbit_axis_b[1]) > 1e-3)
                    for p in moving_planets
                )
                if period > 0.0:
                    n_phases = 8 if (period >= 10.0 or is_loop_orbit) else 4
                    phase_times = [period * k / float(n_phases) for k in range(n_phases)]

        # Aggregate per target
        best_per_target: dict[int, tuple[float, float, float, float, float, float, float, float, float]] = {}
        full_win_per_target: dict[int, float] = {}
        partial_win_per_target: dict[int, float] = {}

        # Also track giant trap escape (all non-self hits on full charge vs any charge)
        giant_full_escape_deg = 0.0
        giant_any_escape_deg = 0.0
        giant_escape_targets: set[str] = set()

        for t_phase in phase_times:
            for omega in _omega_samples(src):
                # Vectorize all angles x all charges in ONE call
                a_tiled = np.tile(angles_rad, len(valid_charges))
                c_tiled = np.repeat(np.array(valid_charges, dtype=np.float64), num_a)
                res = world.simulate_batch(si, a_tiled, c_tiled, omega=omega, launch_time=t_phase)

                for ci, c_time in enumerate(valid_charges):
                    sl = slice(ci * num_a, (ci + 1) * num_a)
                    hits = res.hit_index[sl]
                    dists = res.flight_dist[sl]
                    steps = res.flight_steps[sl]
                    vsteps = res.void_steps[sl]
                    bends = res.bend_deg[sl]

                    is_full = abs(c_time - HERO_MAX_CHARGE_TIME) < 0.05
                    is_partial = c_time <= 1.35

                    if src.is_giant:
                        esc_mask = (hits >= 0) & (hits != si)
                        esc_deg = float(np.sum(esc_mask) * angle_step_deg)
                        giant_any_escape_deg = max(giant_any_escape_deg, esc_deg)
                        if is_full:
                            giant_full_escape_deg = max(giant_full_escape_deg, esc_deg)
                        for hi in np.unique(hits[esc_mask]):
                            giant_escape_targets.add(planets[int(hi)].name)

                    for ti in np.unique(hits):
                        ti_int = int(ti)
                        if ti_int < 0 or ti_int == si:
                            continue
                        tmask = hits == ti_int
                        win_deg, center_deg = _longest_circular_run(tmask, angle_step_deg)
                        if win_deg <= 0.0:
                            continue
                        if is_full:
                            full_win_per_target[ti_int] = max(full_win_per_target.get(ti_int, 0.0), win_deg)
                        if is_partial:
                            partial_win_per_target[ti_int] = max(partial_win_per_target.get(ti_int, 0.0), win_deg)
                        c_idx = int(round(center_deg / angle_step_deg)) % num_a
                        if not tmask[c_idx]:
                            c_idx = int(np.flatnonzero(tmask)[0])
                        cand_dist = float(dists[c_idx])
                        cand_time = float(steps[c_idx]) / 60.0
                        cand_void = float(vsteps[c_idx]) / max(int(steps[c_idx]), 1)
                        cand_bend = float(bends[c_idx])
                        prev = best_per_target.get(ti_int)
                        if prev is None or win_deg > prev[0]:
                            best_per_target[ti_int] = (
                                win_deg,
                                center_deg,
                                c_time,
                                cand_dist,
                                cand_time,
                                cand_void,
                                cand_bend,
                                t_phase,
                                omega,
                            )

        for ti_int, info in best_per_target.items():
            win_deg, center_deg, c_time, fdist, ftime, vratio, bend, t_phase, win_omega = info
            tgt = planets[ti_int]
            edges[(src.name, tgt.name)] = EdgeWindow(
                source=src.name,
                target=tgt.name,
                best_charge_time=c_time,
                best_charge_ratio=calculate_charge_ratio(c_time),
                best_angle_deg=center_deg,
                window_deg=win_deg,
                full_charge_window_deg=full_win_per_target.get(ti_int, 0.0),
                partial_charge_window_deg=partial_win_per_target.get(ti_int, 0.0),
                flight_distance_px=fdist,
                flight_time_s=ftime,
                void_flight_ratio=vratio,
                bend_deg=bend,
                orbit_phase_time=t_phase,
                best_omega=win_omega,
            )

        # Giant trap check
        if src.is_giant:
            trap_checks.append(
                {
                    "planet": src.name,
                    "escape_full_charge_deg": round(giant_full_escape_deg, 1),
                    "escape_any_deg": round(giant_any_escape_deg, 1),
                    "escape_targets": sorted(giant_escape_targets),
                    "is_true_trap": giant_full_escape_deg <= 40.0,
                }
            )

        # Catapult necessity check
        if src.has_launch_sector:
            a_tiled = np.tile(angles_rad, len(valid_charges))
            c_tiled = np.repeat(np.array(valid_charges, dtype=np.float64), num_a)
            res_noboost = world.simulate_batch(si, a_tiled, c_tiled, ignore_launch_boost=True)
            unboosted_targets = {
                planets[int(hi)].name for hi in np.unique(res_noboost.hit_index) if hi >= 0 and int(hi) != si
            }
            boosted_only = []
            max_boosted_dist = 0.0
            for (s_name, t_name), edge in edges.items():
                if s_name == src.name:
                    max_boosted_dist = max(max_boosted_dist, edge.flight_distance_px)
                    if t_name not in unboosted_targets:
                        boosted_only.append(t_name)
            catapult_checks.append(
                {
                    "planet": src.name,
                    "boosted_only_targets": sorted(boosted_only),
                    "max_flight_distance_px": round(max_boosted_dist, 1),
                    "catapult_required": len(boosted_only) > 0,
                    "is_long_leap": max_boosted_dist >= 1150.0,
                }
            )

        # Pendulum / reversal window check
        if src.is_reversing:
            short_c = 0.65
            long_c = 1.65
            short_hits = 0
            overhold_drops = 0
            checked = 0
            # Sample 12 moments across a reversal cycle right near reversal points
            period = (2.0 * math.pi) / max(src.reversal_rate, 0.1)
            for k in range(12):
                t0 = period * k / 12.0
                om_short = planet_speed_at(src, t0 + short_c)
                om_long = planet_speed_at(src, t0 + long_c)
                if om_short * om_long < 0.0:
                    checked += 1
                    r_short = world.simulate_batch(si, angles_rad, np.full(num_a, short_c), omega=om_short)
                    # Shift angles by extra rotation delta during overhold
                    delta_extra = planet_rotation_delta(src, t0 + short_c, long_c - short_c)
                    r_long = world.simulate_batch(
                        si, angles_rad + delta_extra, np.full(num_a, long_c), omega=om_long
                    )
                    hit_s = (r_short.hit_index >= 0) & (r_short.hit_index != si)
                    hit_l = r_long.hit_index == r_short.hit_index
                    s_count = int(np.sum(hit_s))
                    short_hits += s_count
                    overhold_drops += int(np.sum(hit_s & ~hit_l))
            overhold_fail_rate = overhold_drops / max(short_hits, 1)
            pendulum_checks.append(
                {
                    "planet": src.name,
                    "reversal_samples": checked,
                    "overhold_fail_rate": round(overhold_fail_rate, 3),
                    "is_meaningful_pendulum": checked > 0 and overhold_fail_rate >= 0.5,
                }
            )

    # 3. Graph & Routes analysis (BFS shortest + diverse distinct routes)
    any_adj: dict[str, list[str]] = {p.name: [] for p in planets}
    playable_adj: dict[str, list[str]] = {p.name: [] for p in planets}
    wide_playable_adj: dict[str, list[str]] = {p.name: [] for p in planets}
    shortcut_adj: dict[str, list[str]] = {p.name: [] for p in planets}
    for (s_name, t_name), edge in edges.items():
        if edge.window_deg >= 3.0:
            any_adj[s_name].append(t_name)
        if edge.window_deg >= 6.0 and edge.flight_distance_px <= 1450.0:
            playable_adj[s_name].append(t_name)
        if edge.window_deg >= 6.0 and (edge.flight_distance_px <= 2600.0 or edge.window_deg >= 10.0):
            wide_playable_adj[s_name].append(t_name)
        if edge.window_deg >= 9.0:
            shortcut_adj[s_name].append(t_name)

    active_adj = playable_adj
    routes = _find_distinct_routes(spec.start_planet, spec.finish_planet, active_adj, max_routes=6, max_depth=10)
    if not routes:
        active_adj = wide_playable_adj
        routes = _find_distinct_routes(spec.start_planet, spec.finish_planet, active_adj, max_routes=6, max_depth=10)
    if not routes:
        active_adj = any_adj
        routes = _find_distinct_routes(spec.start_planet, spec.finish_planet, active_adj, max_routes=6, max_depth=10)
    solvable = len(routes) > 0
    min_hops = (len(routes[0]) - 1) if solvable else -1

    # Direct or 2-hop finish check (only real playable windows >= 9.0 deg count as shortcuts)
    shortcut_first_hops = set(shortcut_adj.get(spec.start_planet, []))
    direct_finish = spec.finish_planet in shortcut_first_hops
    two_hop_finish = any(spec.finish_planet in shortcut_adj.get(h, []) for h in shortcut_first_hops)

    # Softlock check (excluding finish and repulsor)
    softlock_planets = [
        p.name
        for p in planets
        if p.name != spec.finish_planet and not p.is_repulsor and not any_adj.get(p.name)
    ]

    # Distinct routes with genuinely different intermediate nodes
    diverse_routes = _count_diverse_routes(routes)

    # Trace polylines for top routes (for rendering)
    if trace_routes:
        traced_pairs: set[tuple[str, str]] = set()
        for route in routes[:3]:
            for a, b in zip(route, route[1:]):
                if (a, b) in edges and (a, b) not in traced_pairs:
                    e = edges[(a, b)]
                    _, pts, _, _, _ = world.trace_single(
                        name_to_idx[a],
                        math.radians(e.best_angle_deg),
                        e.best_charge_time,
                        omega=e.best_omega,
                        launch_time=e.orbit_phase_time,
                    )
                    e.sample_points = pts
                    traced_pairs.add((a, b))

    # 4. Lantern analysis (dead-end vs inline/fork, below vs above)
    start_p = spec.planet_map()[spec.start_planet]
    finish_p = spec.planet_map()[spec.finish_planet]

    def _bfs_reachable(src_node: str, graph: dict[str, list[str]]) -> set[str]:
        vis = {src_node}
        q = deque([src_node])
        while q:
            cur = q.popleft()
            for nxt in graph.get(cur, []):
                if nxt not in vis:
                    vis.add(nxt)
                    q.append(nxt)
        return vis

    rev_adj: dict[str, list[str]] = {p.name: [] for p in planets}
    for u, nbrs in active_adj.items():
        for v in nbrs:
            rev_adj[v].append(u)
    from_start = _bfs_reachable(spec.start_planet, active_adj)
    to_finish = _bfs_reachable(spec.finish_planet, rev_adj)
    inline_nodes = from_start & to_finish

    dead_end_lanterns: list[str] = []
    inline_lanterns: list[str] = []
    below_lanterns = 0
    for lname in spec.lantern_planets:
        lp = spec.planet_map()[lname]
        if lp.y > start_p.y + 40.0:
            below_lanterns += 1
        if lname in inline_nodes:
            inline_lanterns.append(lname)
        else:
            dead_end_lanterns.append(lname)
    lantern_below_ratio = below_lanterns / max(len(spec.lantern_planets), 1)

    # 5. Gameplay feel metrics on main & alternative routes
    route_edges: list[EdgeWindow] = []
    seen_e: set[tuple[str, str]] = set()
    for r in routes[:2]:
        for a, b in zip(r, r[1:]):
            if (a, b) in edges and (a, b) not in seen_e:
                route_edges.append(edges[(a, b)])
                seen_e.add((a, b))

    full_cheese_count = sum(1 for e in route_edges if e.full_charge_window_deg >= 5.0)
    precision_count = sum(1 for e in route_edges if e.requires_partial_charge)
    partial_preferred_count = sum(
        1
        for e in route_edges
        if e.best_charge_time <= 1.35 and e.partial_charge_window_deg >= e.full_charge_window_deg + 6.0
    )
    full_charge_cheese_ratio = full_cheese_count / max(len(route_edges), 1)
    min_window_deg = min((e.window_deg for e in route_edges), default=0.0)
    median_window_deg = float(np.median([e.window_deg for e in route_edges])) if route_edges else 0.0
    max_flight_dist = max((e.flight_distance_px for e in route_edges), default=0.0)
    long_flights = sum(1 for e in route_edges if e.flight_distance_px >= 1150.0)
    long_partial_flights = sum(
        1 for e in route_edges if e.flight_distance_px >= 1050.0 and e.best_charge_time <= 1.35
    )
    long_full_flights = sum(
        1 for e in route_edges if e.flight_distance_px >= 1150.0 and e.best_charge_time > 1.35
    )
    repulsor_count = sum(1 for p in planets if p.is_repulsor)
    open_void_ratio = float(np.mean([e.void_flight_ratio for e in route_edges])) if route_edges else 0.0
    max_slingshot_bend = max((e.bend_deg for e in route_edges), default=0.0)

    # Camera visibility along main route
    visible_hops = 0
    total_hops = 0
    if routes:
        for a, b in zip(routes[0], routes[0][1:]):
            total_hops += 1
            pa = spec.planet_map()[a]
            pb = spec.planet_map()[b]
            cam_rect = _camera_rect_for_planet(pa, bounds, CAMERA_CHARGE_ZOOM)
            if _circle_intersects_rect(pb.x, pb.y, pb.field_radius, cam_rect):
                visible_hops += 1
    next_hop_visible_ratio = visible_hops / max(total_hops, 1)

    # Macro geometry & curvature
    dx_sf = finish_p.x - start_p.x
    dy_sf = finish_p.y - start_p.y
    direction_deg = math.degrees(math.atan2(dy_sf, dx_sf))
    xs = [p.x for p in planets]
    ys = [p.y for p in planets]
    span_x = max(xs) - min(xs)
    span_y = max(ys) - min(ys)
    bbox_aspect = span_x / max(span_y, 1.0)

    turn_angles: list[float] = []
    if routes and len(routes[0]) >= 3:
        pts_r = [(spec.planet_map()[nm].x, spec.planet_map()[nm].y) for nm in routes[0]]
        for p0, p1, p2 in zip(pts_r, pts_r[1:], pts_r[2:]):
            a1 = math.atan2(p1[1] - p0[1], p1[0] - p0[0])
            a2 = math.atan2(p2[1] - p1[1], p2[0] - p1[0])
            turn_angles.append(abs(math.degrees(angle_diff(a1, a2))))
    path_curvature_deg = sum(turn_angles)

    field_overlap_ratio = overlap_pairs / max(total_pairs, 1)

    # 6. Hard gates & actionable issues for AI self-correction
    hard_ok = True
    if not solvable:
        hard_ok = False
        issues.append("HARD: Level is NOT solvable from Start to Finish")
    if direct_finish or two_hop_finish:
        hard_ok = False
        issues.append("HARD: Finish is reachable in 1 or 2 hops (shortcut)")
    if clear_violations:
        hard_ok = False
        issues.append("HARD: Surface clearance <= 150px: " + ", ".join(clear_violations[:4]))
    if not fields_in_bounds:
        hard_ok = False
        issues.append("HARD: Some gravity field exceeds world bounds")
    if softlock_planets:
        hard_ok = False
        issues.append("HARD: Softlock planets with no exit: " + ", ".join(softlock_planets))

    # Soft design diagnostics
    if solvable and full_charge_cheese_ratio > 0.70:
        issues.append(f"DESIGN: High full-charge cheese ({full_charge_cheese_ratio:.0%}) — add precision partial-charge jump")
    if solvable and diverse_routes < 2:
        issues.append("DESIGN: Linear route (no real fork) — add an alternate forward branch")
    if spec.lantern_planets and len(dead_end_lanterns) == len(spec.lantern_planets):
        issues.append("DESIGN: All lanterns are dead-end detours — place at least one on a forward risky fork")
    if spec.lantern_planets and lantern_below_ratio >= 0.99:
        issues.append("DESIGN: All lanterns sit below Start — vary vertical/lateral lantern placement")
    if solvable and long_flights == 0:
        issues.append(f"DESIGN: No long open-space flight (max={max_flight_dist:.0f}px < 1150px)")
    if solvable and open_void_ratio < 0.22:
        issues.append(f"DESIGN: Cluttered fields (open_void_ratio={open_void_ratio:.0%}) — add breathing room")
    if solvable and next_hop_visible_ratio < 0.85:
        issues.append(f"DESIGN: Some main-route targets are off-camera ({next_hop_visible_ratio:.0%} visible)")
    if repulsor_count > 2:
        issues.append(f"DESIGN: Repulsor spam ({repulsor_count} > 2) — avoid repulsor walls")
    for tc in trap_checks:
        if not tc["is_true_trap"]:
            issues.append(
                f"MECHANIC: Giant '{tc['planet']}' is NOT a real trap (full-charge escape={tc['escape_full_charge_deg']}°)"
            )
        elif tc["escape_full_charge_deg"] < 12.0:
            issues.append(
                f"MECHANIC: Giant '{tc['planet']}' escape window too tight ({tc['escape_full_charge_deg']}° < 12°)"
            )
    for cc in catapult_checks:
        if not cc["catapult_required"] or not cc["is_long_leap"]:
            issues.append(
                f"MECHANIC: Catapult '{cc['planet']}' underused (required={cc['catapult_required']}, max_flight={cc['max_flight_distance_px']}px)"
            )
    for pc in pendulum_checks:
        if not pc["is_meaningful_pendulum"]:
            issues.append(
                f"MECHANIC: Pendulum '{pc['planet']}' weak timing penalty (overhold_fail={pc['overhold_fail_rate']:.0%})"
            )

    # 7. Composite quality score (0..100)
    score = 0.0
    if hard_ok:
        score += 30.0
        score += min(12.0, diverse_routes * 6.0)
        score += max(0.0, 14.0 * (1.0 - max(0.0, full_charge_cheese_ratio - 0.35) / 0.65))
        score += min(10.0, long_flights * 5.0 + max(0.0, (open_void_ratio - 0.15) * 15.0))
        score += 8.0 * next_hop_visible_ratio
        score += min(8.0, path_curvature_deg / 15.0)
        score += min(6.0, max_slingshot_bend / 4.0)
        # Reward working special mechanics
        mech_total = len(trap_checks) + len(catapult_checks) + len(pendulum_checks)
        if mech_total > 0:
            mech_good = (
                sum(1 for t in trap_checks if t["is_true_trap"])
                + sum(1 for c in catapult_checks if c["catapult_required"] and c["is_long_leap"])
                + sum(1 for p in pendulum_checks if p["is_meaningful_pendulum"])
            )
            score += 12.0 * (mech_good / mech_total)
        else:
            score += 6.0
        if spec.lantern_planets and len(inline_lanterns) > 0:
            score += 4.0
        if spec.lantern_planets and lantern_below_ratio < 0.8:
            score += 4.0
        if min_window_deg < 4.5:
            score -= 8.0
        if repulsor_count > 2:
            score -= 4.0 * (repulsor_count - 2)
        score = max(0.0, min(100.0, score))

    archetype_seq = [p.archetype(spec.start_planet, spec.finish_planet) for p in planets]
    fingerprint = {
        "direction_deg": round(direction_deg, 1),
        "bbox_aspect": round(bbox_aspect, 2),
        "lantern_below_ratio": round(lantern_below_ratio, 2),
        "archetypes": sorted(a for a in archetype_seq if a not in ("start", "finish", "neutral")),
        "turn_signature": [round(a, 0) for a in turn_angles[:5]],
    }

    metrics = {
        "planet_count": n,
        "lantern_count": len(spec.lantern_planets),
        "solvable": solvable,
        "min_hops_to_finish": min_hops,
        "distinct_routes_count": diverse_routes,
        "direct_or_two_hop_finish": direct_finish or two_hop_finish,
        "min_surface_clearance_px": round(min_clear, 1) if not math.isinf(min_clear) else 0.0,
        "all_fields_in_bounds": fields_in_bounds,
        "softlock_planets": softlock_planets,
        "full_charge_cheese_ratio": round(full_charge_cheese_ratio, 3),
        "precision_jumps_count": precision_count,
        "partial_preferred_count": partial_preferred_count,
        "min_window_deg": round(min_window_deg, 1),
        "median_window_deg": round(median_window_deg, 1),
        "max_flight_distance_px": round(max_flight_dist, 1),
        "long_flights_count": long_flights,
        "long_partial_flights_count": long_partial_flights,
        "long_full_flights_count": long_full_flights,
        "repulsor_count": repulsor_count,
        "open_void_flight_ratio": round(open_void_ratio, 3),
        "field_overlap_ratio": round(field_overlap_ratio, 3),
        "max_slingshot_bend_deg": round(max_slingshot_bend, 1),
        "next_hop_visible_ratio": round(next_hop_visible_ratio, 3),
        "direction_deg": round(direction_deg, 1),
        "bbox_size": [round(span_x, 0), round(span_y, 0)],
        "bbox_aspect": round(bbox_aspect, 2),
        "path_curvature_deg": round(path_curvature_deg, 1),
        "dead_end_lanterns": dead_end_lanterns,
        "inline_lanterns": inline_lanterns,
        "lantern_below_ratio": round(lantern_below_ratio, 2),
        "trap_checks": trap_checks,
        "catapult_checks": catapult_checks,
        "pendulum_checks": pendulum_checks,
    }

    return AnalysisResult(
        spec=spec,
        edges=edges,
        routes=routes,
        metrics=metrics,
        issues=issues,
        quality_score=score,
        passed_hard_gates=hard_ok,
        fingerprint=fingerprint,
    )


def _find_distinct_routes(
    start: str,
    finish: str,
    adj: dict[str, list[str]],
    max_routes: int = 6,
    max_depth: int = 10,
) -> list[list[str]]:
    found: list[list[str]] = []
    q: deque[list[str]] = deque([[start]])
    while q and len(found) < max_routes:
        path = q.popleft()
        if len(path) - 1 >= max_depth:
            continue
        last = path[-1]
        for nxt in adj.get(last, []):
            if nxt in path:
                continue
            new_path = path + [nxt]
            if nxt == finish:
                found.append(new_path)
                if len(found) >= max_routes:
                    break
            else:
                q.append(new_path)
    return found


def _count_diverse_routes(routes: list[list[str]]) -> int:
    if not routes:
        return 0
    accepted: list[set[str]] = []
    for r in routes:
        mid = set(r[1:-1])
        if not accepted:
            accepted.append(mid)
            continue
        is_distinct = all(
            len(mid.symmetric_difference(prev)) >= 2 for prev in accepted
        )
        if is_distinct:
            accepted.append(mid)
    return len(accepted)


def _circular_angle_spread_deg(angles_deg: list[float]) -> float:
    if len(angles_deg) <= 1:
        return 0.0
    norm = sorted((a % 360.0) for a in angles_deg)
    max_gap = 0.0
    for i in range(len(norm) - 1):
        max_gap = max(max_gap, norm[i + 1] - norm[i])
    max_gap = max(max_gap, 360.0 - norm[-1] + norm[0])
    return max(0.0, 360.0 - max_gap)


def compare_campaign_diversity(results: list[AnalysisResult]) -> dict[str, Any]:
    if not results:
        return {"count": 0, "warnings": [], "pairs": []}
    dirs = [r.metrics.get("direction_deg", 0.0) for r in results]
    dir_spread = _circular_angle_spread_deg(dirs)
    below_all = sum(1 for r in results if r.metrics.get("lantern_below_ratio", 0.0) >= 0.99)
    linear_count = sum(1 for r in results if r.metrics.get("distinct_routes_count", 0) < 2)

    similar_pairs: list[dict[str, Any]] = []
    for i in range(len(results)):
        for j in range(i + 1, len(results)):
            a, b = results[i], results[j]
            da = abs(angle_diff(math.radians(a.fingerprint.get("direction_deg", 0.0)), math.radians(b.fingerprint.get("direction_deg", 0.0))))
            dir_sim = max(0.0, 1.0 - math.degrees(da) / 45.0)
            sa = set(a.fingerprint.get("archetypes", []))
            sb = set(b.fingerprint.get("archetypes", []))
            arch_sim = len(sa & sb) / max(len(sa | sb), 1) if (sa or sb) else 1.0
            lan_sim = 1.0 - abs(a.fingerprint.get("lantern_below_ratio", 0.0) - b.fingerprint.get("lantern_below_ratio", 0.0))
            sim = 0.4 * dir_sim + 0.35 * arch_sim + 0.25 * lan_sim
            if sim >= 0.78:
                similar_pairs.append(
                    {"a": a.spec.name, "b": b.spec.name, "similarity": round(sim, 2)}
                )

    warnings: list[str] = []
    if len(results) >= 3 and dir_spread < 30.0:
        warnings.append(f"All levels share almost the same heading (spread={dir_spread:.1f}°)")
    if len(results) >= 3 and below_all / len(results) >= 0.7:
        warnings.append(f"{below_all}/{len(results)} levels put ALL lanterns below Start")
    if len(results) >= 3 and linear_count / len(results) >= 0.7:
        warnings.append(f"{linear_count}/{len(results)} levels have no real forward fork")

    return {
        "count": len(results),
        "avg_quality_score": round(sum(r.quality_score for r in results) / len(results), 2),
        "direction_spread_deg": round(dir_spread, 1),
        "all_lanterns_below_levels": below_all,
        "linear_levels": linear_count,
        "warnings": warnings,
        "high_similarity_pairs": sorted(similar_pairs, key=lambda x: -x["similarity"])[:10],
    }
