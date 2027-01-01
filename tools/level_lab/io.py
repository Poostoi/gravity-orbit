from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Any

from .models import HERO_SURFACE_CLEARANCE, LevelSpec, PlanetSpec


def load_json_raw(path: str | Path) -> dict[str, Any]:
    return json.loads(Path(path).read_text(encoding="utf-8"))


def save_level_json(spec: LevelSpec, path: str | Path) -> None:
    out = Path(path)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(spec.to_dict(), ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def _parse_vec2(raw: str) -> tuple[float, float]:
    m = re.search(r"Vector2\(\s*([-+0-9.eE]+)\s*,\s*([-+0-9.eE]+)\s*\)", raw)
    if not m:
        return (0.0, 0.0)
    return (float(m.group(1)), float(m.group(2)))


def parse_tscn(path: str | Path) -> LevelSpec:
    p = Path(path)
    txt = p.read_text(encoding="utf-8")

    ext_paths: dict[str, str] = {}
    for m in re.finditer(r'\[ext_resource[^\]]*path="([^"]+)"[^\]]*id="([^"]+)"[^\]]*\]', txt):
        ext_paths[m.group(2)] = m.group(1)

    sub_defs: dict[str, dict[str, Any]] = {}
    for m in re.finditer(r'\[sub_resource[^\]]*id="([^"]+)"[^\]]*\](.*?)(?=\n\[|\Z)', txt, re.S):
        sid, body = m.group(1), m.group(2)
        d: dict[str, Any] = {}
        for line in body.splitlines():
            line = line.strip()
            if "=" not in line:
                continue
            key, val = [s.strip() for s in line.split("=", 1)]
            if key == "texture":
                tm = re.search(r'ExtResource\("([^"]+)"\)', val)
                if tm:
                    d["texture"] = ext_paths.get(tm.group(1), "")
            elif key in ("orbit_axis_a", "orbit_axis_b"):
                d[key] = _parse_vec2(val)
            elif key == "is_repulsor":
                d[key] = val.lower() == "true"
            elif key in (
                "visual_diameter",
                "radius",
                "field_radius",
                "gravity_strength",
                "angular_speed",
                "reversal_rate",
                "reversal_phase",
                "crumble_time",
                "respawn_time",
                "orbit_period",
                "orbit_phase",
                "launch_sector_boost",
                "launch_sector_angle_deg",
                "launch_sector_half_width_deg",
            ):
                d[key] = float(val)
        sub_defs[sid] = d

    level_number = 0
    level_id = ""
    challenge_type = ""
    challenge_sector = 0
    unlock_lanterns = 0
    display_code = ""
    display_title = ""
    time_limit = 0.0
    seal_id = ""
    design_id = p.stem
    start_planet = "Start"
    finish_planet = "Finish"
    lantern_planets: list[str] = []
    map_padding = 350.0
    bg_override = -1

    base_ids = [eid for eid, ep in ext_paths.items() if ep.endswith("level_base.tscn")]
    base_pat = "|".join(re.escape(eid) for eid in base_ids) if base_ids else "base"
    root_m = re.search(
        rf'\[node name="[^"]+"[^\]]*instance=ExtResource\("(?:{base_pat})"\)[^\]]*\](.*?)(?=\n\[|\Z)',
        txt,
        re.S,
    )
    if root_m:
        body = root_m.group(1)
        if nm := re.search(r"^level_number\s*=\s*(\d+)", body, re.M):
            level_number = int(nm.group(1))
        if m_id := re.search(r'^level_id\s*=\s*"([^"]*)"', body, re.M):
            level_id = m_id.group(1)
        if m_ct := re.search(r'^challenge_type\s*=\s*"([^"]*)"', body, re.M):
            challenge_type = m_ct.group(1)
        if m_cs := re.search(r"^challenge_sector\s*=\s*(\d+)", body, re.M):
            challenge_sector = int(m_cs.group(1))
        if m_ul := re.search(r"^unlock_lanterns\s*=\s*(\d+)", body, re.M):
            unlock_lanterns = int(m_ul.group(1))
        if m_dc := re.search(r'^display_code\s*=\s*"([^"]*)"', body, re.M):
            display_code = m_dc.group(1)
        if m_dt := re.search(r'^display_title\s*=\s*"([^"]*)"', body, re.M):
            display_title = m_dt.group(1)
        if m_tl := re.search(r"^time_limit\s*=\s*([-+0-9.eE]+)", body, re.M):
            time_limit = float(m_tl.group(1))
        if m_si := re.search(r'^seal_id\s*=\s*"([^"]*)"', body, re.M):
            seal_id = m_si.group(1)
        if dm := re.search(r'^metadata/_design_id\s*=\s*"([^"]+)"', body, re.M):
            design_id = dm.group(1)
        if sm := re.search(r'^start_planet\s*=\s*NodePath\("Planets/([^"]+)"\)', body, re.M):
            start_planet = sm.group(1)
        if fm := re.search(r'^finish_planet\s*=\s*NodePath\("Planets/([^"]+)"\)', body, re.M):
            finish_planet = fm.group(1)
        if pm := re.search(r"^map_padding\s*=\s*([-+0-9.eE]+)", body, re.M):
            map_padding = float(pm.group(1))
        if bm := re.search(r"^background_sector_override\s*=\s*(-?\d+)", body, re.M):
            bg_override = int(bm.group(1))
        if lm := re.search(r"^lantern_planets\s*=\s*\[([^\]]*)\]", body, re.M):
            lantern_planets = re.findall(r'NodePath\("Planets/([^"]+)"\)', lm.group(1))

    planets: list[PlanetSpec] = []
    for m in re.finditer(r'\[node name="([^"]+)" parent="Planets"[^\]]*\](.*?)(?=\n\[|\Z)', txt, re.S):
        name, body = m.group(1), m.group(2)
        pos_m = re.search(r"^position\s*=\s*(.+)$", body, re.M)
        x, y = _parse_vec2(pos_m.group(1)) if pos_m else (0.0, 0.0)
        def_m = re.search(r'SubResource\("([^"]+)"\)', body)
        d = dict(sub_defs.get(def_m.group(1), {})) if def_m else {}
        planets.append(PlanetSpec(name=name, x=x, y=y, **d))

    return LevelSpec(
        level_number=level_number,
        level_id=level_id,
        challenge_type=challenge_type,
        challenge_sector=challenge_sector,
        unlock_lanterns=unlock_lanterns,
        display_code=display_code,
        display_title=display_title,
        time_limit=time_limit,
        seal_id=seal_id,
        design_id=design_id,
        name=p.stem,
        start_planet=start_planet,
        finish_planet=finish_planet,
        lantern_planets=lantern_planets,
        planets=planets,
        map_padding=map_padding,
        background_sector_override=bg_override,
    )


def _fmt_float(v: float) -> str:
    if abs(v - round(v)) < 1e-6:
        return f"{round(v)}.0"
    return f"{v:.4f}".rstrip("0").rstrip(".")


def export_tscn(spec: LevelSpec, path: str | Path) -> Path:
    spec.assign_archetype_textures()
    errors = spec.validate()
    if errors:
        raise ValueError("Invalid LevelSpec for export: " + "; ".join(errors))

    textures: list[str] = []
    tex_ids: dict[str, str] = {}
    for p in spec.planets:
        if p.texture not in tex_ids:
            tid = f"tex_{len(textures) + 1}"
            tex_ids[p.texture] = tid
            textures.append(p.texture)

    lines: list[str] = [
        "[gd_scene format=3]",
        "",
        '[ext_resource type="PackedScene" path="res://scenes/level_base.tscn" id="base"]',
        '[ext_resource type="PackedScene" path="res://scenes/planet.tscn" id="planet"]',
        '[ext_resource type="Script" path="res://scripts/planet_def.gd" id="definition"]',
    ]
    for tex in textures:
        lines.append(f'[ext_resource type="Texture2D" path="{tex}" id="{tex_ids[tex]}"]')
    lines.append("")

    for p in spec.planets:
        lines.append(f'[sub_resource type="Resource" id="def_{p.name}"]')
        lines.append('script = ExtResource("definition")')
        lines.append(f'texture = ExtResource("{tex_ids[p.texture]}")')
        lines.append(f"visual_diameter = {_fmt_float(p.visual_diameter)}")
        lines.append(f"radius = {_fmt_float(p.radius)}")
        lines.append(f"field_radius = {_fmt_float(p.field_radius)}")
        lines.append(f"gravity_strength = {_fmt_float(p.gravity_strength)}")
        lines.append(f"angular_speed = {_fmt_float(p.angular_speed)}")
        if p.reversal_rate > 0.0:
            lines.append(f"reversal_rate = {_fmt_float(p.reversal_rate)}")
        if abs(p.reversal_phase) > 1e-6:
            lines.append(f"reversal_phase = {_fmt_float(p.reversal_phase)}")
        if p.crumble_time > 0.0:
            lines.append(f"crumble_time = {_fmt_float(p.crumble_time)}")
            lines.append(f"respawn_time = {_fmt_float(p.respawn_time)}")
        if p.is_repulsor:
            lines.append("is_repulsor = true")
        if p.is_moving:
            lines.append(f"orbit_axis_a = Vector2({_fmt_float(p.orbit_axis_a[0])}, {_fmt_float(p.orbit_axis_a[1])})")
            lines.append(f"orbit_axis_b = Vector2({_fmt_float(p.orbit_axis_b[0])}, {_fmt_float(p.orbit_axis_b[1])})")
            lines.append(f"orbit_period = {_fmt_float(p.orbit_period)}")
            if abs(p.orbit_phase) > 1e-6:
                lines.append(f"orbit_phase = {_fmt_float(p.orbit_phase)}")
        if p.has_launch_sector:
            lines.append(f"launch_sector_boost = {_fmt_float(p.launch_sector_boost)}")
            lines.append(f"launch_sector_angle_deg = {_fmt_float(p.launch_sector_angle_deg)}")
            lines.append(f"launch_sector_half_width_deg = {_fmt_float(p.launch_sector_half_width_deg)}")
        lines.append("")

    if spec.level_id:
        root_name = f"Bonus{spec.level_id.upper()}"
    else:
        root_name = f"Level{spec.level_number:02d}" if spec.level_number > 0 else "LevelLabExport"
    lantern_arr = ", ".join(f'NodePath("Planets/{n}")' for n in spec.lantern_planets)
    lines.append(
        f'[node name="{root_name}" node_paths=PackedStringArray("start_planet", "finish_planet", "lantern_planets") instance=ExtResource("base")]'
    )
    lines.append(f"level_number = {spec.level_number}")
    if spec.level_id:
        lines.append(f'level_id = "{spec.level_id}"')
    if spec.challenge_type:
        lines.append(f'challenge_type = "{spec.challenge_type}"')
    if spec.challenge_sector > 0:
        lines.append(f"challenge_sector = {spec.challenge_sector}")
    if spec.unlock_lanterns > 0:
        lines.append(f"unlock_lanterns = {spec.unlock_lanterns}")
    if spec.display_code:
        lines.append(f'display_code = "{spec.display_code}"')
    if spec.display_title:
        lines.append(f'display_title = "{spec.display_title}"')
    if spec.time_limit > 0.0:
        lines.append(f"time_limit = {_fmt_float(spec.time_limit)}")
    if spec.seal_id:
        lines.append(f'seal_id = "{spec.seal_id}"')
    if spec.background_sector_override >= 0:
        lines.append(f"background_sector_override = {spec.background_sector_override}")
    if abs(spec.map_padding - 350.0) > 1e-6:
        lines.append(f"map_padding = {_fmt_float(spec.map_padding)}")
    lines.append(f'start_planet = NodePath("Planets/{spec.start_planet}")')
    lines.append(f'finish_planet = NodePath("Planets/{spec.finish_planet}")')
    lines.append(f"lantern_planets = [{lantern_arr}]")
    lines.append(f'metadata/_design_id = "{spec.design_id}"')
    lines.append("")

    for p in spec.planets:
        lines.append(f'[node name="{p.name}" parent="Planets" instance=ExtResource("planet")]')
        lines.append(f"position = Vector2({_fmt_float(p.x)}, {_fmt_float(p.y)})")
        lines.append(f'definition = SubResource("def_{p.name}")')
        lines.append("")

    start = spec.planet_map()[spec.start_planet]
    hero_x = start.x
    hero_y = start.y - (start.radius + HERO_SURFACE_CLEARANCE)
    lines.append('[node name="Hero" parent="." index="5"]')
    lines.append(f"position = Vector2({_fmt_float(hero_x)}, {_fmt_float(hero_y)})")
    lines.append("")
    lines.append('[editable path="Hero"]')

    out = Path(path)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return out
