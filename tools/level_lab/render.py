from __future__ import annotations

import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

from .analyzer import AnalysisResult
from .physics import calculate_world_bounds, planet_orbit_pos

BG_COLOR = (13, 17, 28, 255)
PANEL_BG = (20, 26, 42, 255)
GRID_COLOR = (30, 39, 60, 255)
TEXT_COLOR = (232, 238, 250, 255)
MUTED_TEXT = (150, 165, 195, 255)

ARCHETYPE_COLORS = {
    "start": (78, 189, 134, 255),
    "finish": (250, 212, 92, 255),
    "giant": (229, 92, 92, 255),
    "repulsor": (236, 98, 168, 255),
    "fragile": (118, 224, 245, 255),
    "moving": (166, 146, 255, 255),
    "catapult": (255, 176, 66, 255),
    "light": (152, 225, 200, 255),
    "neutral": (122, 160, 224, 255),
}


def _charge_color(ratio: float) -> tuple[int, int, int, int]:
    if ratio < 0.42:
        return (96, 224, 255, 235)  # cyan = short precision charge
    if ratio < 0.78:
        return (110, 235, 145, 235)  # green = medium charge
    return (255, 160, 74, 235)  # orange = full charge


def render_level_tile(result: AnalysisResult, width: int = 720, height: int = 440) -> Image.Image:
    spec = result.spec
    img = Image.new("RGBA", (width, height), BG_COLOR)
    overlay = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    odraw = ImageDraw.Draw(overlay)
    font = ImageFont.load_default()

    header_h = 30
    footer_h = 48
    pad = 16
    plot_w = width - 2 * pad
    plot_h = height - header_h - footer_h - 2 * pad

    bounds = calculate_world_bounds(spec)
    bw = max(bounds[2] - bounds[0], 1.0)
    bh = max(bounds[3] - bounds[1], 1.0)
    scale = min(plot_w / bw, plot_h / bh)
    off_x = pad + (plot_w - bw * scale) * 0.5 - bounds[0] * scale
    off_y = header_h + pad + (plot_h - bh * scale) * 0.5 - bounds[1] * scale

    def to_px(wx: float, wy: float) -> tuple[float, float]:
        return (wx * scale + off_x, wy * scale + off_y)

    # Subtle grid
    step_world = 1000.0
    gx = math.floor(bounds[0] / step_world) * step_world
    while gx <= bounds[2]:
        x0, _ = to_px(gx, bounds[1])
        draw.line([(x0, header_h), (x0, height - footer_h)], fill=GRID_COLOR, width=1)
        gx += step_world
    gy = math.floor(bounds[1] / step_world) * step_world
    while gy <= bounds[3]:
        _, y0 = to_px(bounds[0], gy)
        draw.line([(0, y0), (width, y0)], fill=GRID_COLOR, width=1)
        gy += step_world

    # 1. Gravity fields & moving orbits
    for p in spec.planets:
        kind = p.archetype(spec.start_planet, spec.finish_planet)
        col = ARCHETYPE_COLORS.get(kind, ARCHETYPE_COLORS["neutral"])
        cx, cy = to_px(p.x, p.y)
        fr = p.field_radius * scale
        fill_col = (col[0], col[1], col[2], 24 if not p.is_repulsor else 36)
        ring_col = (col[0], col[1], col[2], 95)
        odraw.ellipse([cx - fr, cy - fr, cx + fr, cy + fr], fill=fill_col, outline=ring_col, width=1)

        if p.is_moving:
            pts = []
            for k in range(33):
                ox, oy = planet_orbit_pos(p, p.orbit_period * k / 32.0)
                pts.append(to_px(ox, oy))
            odraw.line(pts, fill=(180, 160, 255, 160), width=2)

    # 2. Simulated route trajectories
    for r_idx, route in enumerate(result.routes[:2]):
        line_w = 3 if r_idx == 0 else 2
        for a, b in zip(route, route[1:]):
            edge = result.edges.get((a, b))
            if not edge or not edge.sample_points:
                continue
            pts = [to_px(wx, wy) for wx, wy in edge.sample_points]
            col = _charge_color(edge.best_charge_ratio)
            if r_idx > 0:
                col = (col[0], col[1], col[2], 145)
            if len(pts) >= 2:
                odraw.line(pts, fill=col, width=line_w)

    # 3. Launch window arcs & planets
    lantern_set = set(spec.lantern_planets)
    for p in spec.planets:
        kind = p.archetype(spec.start_planet, spec.finish_planet)
        col = ARCHETYPE_COLORS.get(kind, ARCHETYPE_COLORS["neutral"])
        cx, cy = to_px(p.x, p.y)
        pr = max(4.0, p.radius * scale)

        # Draw launch sector arc
        if p.has_launch_sector:
            a0 = p.launch_sector_angle_deg - p.launch_sector_half_width_deg
            a1 = p.launch_sector_angle_deg + p.launch_sector_half_width_deg
            sr = pr + 4.0
            odraw.arc([cx - sr, cy - sr, cx + sr, cy + sr], start=a0, end=a1, fill=(255, 209, 102, 240), width=3)

        # Draw reversal indicator ring
        if p.is_reversing:
            rr = pr + 3.0
            odraw.ellipse([cx - rr, cy - rr, cx + rr, cy + rr], outline=(255, 200, 87, 210), width=2)

        # Draw planet body
        odraw.ellipse([cx - pr, cy - pr, cx + pr, cy + pr], fill=col, outline=(255, 255, 255, 190), width=1)

        if p.name in lantern_set:
            lr = pr + 5.0
            odraw.ellipse([cx - lr, cy - lr, cx + lr, cy + lr], outline=(255, 232, 110, 230), width=2)

        label = p.name[:12]
        odraw.text((cx - pr, cy - pr - 11), label, fill=TEXT_COLOR, font=font)

    img = Image.alpha_composite(img, overlay)
    draw = ImageDraw.Draw(img)

    # Header bar
    draw.rectangle([0, 0, width, header_h], fill=PANEL_BG)
    status = "PASS" if result.passed_hard_gates else "FAIL"
    status_col = (105, 230, 145, 255) if result.passed_hard_gates else (245, 105, 105, 255)
    title = f"{spec.name} ({spec.design_id})  score={result.quality_score:.1f}"
    draw.text((10, 9), title, fill=TEXT_COLOR, font=font)
    draw.text((width - 54, 9), status, fill=status_col, font=font)

    # Footer bar with key metrics
    draw.rectangle([0, height - footer_h, width, height], fill=PANEL_BG)
    m = result.metrics
    line1 = (
        f"routes={m.get('distinct_routes_count', 0)}  hops={m.get('min_hops_to_finish', -1)}  "
        f"cheese={m.get('full_charge_cheese_ratio', 0.0):.0%}  "
        f"maxFly={m.get('max_flight_distance_px', 0):.0f}px  "
        f"void={m.get('open_void_flight_ratio', 0.0):.0%}  "
        f"dir={m.get('direction_deg', 0):.0f}deg"
    )
    issue_txt = result.issues[0][:92] if result.issues else "All design gates OK (cyan=short, green=mid, orange=full charge)"
    draw.text((10, height - footer_h + 7), line1, fill=TEXT_COLOR, font=font)
    draw.text((10, height - footer_h + 25), issue_txt, fill=MUTED_TEXT, font=font)

    return img.convert("RGB")


def render_contact_sheet(
    results: list[AnalysisResult],
    out_path: str | Path,
    cols: int = 2,
    tile_width: int = 720,
    tile_height: int = 440,
) -> Path:
    out = Path(out_path)
    out.parent.mkdir(parents=True, exist_ok=True)
    if not results:
        Image.new("RGB", (tile_width, tile_height), BG_COLOR[:3]).save(out)
        return out

    cols = max(1, min(cols, len(results)))
    rows = math.ceil(len(results) / cols)
    gap = 12
    sheet_w = cols * tile_width + (cols + 1) * gap
    sheet_h = rows * tile_height + (rows + 1) * gap
    sheet = Image.new("RGB", (sheet_w, sheet_h), (8, 10, 18))

    for i, res in enumerate(results):
        tile = render_level_tile(res, tile_width, tile_height)
        r, c = divmod(i, cols)
        sheet.paste(tile, (gap + c * (tile_width + gap), gap + r * (tile_height + gap)))

    sheet.save(out)
    return out
