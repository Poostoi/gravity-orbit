from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Any

from .models import LevelSpec, PlanetSpec

MACRO_SHAPES: dict[str, dict[str, Any]] = {
    "left_to_right": {"start_angle_deg": 0.0, "turns_deg": [0.0, -8.0, 8.0, 0.0]},
    "climb_up": {"start_angle_deg": -72.0, "turns_deg": [14.0, -18.0, 12.0, -10.0]},
    "diagonal_ne": {"start_angle_deg": -38.0, "turns_deg": [-10.0, 14.0, -12.0, 8.0]},
    "diagonal_se": {"start_angle_deg": 35.0, "turns_deg": [10.0, -16.0, 12.0, -8.0]},
    "s_curve": {"start_angle_deg": -30.0, "turns_deg": [50.0, -55.0, 48.0, -40.0]},
    "arc_up": {"start_angle_deg": -52.0, "turns_deg": [26.0, 26.0, 26.0, 22.0]},
    "arc_down": {"start_angle_deg": 48.0, "turns_deg": [-24.0, -26.0, -24.0, -20.0]},
    "diamond_split": {"start_angle_deg": -12.0, "turns_deg": [0.0, 12.0, -12.0, 0.0]},
    "spiral_out": {"start_angle_deg": -45.0, "turns_deg": [38.0, 38.0, 38.0, 38.0]},
}


@dataclass
class _Cursor:
    x: float
    y: float
    angle_deg: float
    prev_planet: PlanetSpec
    spin_sign: float = 1.0


def _vec(angle_deg: float) -> tuple[float, float]:
    r = math.radians(angle_deg)
    return (math.cos(r), math.sin(r))


def _perp(angle_deg: float, side: float = 1.0) -> tuple[float, float]:
    fx, fy = _vec(angle_deg)
    return (-fy * side, fx * side)


def _offset(x: float, y: float, angle_deg: float, forward: float, lateral: float = 0.0) -> tuple[float, float]:
    fx, fy = _vec(angle_deg)
    px, py = _perp(angle_deg, 1.0)
    return (round(x + fx * forward + px * lateral, 1), round(y + fy * forward + py * lateral, 1))


def _geometry_lateral_factor(variant: str) -> float:
    return {
        "line": 0.12,
        "arc": 0.42,
        "stagger": 0.58,
        "counter_curve": -0.45,
    }.get(variant, 0.35)


def compile_level_spec(raw: dict[str, Any]) -> LevelSpec:
    """Compile either an explicit planet JSON or a macro+blocks JSON into a concrete LevelSpec."""
    if "blocks" not in raw:
        return LevelSpec.from_dict(raw)

    macro_cfg = dict(raw.get("macro", {}))
    shape_name = str(macro_cfg.get("shape", raw.get("macro_shape", "diagonal_ne")))
    shape_defaults = MACRO_SHAPES.get(shape_name, MACRO_SHAPES["diagonal_ne"])
    start_angle = float(macro_cfg.get("start_angle_deg", shape_defaults["start_angle_deg"]))
    turns_deg = list(macro_cfg.get("turns_deg", shape_defaults["turns_deg"]))
    origin = macro_cfg.get("origin", [600.0, 1400.0])

    start_cfg = dict(raw.get("start", {}))
    start_p = PlanetSpec(
        name="Start",
        x=float(origin[0]),
        y=float(origin[1]),
        radius=float(start_cfg.get("radius", 150.0)),
        field_radius=float(start_cfg.get("field_radius", 370.0)),
        gravity_strength=float(start_cfg.get("gravity_strength", 1480.0)),
        angular_speed=float(start_cfg.get("angular_speed", -1.6)),
        role="start",
    )

    planets: list[PlanetSpec] = [start_p]
    lanterns: list[str] = []
    used_names: set[str] = {"Start", "Finish"}

    def unique_name(prefix: str) -> str:
        if prefix not in used_names:
            used_names.add(prefix)
            return prefix
        idx = 2
        while f"{prefix}{idx}" in used_names:
            idx += 1
        name = f"{prefix}{idx}"
        used_names.add(name)
        return name

    cursor = _Cursor(x=start_p.x, y=start_p.y, angle_deg=start_angle, prev_planet=start_p, spin_sign=1.0)
    blocks: list[dict[str, Any]] = list(raw.get("blocks", []))

    for b_idx, block in enumerate(blocks):
        b_type = str(block.get("type", "neutral_step"))
        b_id = str(block.get("id", f"b{b_idx}_{b_type}"))
        turn = float(block.get("turn_deg", turns_deg[b_idx % len(turns_deg)] if turns_deg else 0.0))
        heading = float(block.get("heading_deg", cursor.angle_deg + turn))
        mirror = -1.0 if float(block.get("mirror", 1.0)) < 0.0 else 1.0
        variant = str(block.get("geometry_variant", "arc"))
        lat_k = _geometry_lateral_factor(variant) * mirror

        if b_type == "neutral_step":
            gap = float(block.get("gap", 880.0))
            lat = float(block.get("lateral", gap * 0.25 * lat_k))
            nx, ny = _offset(cursor.x, cursor.y, heading, gap, lat)
            r = float(block.get("radius", 145.0))
            p = PlanetSpec(
                name=unique_name(str(block.get("name", f"Step{b_idx + 1}"))),
                x=nx,
                y=ny,
                radius=r,
                field_radius=float(block.get("field_radius", r * 2.45)),
                gravity_strength=float(block.get("gravity_strength", 1420.0)),
                angular_speed=float(block.get("angular_speed", 1.75 * cursor.spin_sign)),
                role="route",
                block_id=b_id,
            )
            planets.append(p)
            if block.get("lantern", False):
                lanterns.append(p.name)
            cursor = _Cursor(nx, ny, heading, p, -cursor.spin_sign)

        elif b_type == "precision_dose":
            gap = float(block.get("gap", 700.0))
            lat = float(block.get("lateral", gap * 0.22 * lat_k))
            nx, ny = _offset(cursor.x, cursor.y, heading, gap, lat)
            r = float(block.get("target_radius", 105.0))
            f_r = float(block.get("target_field", 255.0))
            grav = float(block.get("target_gravity", 920.0))
            target = PlanetSpec(
                name=unique_name(str(block.get("name", f"Dose{b_idx + 1}"))),
                x=nx,
                y=ny,
                radius=r,
                field_radius=f_r,
                gravity_strength=grav,
                angular_speed=float(block.get("angular_speed", 2.05 * cursor.spin_sign)),
                role="precision_target",
                block_id=b_id,
            )
            planets.append(target)
            if block.get("lantern", False):
                lanterns.append(target.name)

            hazard = str(block.get("overshoot_hazard", "repulsor"))
            if hazard == "repulsor":
                hx, hy = _offset(nx, ny, heading, float(block.get("hazard_gap", 430.0)), float(block.get("hazard_lat", 210.0 * mirror)))
                planets.append(
                    PlanetSpec(
                        name=unique_name(f"Repulsor{b_idx + 1}"),
                        x=hx,
                        y=hy,
                        radius=float(block.get("hazard_radius", 125.0)),
                        field_radius=float(block.get("hazard_field", 360.0)),
                        gravity_strength=float(block.get("hazard_gravity", 2100.0)),
                        angular_speed=0.8 * mirror,
                        is_repulsor=True,
                        role="overshoot_hazard",
                        block_id=b_id,
                    )
                )
            cursor = _Cursor(nx, ny, heading, target, -cursor.spin_sign)

        elif b_type == "giant_slingshot":
            span = float(block.get("span", 1550.0))
            giant_frac = float(block.get("giant_along_frac", 0.52))
            giant_lat = float(block.get("giant_offset", 430.0 * mirror))
            gx, gy = _offset(cursor.x, cursor.y, heading, span * giant_frac, giant_lat)
            giant_r = float(block.get("giant_radius", 240.0))
            giant_f = float(block.get("giant_field", 640.0))
            giant_g = float(block.get("giant_gravity", 3400.0))
            giant = PlanetSpec(
                name=unique_name(str(block.get("giant_name", f"Giant{b_idx + 1}"))),
                x=gx,
                y=gy,
                radius=giant_r,
                field_radius=giant_f,
                gravity_strength=giant_g,
                angular_speed=float(block.get("giant_spin", 0.55 * mirror)),
                role="giant_trap",
                block_id=b_id,
            )
            planets.append(giant)

            # Exit planet across the giant's curved side
            ex, ey = _offset(cursor.x, cursor.y, heading, span, -giant_lat * 0.25)
            exit_p = PlanetSpec(
                name=unique_name(str(block.get("exit_name", f"SlingExit{b_idx + 1}"))),
                x=ex,
                y=ey,
                radius=float(block.get("exit_radius", 150.0)),
                field_radius=float(block.get("exit_field", 385.0)),
                gravity_strength=float(block.get("exit_gravity", 1500.0)),
                angular_speed=float(block.get("exit_spin", -1.75 * cursor.spin_sign)),
                role="slingshot_exit",
                block_id=b_id,
            )
            planets.append(exit_p)

            # Optional mid stepping / lantern planet on the safe outer arc
            if block.get("outer_guide", True):
                ox, oy = _offset(cursor.x, cursor.y, heading, span * 0.48, -abs(giant_lat) * 1.15 * mirror)
                guide = PlanetSpec(
                    name=unique_name(f"ArcGuide{b_idx + 1}"),
                    x=ox,
                    y=oy,
                    radius=float(block.get("guide_radius", 120.0)),
                    field_radius=float(block.get("guide_field", 310.0)),
                    gravity_strength=float(block.get("guide_gravity", 1180.0)),
                    angular_speed=1.9 * cursor.spin_sign,
                    role="slingshot_arc",
                    block_id=b_id,
                )
                planets.append(guide)
                if block.get("lantern", True):
                    lanterns.append(guide.name)

            # Optional difficult escape helper near the giant trap
            helper = str(block.get("escape_helper", "fragile"))
            if helper == "fragile":
                fx, fy = _offset(gx, gy, heading + 90.0 * mirror, giant_r + 360.0, 0.0)
                planets.append(
                    PlanetSpec(
                        name=unique_name(f"EscapeIce{b_idx + 1}"),
                        x=fx,
                        y=fy,
                        radius=105.0,
                        field_radius=290.0,
                        gravity_strength=1300.0,
                        angular_speed=-2.1 * mirror,
                        crumble_time=2.3,
                        respawn_time=3.2,
                        role="trap_escape",
                        block_id=b_id,
                    )
                )
            cursor = _Cursor(ex, ey, heading, exit_p, -cursor.spin_sign)

        elif b_type == "pendulum_window":
            gap_in = float(block.get("gap_in", 860.0))
            gap_out = float(block.get("gap_out", 880.0))
            px, py = _offset(cursor.x, cursor.y, heading, gap_in, gap_in * 0.25 * lat_k)
            pend = PlanetSpec(
                name=unique_name(str(block.get("name", f"Pendulum{b_idx + 1}"))),
                x=px,
                y=py,
                radius=float(block.get("radius", 145.0)),
                field_radius=float(block.get("field_radius", 365.0)),
                gravity_strength=float(block.get("gravity_strength", 1450.0)),
                angular_speed=float(block.get("angular_speed", 2.25 * cursor.spin_sign)),
                reversal_rate=float(block.get("reversal_rate", 1.85)),
                reversal_phase=float(block.get("reversal_phase", 0.0)),
                role="pendulum",
                block_id=b_id,
            )
            planets.append(pend)

            out_heading = heading + float(block.get("exit_turn_deg", 26.0 * mirror))
            ex, ey = _offset(px, py, out_heading, gap_out, 0.0)
            exit_p = PlanetSpec(
                name=unique_name(f"PendExit{b_idx + 1}"),
                x=ex,
                y=ey,
                radius=float(block.get("exit_radius", 140.0)),
                field_radius=float(block.get("exit_field", 360.0)),
                gravity_strength=float(block.get("exit_gravity", 1450.0)),
                angular_speed=-1.7 * cursor.spin_sign,
                role="route",
                block_id=b_id,
            )
            planets.append(exit_p)
            if block.get("lantern", False):
                lanterns.append(pend.name)
            cursor = _Cursor(ex, ey, out_heading, exit_p, -cursor.spin_sign)

        elif b_type == "catapult_leap":
            approach = float(block.get("approach_gap", 840.0))
            leap = float(block.get("leap_distance", 1500.0))
            cx, cy = _offset(cursor.x, cursor.y, heading, approach, approach * 0.18 * lat_k)
            leap_heading = heading + float(block.get("leap_turn_deg", -14.0 * mirror))
            catapult = PlanetSpec(
                name=unique_name(str(block.get("name", f"Catapult{b_idx + 1}"))),
                x=cx,
                y=cy,
                radius=float(block.get("radius", 150.0)),
                field_radius=float(block.get("field_radius", 370.0)),
                gravity_strength=float(block.get("gravity_strength", 1420.0)),
                angular_speed=float(block.get("angular_speed", 1.65 * cursor.spin_sign)),
                launch_sector_boost=float(block.get("boost", 1.68)),
                launch_sector_angle_deg=round(leap_heading, 1),
                launch_sector_half_width_deg=float(block.get("sector_half_width_deg", 22.0)),
                role="catapult",
                block_id=b_id,
            )
            planets.append(catapult)

            lx, ly = _offset(cx, cy, leap_heading, leap, 0.0)
            catcher = PlanetSpec(
                name=unique_name(f"Catcher{b_idx + 1}"),
                x=lx,
                y=ly,
                radius=float(block.get("catcher_radius", 165.0)),
                field_radius=float(block.get("catcher_field", 430.0)),
                gravity_strength=float(block.get("catcher_gravity", 1650.0)),
                angular_speed=-1.55 * cursor.spin_sign,
                role="catapult_landing",
                block_id=b_id,
            )
            planets.append(catcher)
            if block.get("lantern", False):
                lanterns.append(catcher.name)
            cursor = _Cursor(lx, ly, leap_heading, catcher, -cursor.spin_sign)

        elif b_type == "split_fork":
            span = float(block.get("span", 1650.0))
            spread = float(block.get("spread", 520.0))
            upper_mod = str(block.get("upper_mod", "fragile"))
            lower_mod = str(block.get("lower_mod", "neutral"))

            ux, uy = _offset(cursor.x, cursor.y, heading, span * 0.48, -spread * mirror)
            upper = PlanetSpec(
                name=unique_name(f"ForkRisk{b_idx + 1}"),
                x=ux,
                y=uy,
                radius=120.0 if upper_mod == "fragile" else 135.0,
                field_radius=320.0 if upper_mod == "fragile" else 350.0,
                gravity_strength=1300.0,
                angular_speed=2.1 * mirror,
                crumble_time=2.6 if upper_mod == "fragile" else 0.0,
                reversal_rate=1.8 if upper_mod == "pendulum" else 0.0,
                role="fork_risky",
                block_id=b_id,
            )
            planets.append(upper)

            lx, ly = _offset(cursor.x, cursor.y, heading, span * 0.52, spread * mirror)
            lower = PlanetSpec(
                name=unique_name(f"ForkSafe{b_idx + 1}"),
                x=lx,
                y=ly,
                radius=150.0,
                field_radius=380.0,
                gravity_strength=1450.0 if lower_mod != "light" else 920.0,
                angular_speed=-1.6 * mirror,
                role="fork_safe",
                block_id=b_id,
            )
            planets.append(lower)

            jx, jy = _offset(cursor.x, cursor.y, heading, span, 0.0)
            join = PlanetSpec(
                name=unique_name(f"ForkJoin{b_idx + 1}"),
                x=jx,
                y=jy,
                radius=155.0,
                field_radius=395.0,
                gravity_strength=1520.0,
                angular_speed=1.7 * cursor.spin_sign,
                role="fork_join",
                block_id=b_id,
            )
            planets.append(join)

            lantern_branch = str(block.get("lantern_branch", "risky"))
            if lantern_branch == "risky":
                lanterns.append(upper.name)
            elif lantern_branch == "safe":
                lanterns.append(lower.name)
            cursor = _Cursor(jx, jy, heading, join, -cursor.spin_sign)

        elif b_type == "repulsor_bend":
            span = float(block.get("span", 1180.0))
            rep_lat = float(block.get("repulsor_offset", 180.0 * mirror))
            rx, ry = _offset(cursor.x, cursor.y, heading, span * 0.48, rep_lat)
            rep = PlanetSpec(
                name=unique_name(f"Repulsor{b_idx + 1}"),
                x=rx,
                y=ry,
                radius=float(block.get("repulsor_radius", 130.0)),
                field_radius=float(block.get("repulsor_field", 390.0)),
                gravity_strength=float(block.get("repulsor_gravity", 2200.0)),
                angular_speed=0.7 * mirror,
                is_repulsor=True,
                role="repulsor_bend",
                block_id=b_id,
            )
            planets.append(rep)

            ex, ey = _offset(cursor.x, cursor.y, heading, span, -rep_lat * 1.45)
            exit_p = PlanetSpec(
                name=unique_name(f"BendExit{b_idx + 1}"),
                x=ex,
                y=ey,
                radius=float(block.get("exit_radius", 150.0)),
                field_radius=float(block.get("exit_field", 390.0)),
                gravity_strength=float(block.get("exit_gravity", 1520.0)),
                angular_speed=-1.7 * cursor.spin_sign,
                role="route",
                block_id=b_id,
            )
            planets.append(exit_p)
            if block.get("lantern", False):
                lanterns.append(exit_p.name)
            cursor = _Cursor(ex, ey, heading, exit_p, -cursor.spin_sign)

        elif b_type == "ferry_crossing":
            span = float(block.get("span", 1520.0))
            amp = float(block.get("orbit_amplitude", 240.0))
            fx, fy = _offset(cursor.x, cursor.y, heading, span * 0.5, 0.0)
            px, py = _perp(heading, mirror)
            vx, vy = _vec(heading)
            orbit_mode = str(block.get("orbit_mode", "perpendicular"))
            if orbit_mode == "along":
                ax_a = (round(vx * amp, 1), round(vy * amp, 1))
                ax_b = (round(px * amp * 0.25, 1), round(py * amp * 0.25, 1))
            elif orbit_mode == "ellipse":
                ax_a = (round(vx * amp * 0.75, 1), round(vy * amp * 0.75, 1))
                ax_b = (round(px * amp * 0.65, 1), round(py * amp * 0.65, 1))
            else:
                ax_a = (round(px * amp, 1), round(py * amp, 1))
                ax_b = (0.0, 0.0)

            ferry = PlanetSpec(
                name=unique_name(f"Ferry{b_idx + 1}"),
                x=fx,
                y=fy,
                radius=float(block.get("ferry_radius", 115.0)),
                field_radius=float(block.get("ferry_field", 315.0)),
                gravity_strength=float(block.get("ferry_gravity", 1320.0)),
                angular_speed=float(block.get("ferry_spin", 1.8 * mirror)),
                orbit_axis_a=ax_a,
                orbit_axis_b=ax_b,
                orbit_period=float(block.get("orbit_period", 7.5)),
                orbit_phase=float(block.get("orbit_phase", 0.0)),
                role="ferry",
                block_id=b_id,
            )
            planets.append(ferry)

            ex, ey = _offset(cursor.x, cursor.y, heading, span, 0.0)
            exit_p = PlanetSpec(
                name=unique_name(f"Dock{b_idx + 1}"),
                x=ex,
                y=ey,
                radius=float(block.get("exit_radius", 150.0)),
                field_radius=float(block.get("exit_field", 385.0)),
                gravity_strength=float(block.get("exit_gravity", 1500.0)),
                angular_speed=-1.65 * cursor.spin_sign,
                role="route",
                block_id=b_id,
            )
            planets.append(exit_p)
            if block.get("lantern", False):
                lanterns.append(ferry.name)
            cursor = _Cursor(ex, ey, heading, exit_p, -cursor.spin_sign)

        else:
            raise ValueError(f"Unknown block type '{b_type}'")

    # Append Finish planet
    finish_cfg = dict(raw.get("finish", {}))
    fin_gap = float(finish_cfg.get("gap", 960.0))
    fin_heading = float(finish_cfg.get("heading_deg", cursor.angle_deg + float(finish_cfg.get("turn_deg", 0.0))))
    fin_x, fin_y = _offset(cursor.x, cursor.y, fin_heading, fin_gap, float(finish_cfg.get("lateral", 0.0)))
    finish_p = PlanetSpec(
        name="Finish",
        x=fin_x,
        y=fin_y,
        radius=float(finish_cfg.get("radius", 175.0)),
        field_radius=float(finish_cfg.get("field_radius", 435.0)),
        gravity_strength=float(finish_cfg.get("gravity_strength", 1600.0)),
        angular_speed=float(finish_cfg.get("angular_speed", -1.45)),
        role="finish",
    )
    planets.append(finish_p)

    # Extra explicit lanterns from top-level config
    for ln in raw.get("lantern_planets", []):
        if ln not in lanterns and any(p.name == ln for p in planets):
            lanterns.append(ln)

    spec = LevelSpec(
        level_number=int(raw.get("level_number", 1)),
        design_id=str(raw.get("design_id", "L-LAB")),
        name=str(raw.get("name", shape_name)),
        start_planet="Start",
        finish_planet="Finish",
        lantern_planets=lanterns,
        planets=planets,
        map_padding=float(raw.get("map_padding", 350.0)),
        background_sector_override=int(raw.get("background_sector_override", -1)),
        macro_shape=shape_name,
        meta={"source_blocks": [b.get("type") for b in blocks]},
    )
    spec.assign_archetype_textures()
    return spec
