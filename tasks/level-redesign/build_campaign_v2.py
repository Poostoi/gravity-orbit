#!/usr/bin/env python3
from __future__ import annotations

import json
import math
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

from tools.level_lab.analyzer import AnalysisResult, analyze_level, compare_campaign_diversity
from tools.level_lab.io import export_tscn, save_level_json
from tools.level_lab.models import (
    ASTEROID_TEXTURE,
    FINISH_TEXTURE,
    FRAGILE_TEXTURE,
    NEUTRAL_TEXTURES,
    START_TEXTURE,
    LevelSpec,
    PlanetSpec,
)

SPECS_DIR = ROOT / "tasks/level-redesign/specs"
LEVELS_DIR = ROOT / "game/scenes/levels"


def _tex(idx: int) -> str:
    return NEUTRAL_TEXTURES[idx % len(NEUTRAL_TEXTURES)]


def make_planet(
    name: str,
    x: float,
    y: float,
    *,
    radius: float = 145.0,
    field_radius: float = 395.0,
    gravity: float = 1380.0,
    angular_speed: float = 1.50,
    reversal_rate: float = 0.0,
    reversal_phase: float = 0.0,
    crumble_time: float = 0.0,
    respawn_time: float = 3.2,
    orbit_a: tuple[float, float] = (0.0, 0.0),
    orbit_b: tuple[float, float] = (0.0, 0.0),
    orbit_period: float = 0.0,
    orbit_phase: float = 0.0,
    tex_idx: int = 0,
    role: str = "",
) -> PlanetSpec:
    if name == "Start":
        texture = START_TEXTURE
    elif name == "Finish":
        texture = FINISH_TEXTURE
    elif crumble_time > 0.0:
        texture = FRAGILE_TEXTURE
    elif orbit_period > 0.0:
        texture = ASTEROID_TEXTURE
    else:
        texture = _tex(tex_idx)
    return PlanetSpec(
        name=name,
        x=round(x, 1),
        y=round(y, 1),
        radius=radius,
        field_radius=field_radius,
        gravity_strength=gravity,
        angular_speed=angular_speed,
        reversal_rate=reversal_rate,
        reversal_phase=reversal_phase,
        crumble_time=crumble_time,
        respawn_time=respawn_time,
        is_repulsor=False,
        orbit_axis_a=orbit_a,
        orbit_axis_b=orbit_b,
        orbit_period=orbit_period,
        orbit_phase=orbit_phase,
        texture=texture,
        role=role,
    )


def rotate_spec(spec: LevelSpec, angle_deg: float) -> LevelSpec:
    if abs(angle_deg) < 1e-6:
        return spec
    rad = math.radians(angle_deg)
    c, s = math.cos(rad), math.sin(rad)

    def rot_pt(x: float, y: float) -> tuple[float, float]:
        return (round(x * c - y * s, 1), round(x * s + y * c, 1))

    for p in spec.planets:
        p.x, p.y = rot_pt(p.x, p.y)
        if p.is_moving:
            p.orbit_axis_a = rot_pt(p.orbit_axis_a[0], p.orbit_axis_a[1])
            p.orbit_axis_b = rot_pt(p.orbit_axis_b[0], p.orbit_axis_b[1])
    return spec


# --- СЕКТОР 1: БАЗА (L01-L05) ---

def build_level_01() -> LevelSpec:
    # Первый импульс: спокойная дуга, 6 планет, шаг ~1080 px (vis=1.0, 3+ хопов)
    return LevelSpec(
        level_number=1,
        design_id="L-01-IMPULSE",
        name="level_01_first_impulse",
        start_planet="Start",
        finish_planet="Finish",
        lantern_planets=["HighOrb"],
        macro_shape="diagonal_ne",
        planets=[
            make_planet("Start", 0, 1400, radius=150, field_radius=400, gravity=1380, angular_speed=1.25),
            make_planet("Step1", 1080, 1180, radius=155, field_radius=425, gravity=1460, angular_speed=-1.25, tex_idx=0),
            make_planet("HighOrb", 2140, 560, radius=145, field_radius=400, gravity=1380, angular_speed=1.30, tex_idx=1),
            make_planet("LowOrb", 2220, 1460, radius=145, field_radius=400, gravity=1380, angular_speed=1.25, tex_idx=2),
            make_planet("Step2", 3360, 1020, radius=155, field_radius=425, gravity=1460, angular_speed=-1.25, tex_idx=3),
            make_planet("Finish", 4580, 620, radius=165, field_radius=430, gravity=1500, angular_speed=1.10),
        ],
    )


def build_level_02() -> LevelSpec:
    # Сила заряда: близкий прыжок (CloseStep) + развилка, без 2-хоп шортката, TopArc выше старта
    spec = LevelSpec(
        level_number=2,
        design_id="L-02-CHARGE-DOSE",
        name="level_02_charge_dose",
        start_planet="Start",
        finish_planet="Finish",
        lantern_planets=["TopArc", "MidTurn"],
        macro_shape="arc_down",
        planets=[
            make_planet("Start", 0, 0, radius=145, field_radius=395, gravity=1380, angular_speed=1.45),
            make_planet("CloseStep", 860, 40, radius=140, field_radius=385, gravity=1420, angular_speed=-1.45, tex_idx=0),
            make_planet("TopArc", 1560, -920, radius=140, field_radius=390, gravity=1380, angular_speed=1.50, tex_idx=1),
            make_planet("MidTurn", 1780, 240, radius=140, field_radius=385, gravity=1360, angular_speed=1.45, tex_idx=2),
            make_planet("Step3", 3020, -40, radius=145, field_radius=395, gravity=1380, angular_speed=-1.50, tex_idx=3),
            make_planet("Step4", 4380, 140, radius=145, field_radius=395, gravity=1380, angular_speed=1.45, tex_idx=4),
            make_planet("Finish", 5720, -80, radius=165, field_radius=430, gravity=1480, angular_speed=-1.20),
        ],
    )
    return rotate_spec(spec, 14.0)


def build_level_03() -> LevelSpec:
    # Быстрые разнонаправленные планеты: подъём вверх (-58 deg)
    spec = LevelSpec(
        level_number=3,
        design_id="L-03-SPIN-LEAD",
        name="level_03_spin_lead",
        start_planet="Start",
        finish_planet="Finish",
        lantern_planets=["FastLeft", "FastRight"],
        macro_shape="climb_up",
        planets=[
            make_planet("Start", 0, 0, radius=145, field_radius=395, gravity=1380, angular_speed=2.00),
            make_planet("Spin1", 920, 40, radius=145, field_radius=395, gravity=1380, angular_speed=-2.15, tex_idx=0),
            make_planet("FastLeft", 1760, -520, radius=142, field_radius=390, gravity=1360, angular_speed=2.25, tex_idx=1),
            make_planet("FastRight", 1820, 520, radius=142, field_radius=390, gravity=1360, angular_speed=-2.25, tex_idx=2),
            make_planet("UpperHub", 2720, -20, radius=145, field_radius=395, gravity=1400, angular_speed=2.10, tex_idx=3),
            make_planet("PreFin", 3640, 80, radius=145, field_radius=395, gravity=1380, angular_speed=-2.05, tex_idx=4),
            make_planet("Finish", 4580, -40, radius=165, field_radius=430, gravity=1480, angular_speed=1.25),
        ],
    )
    return rotate_spec(spec, -36.0)


def build_level_04() -> LevelSpec:
    # Два дальних перелёта: длинный дрейф на малом заряде (>= 1050 px) + длинный бросок
    spec = LevelSpec(
        level_number=4,
        design_id="L-04-LONG-FLIGHTS",
        name="level_04_two_long_flights",
        start_planet="Start",
        finish_planet="Finish",
        lantern_planets=["DriftIsland", "PowerIsle"],
        macro_shape="s_curve",
        planets=[
            make_planet("Start", 0, 0, radius=140, field_radius=345, gravity=1080, angular_speed=1.45),
            make_planet("DriftIsland", 1560, -80, radius=155, field_radius=420, gravity=1420, angular_speed=-1.55, tex_idx=0),
            make_planet("MidLow", 1040, 740, radius=145, field_radius=395, gravity=1360, angular_speed=1.60, tex_idx=1),
            make_planet("LaunchPad", 2380, 520, radius=145, field_radius=395, gravity=1380, angular_speed=-1.70, tex_idx=2),
            make_planet("PowerIsle", 3540, -340, radius=155, field_radius=420, gravity=1440, angular_speed=1.60, tex_idx=3),
            make_planet("TurnTop", 4560, 80, radius=145, field_radius=395, gravity=1380, angular_speed=-1.55, tex_idx=4),
            make_planet("Finish", 5620, -140, radius=165, field_radius=430, gravity=1480, angular_speed=1.20),
        ],
    )
    return rotate_spec(spec, -158.0)


def build_level_05() -> LevelSpec:
    # Финал Сектора 1: ромб, 9 планет, 3 фонаря, 3+ хопов
    spec = LevelSpec(
        level_number=5,
        design_id="L-05-SECTOR1-FINALE",
        name="level_05_free_route",
        start_planet="Start",
        finish_planet="Finish",
        lantern_planets=["TopDrift", "MidStar", "BotFast"],
        macro_shape="diamond_split",
        planets=[
            make_planet("Start", 0, 0, radius=140, field_radius=350, gravity=1120, angular_speed=1.60),
            make_planet("TopGate", 880, -480, radius=140, field_radius=350, gravity=1120, angular_speed=-1.80, tex_idx=0),
            make_planet("BotGate", 880, 520, radius=145, field_radius=395, gravity=1360, angular_speed=2.00, tex_idx=1),
            make_planet("TopDrift", 2160, -640, radius=150, field_radius=410, gravity=1400, angular_speed=1.70, tex_idx=2),
            make_planet("MidStar", 1740, 0, radius=145, field_radius=395, gravity=1360, angular_speed=-2.05, tex_idx=3),
            make_planet("BotFast", 2160, 640, radius=145, field_radius=395, gravity=1360, angular_speed=-2.10, tex_idx=4),
            make_planet("MergeHub", 3120, -40, radius=145, field_radius=400, gravity=1380, angular_speed=1.80, tex_idx=5),
            make_planet("PreFin", 4080, -420, radius=145, field_radius=395, gravity=1380, angular_speed=-1.70, tex_idx=0),
            make_planet("Finish", 5060, -100, radius=165, field_radius=430, gravity=1480, angular_speed=1.25),
        ],
    )
    return rotate_spec(spec, -72.0)


# --- СЕКТОР 2: МАЯТНИК (L06-L10) ---

def build_level_06() -> LevelSpec:
    # Точка разворота: чистое знакомство с маятником + длинный дрейф к финишу
    spec = LevelSpec(
        level_number=6,
        design_id="L-06-PENDULUM-INTRO",
        name="level_06_turning_point",
        start_planet="Start",
        finish_planet="Finish",
        lantern_planets=["HighSide", "LowSide"],
        macro_shape="arc_up",
        planets=[
            make_planet("Start", 0, 0, radius=145, field_radius=395, gravity=1380, angular_speed=1.50),
            make_planet("Pend1", 960, -80, radius=140, field_radius=375, gravity=1340, angular_speed=2.80, reversal_rate=2.25, tex_idx=0),
            make_planet("HighSide", 1920, -620, radius=142, field_radius=390, gravity=1360, angular_speed=-1.70, tex_idx=1),
            make_planet("LowSide", 1960, 440, radius=142, field_radius=390, gravity=1360, angular_speed=1.70, tex_idx=2),
            make_planet("Pend2", 2920, -120, radius=140, field_radius=375, gravity=1340, angular_speed=-2.80, reversal_rate=2.25, tex_idx=3),
            make_planet("PreFin", 3920, 140, radius=140, field_radius=350, gravity=1120, angular_speed=1.55, tex_idx=4),
            make_planet("Finish", 5480, -120, radius=165, field_radius=430, gravity=1480, angular_speed=-1.20),
        ],
    )
    return rotate_spec(spec, -24.0)


def build_level_07() -> LevelSpec:
    # Маятник + разный заряд
    spec = LevelSpec(
        level_number=7,
        design_id="L-07-PENDULUM-CHARGE",
        name="level_07_pendulum_and_charge",
        start_planet="Start",
        finish_planet="Finish",
        lantern_planets=["ShortStop", "FarArc"],
        macro_shape="diagonal_se",
        planets=[
            make_planet("Start", 0, 0, radius=145, field_radius=395, gravity=1380, angular_speed=1.60),
            make_planet("PendA", 920, -120, radius=140, field_radius=375, gravity=1340, angular_speed=2.80, reversal_rate=2.25, tex_idx=0),
            make_planet("ShortStop", 1620, -640, radius=130, field_radius=350, gravity=1220, angular_speed=-1.75, tex_idx=1),
            make_planet("FarArc", 1880, 520, radius=145, field_radius=395, gravity=1380, angular_speed=1.70, tex_idx=2),
            make_planet("PendB", 2860, 120, radius=140, field_radius=375, gravity=1340, angular_speed=-2.80, reversal_rate=2.25, tex_idx=3),
            make_planet("PreFin", 3860, 320, radius=145, field_radius=395, gravity=1380, angular_speed=1.70, tex_idx=4),
            make_planet("Finish", 4880, 60, radius=165, field_radius=430, gravity=1480, angular_speed=-1.20),
        ],
    )
    return rotate_spec(spec, 22.0)


def build_level_08() -> LevelSpec:
    # Маятник + дальние перелёты (горизонтальный дрейф влево!)
    spec = LevelSpec(
        level_number=8,
        design_id="L-08-PENDULUM-LONG",
        name="level_08_pendulum_long_flights",
        start_planet="Start",
        finish_planet="Finish",
        lantern_planets=["DriftIsland", "HighBridge", "LowCatch"],
        macro_shape="climb_up",
        planets=[
            make_planet("Start", 0, 0, radius=145, field_radius=395, gravity=1380, angular_speed=1.55),
            make_planet("PendDrift", 920, -120, radius=140, field_radius=345, gravity=1100, angular_speed=2.55, reversal_rate=2.15, tex_idx=0),
            make_planet("DriftIsland", 2240, -420, radius=155, field_radius=420, gravity=1420, angular_speed=-1.70, tex_idx=1),
            make_planet("LowCatch", 1780, 560, radius=142, field_radius=390, gravity=1360, angular_speed=1.80, tex_idx=2),
            make_planet("PendHigh", 3120, 140, radius=140, field_radius=375, gravity=1340, angular_speed=-2.80, reversal_rate=2.25, tex_idx=3),
            make_planet("HighBridge", 4080, -440, radius=145, field_radius=400, gravity=1380, angular_speed=1.65, tex_idx=4),
            make_planet("PreFin", 4760, 220, radius=145, field_radius=395, gravity=1380, angular_speed=-1.70, tex_idx=5),
            make_planet("Finish", 5740, -120, radius=165, field_radius=430, gravity=1480, angular_speed=1.25),
        ],
    )
    return rotate_spec(spec, -172.0)


def build_level_09() -> LevelSpec:
    # Каскад маятников: широкие окна (median >= 12), 2 ветки
    spec = LevelSpec(
        level_number=9,
        design_id="L-09-PENDULUM-CASCADE",
        name="level_09_pendulum_cascade",
        start_planet="Start",
        finish_planet="Finish",
        lantern_planets=["PendChain1", "PendChain2", "FastBypass"],
        macro_shape="s_curve",
        planets=[
            make_planet("Start", 0, 0, radius=145, field_radius=395, gravity=1380, angular_speed=1.65),
            make_planet("Entry", 920, 80, radius=145, field_radius=400, gravity=1380, angular_speed=-1.70, tex_idx=0),
            make_planet("PendChain1", 1780, -460, radius=142, field_radius=375, gravity=1340, angular_speed=2.80, reversal_rate=2.25, tex_idx=1),
            make_planet("FastBypass", 1820, 660, radius=145, field_radius=395, gravity=1380, angular_speed=-2.15, tex_idx=2),
            make_planet("PendChain2", 2740, -520, radius=142, field_radius=375, gravity=1340, angular_speed=-2.80, reversal_rate=2.25, tex_idx=3),
            make_planet("MidAnchor", 2800, 600, radius=145, field_radius=395, gravity=1380, angular_speed=2.05, tex_idx=4),
            make_planet("PendChain3", 3720, 40, radius=142, field_radius=375, gravity=1340, angular_speed=2.80, reversal_rate=2.25, tex_idx=5),
            make_planet("Finish", 4680, 320, radius=165, field_radius=430, gravity=1480, angular_speed=-1.25),
        ],
    )
    return rotate_spec(spec, -118.0)


def build_level_10() -> LevelSpec:
    # Финал Сектора 2: Часовой механизм (синтез Базы + Маятников)
    spec = LevelSpec(
        level_number=10,
        design_id="L-10-SECTOR2-FINALE",
        name="level_10_clockwork",
        start_planet="Start",
        finish_planet="Finish",
        lantern_planets=["ClockTop", "ClockMid", "ClockBot"],
        macro_shape="diamond_split",
        planets=[
            make_planet("Start", 0, 0, radius=140, field_radius=350, gravity=1120, angular_speed=1.70),
            make_planet("PendEntry", 920, -40, radius=140, field_radius=375, gravity=1340, angular_speed=2.80, reversal_rate=2.25, tex_idx=0),
            make_planet("ClockTop", 1820, -680, radius=140, field_radius=375, gravity=1340, angular_speed=-2.80, reversal_rate=2.25, tex_idx=1),
            make_planet("ClockBot", 1840, 680, radius=140, field_radius=375, gravity=1340, angular_speed=2.80, reversal_rate=2.25, tex_idx=2),
            make_planet("ClockMid", 2680, 0, radius=142, field_radius=390, gravity=1360, angular_speed=-2.15, tex_idx=3),
            make_planet("DriftExit", 3520, -620, radius=140, field_radius=345, gravity=1120, angular_speed=2.50, reversal_rate=2.10, tex_idx=4),
            make_planet("LowBridge", 3480, 580, radius=145, field_radius=395, gravity=1380, angular_speed=-1.90, tex_idx=5),
            make_planet("GateFin", 4460, -60, radius=145, field_radius=395, gravity=1380, angular_speed=1.75, tex_idx=0),
            make_planet("Finish", 5420, -420, radius=165, field_radius=430, gravity=1480, angular_speed=-1.25),
        ],
    )
    return rotate_spec(spec, 142.0)


# --- СЕКТОР 3: ХРУПКИЙ ЛЁД (L11-L15) ---

def build_level_11() -> LevelSpec:
    # Тонкий лёд: широкие окна (median >= 14), спокойный обход vs ледяной путь
    spec = LevelSpec(
        level_number=11,
        design_id="L-11-FRAGILE-INTRO",
        name="level_11_thin_ice",
        start_planet="Start",
        finish_planet="Finish",
        lantern_planets=["Ice1", "Ice2"],
        macro_shape="diagonal_ne",
        planets=[
            make_planet("Start", 0, 0, radius=145, field_radius=395, gravity=1380, angular_speed=1.50),
            make_planet("Entry", 920, -80, radius=145, field_radius=400, gravity=1380, angular_speed=-1.55, tex_idx=0),
            make_planet("Ice1", 1800, -580, radius=142, field_radius=390, gravity=1340, angular_speed=1.65, crumble_time=2.65),
            make_planet("SafeMid", 1860, 460, radius=145, field_radius=400, gravity=1380, angular_speed=-1.60, tex_idx=1),
            make_planet("Ice2", 2740, -680, radius=142, field_radius=390, gravity=1340, angular_speed=-1.70, crumble_time=2.60),
            make_planet("SafeHigh", 2820, 320, radius=145, field_radius=400, gravity=1380, angular_speed=1.65, tex_idx=2),
            make_planet("Ice3", 3700, -180, radius=142, field_radius=390, gravity=1340, angular_speed=1.70, crumble_time=2.55),
            make_planet("Finish", 4640, -420, radius=165, field_radius=430, gravity=1480, angular_speed=-1.25),
        ],
    )
    return rotate_spec(spec, -38.0)


def build_level_12() -> LevelSpec:
    # Лёд + лёгкий заряд и дальний перелёт (crumble_time = 2.38 -> требует partial!)
    spec = LevelSpec(
        level_number=12,
        design_id="L-12-ICE-DISTANCE",
        name="level_12_ice_and_distance",
        start_planet="Start",
        finish_planet="Finish",
        lantern_planets=["CloseHub", "IceDrift", "FarSafe"],
        macro_shape="arc_down",
        planets=[
            make_planet("Start", 0, 0, radius=145, field_radius=395, gravity=1380, angular_speed=1.55),
            make_planet("IceShort", 920, -120, radius=140, field_radius=380, gravity=1300, angular_speed=-1.70, crumble_time=2.25),
            make_planet("CloseHub", 1620, -500, radius=135, field_radius=365, gravity=1300, angular_speed=1.75, tex_idx=0),
            make_planet("IceDrift", 1720, 420, radius=140, field_radius=345, gravity=1100, angular_speed=1.65, crumble_time=2.25),
            make_planet("FarSafe", 3060, -100, radius=155, field_radius=420, gravity=1420, angular_speed=-1.70, tex_idx=1),
            make_planet("LowStep", 2680, 780, radius=142, field_radius=390, gravity=1360, angular_speed=1.75, tex_idx=2),
            make_planet("IceEnd", 3840, 440, radius=140, field_radius=385, gravity=1320, angular_speed=-1.75, crumble_time=2.25),
            make_planet("Finish", 4800, 100, radius=165, field_radius=430, gravity=1480, angular_speed=1.25),
        ],
    )
    return rotate_spec(spec, 16.0)


def build_level_13() -> LevelSpec:
    # Лёд + Маятник
    spec = LevelSpec(
        level_number=13,
        design_id="L-13-ICE-PENDULUM",
        name="level_13_ice_and_pendulum",
        start_planet="Start",
        finish_planet="Finish",
        lantern_planets=["IceEntry", "PendCore", "IceExit"],
        macro_shape="spiral_out",
        planets=[
            make_planet("Start", 0, 0, radius=145, field_radius=395, gravity=1380, angular_speed=1.60),
            make_planet("IceEntry", 920, -140, radius=140, field_radius=385, gravity=1320, angular_speed=-1.80, crumble_time=2.42),
            make_planet("PendCore", 1840, -520, radius=140, field_radius=368, gravity=1320, angular_speed=2.80, reversal_rate=2.25, tex_idx=0),
            make_planet("SafeSide", 1320, 560, radius=145, field_radius=395, gravity=1380, angular_speed=1.75, tex_idx=1),
            make_planet("IceExit", 2780, -720, radius=140, field_radius=385, gravity=1320, angular_speed=-1.85, crumble_time=2.40),
            make_planet("PendLow", 2360, 420, radius=140, field_radius=368, gravity=1320, angular_speed=-2.80, reversal_rate=2.25, tex_idx=2),
            make_planet("PreFin", 3600, -160, radius=145, field_radius=395, gravity=1380, angular_speed=1.80, tex_idx=3),
            make_planet("Finish", 4520, -580, radius=165, field_radius=430, gravity=1480, angular_speed=-1.25),
        ],
    )
    return rotate_spec(spec, -168.0)


def build_level_14() -> LevelSpec:
    # Хрупкий шорткат: быстрая ледяная дуга сверху vs стабильный обход через маятники
    spec = LevelSpec(
        level_number=14,
        design_id="L-14-FRAGILE-SHORTCUT",
        name="level_14_fragile_shortcut",
        start_planet="Start",
        finish_planet="Finish",
        lantern_planets=["IceArc1", "IceArc2", "PendLow2"],
        macro_shape="s_curve",
        planets=[
            make_planet("Start", 0, 0, radius=145, field_radius=395, gravity=1380, angular_speed=1.70),
            make_planet("Gate1", 920, -40, radius=145, field_radius=395, gravity=1380, angular_speed=-1.70, tex_idx=0),
            make_planet("IceArc1", 1740, -600, radius=140, field_radius=385, gravity=1320, angular_speed=1.90, crumble_time=2.40),
            make_planet("IceArc2", 2660, -720, radius=140, field_radius=385, gravity=1320, angular_speed=-1.95, crumble_time=2.38),
            make_planet("IceArc3", 3560, -460, radius=140, field_radius=385, gravity=1320, angular_speed=1.90, crumble_time=2.40),
            make_planet("PendLow1", 1780, 560, radius=140, field_radius=368, gravity=1320, angular_speed=2.80, reversal_rate=2.25, tex_idx=1),
            make_planet("PendLow2", 2720, 640, radius=140, field_radius=368, gravity=1320, angular_speed=-2.80, reversal_rate=2.25, tex_idx=2),
            make_planet("SafeJoin", 3640, 300, radius=145, field_radius=395, gravity=1380, angular_speed=-1.75, tex_idx=3),
            make_planet("Finish", 4580, -80, radius=165, field_radius=430, gravity=1480, angular_speed=1.25),
        ],
    )
    return rotate_spec(spec, -34.0)


def build_level_15() -> LevelSpec:
    # Финал Сектора 3: Ледяной темп (crumble_time = 2.38 -> дозированный заряд со льда!)
    spec = LevelSpec(
        level_number=15,
        design_id="L-15-SECTOR3-FINALE",
        name="level_15_ice_tempo",
        start_planet="Start",
        finish_planet="Finish",
        lantern_planets=["IceTop", "PendHub", "IceBot"],
        macro_shape="diamond_split",
        planets=[
            make_planet("Start", 0, 0, radius=140, field_radius=355, gravity=1140, angular_speed=1.70),
            make_planet("PendStart", 920, -60, radius=140, field_radius=368, gravity=1320, angular_speed=2.80, reversal_rate=2.25, tex_idx=0),
            make_planet("IceTop", 1740, -640, radius=140, field_radius=385, gravity=1320, angular_speed=-1.95, crumble_time=2.25),
            make_planet("IceBot", 1740, 620, radius=140, field_radius=385, gravity=1320, angular_speed=1.95, crumble_time=2.25),
            make_planet("PendHub", 2680, -40, radius=140, field_radius=368, gravity=1320, angular_speed=-2.80, reversal_rate=2.25, tex_idx=1),
            make_planet("IceFast", 3580, -620, radius=140, field_radius=355, gravity=1140, angular_speed=1.95, crumble_time=2.25),
            make_planet("SafeBot", 3540, 580, radius=145, field_radius=395, gravity=1380, angular_speed=-1.85, tex_idx=2),
            make_planet("PreFin", 4480, -100, radius=145, field_radius=395, gravity=1380, angular_speed=1.80, tex_idx=3),
            make_planet("Finish", 5420, 320, radius=165, field_radius=430, gravity=1480, angular_speed=-1.25),
        ],
    )
    return rotate_spec(spec, -154.0)


# --- СЕКТОР 4: ПАРОМЫ И КОЛЬЦЕВОЙ ЛИФТ (L16-L20) ---

def build_level_16() -> LevelSpec:
    # Линейный паром: знакомство с движущейся планетой
    spec = LevelSpec(
        level_number=16,
        design_id="L-16-FERRY-INTRO",
        name="level_16_linear_ferry",
        start_planet="Start",
        finish_planet="Finish",
        lantern_planets=["NorthIsle", "SouthIsle"],
        macro_shape="diagonal_se",
        planets=[
            make_planet("Start", 0, 0, radius=145, field_radius=395, gravity=1380, angular_speed=1.50),
            make_planet("DockA", 980, 100, radius=145, field_radius=395, gravity=1380, angular_speed=-1.55, tex_idx=0),
            make_planet(
                "FerryLine", 1960, 140, radius=142, field_radius=390, gravity=1360, angular_speed=1.35,
                orbit_a=(0.0, 420.0), orbit_b=(0.0, 0.0), orbit_period=12.0,
            ),
            make_planet("NorthIsle", 1960, -760, radius=142, field_radius=390, gravity=1360, angular_speed=-1.60, tex_idx=1),
            make_planet("SouthIsle", 1960, 1040, radius=142, field_radius=390, gravity=1360, angular_speed=1.60, tex_idx=2),
            make_planet("DockB", 2980, 140, radius=145, field_radius=395, gravity=1380, angular_speed=-1.55, tex_idx=3),
            make_planet("PreFin", 4480, -380, radius=145, field_radius=395, gravity=1380, angular_speed=1.50, tex_idx=4),
            make_planet("Finish", 5880, -820, radius=165, field_radius=430, gravity=1480, angular_speed=-1.20),
        ],
    )
    return rotate_spec(spec, -16.0)


def build_level_17() -> LevelSpec:
    # Кольцевой лифт: станции ближе к кольцу (R=620, st_r=1120), длинный выход без 2-хоп шортката
    cx, cy = 2360.0, 0.0
    ring_r = 620.0
    st_r = 1120.0
    spec = LevelSpec(
        level_number=17,
        design_id="L-17-CIRCULAR-LIFT",
        name="level_17_circular_lift",
        start_planet="Start",
        finish_planet="Finish",
        lantern_planets=["StationNorth", "StationSouth", "StationEast"],
        macro_shape="ring_lift",
        planets=[
            make_planet("Start", 0, 140, radius=145, field_radius=395, gravity=1380, angular_speed=1.50),
            make_planet("EntryDock", cx - st_r, cy - 80, radius=145, field_radius=395, gravity=1380, angular_speed=-1.50, tex_idx=0),
            make_planet(
                "RingLift", cx, cy, radius=145, field_radius=395, gravity=1380, angular_speed=1.35,
                orbit_a=(ring_r, 0.0), orbit_b=(0.0, ring_r), orbit_period=16.0,
            ),
            make_planet("StationNorth", cx, cy - st_r, radius=142, field_radius=390, gravity=1360, angular_speed=-1.55, tex_idx=1),
            make_planet("StationSouth", cx, cy + st_r, radius=142, field_radius=390, gravity=1360, angular_speed=1.55, tex_idx=2),
            make_planet("StationEast", cx + st_r, cy - 80, radius=142, field_radius=390, gravity=1360, angular_speed=-1.55, tex_idx=3),
            make_planet("ExitDock", cx + 2580, cy + 120, radius=145, field_radius=395, gravity=1380, angular_speed=1.45, tex_idx=4),
            make_planet("Finish", cx + 4080, cy - 200, radius=165, field_radius=430, gravity=1480, angular_speed=-1.20),
        ],
    )
    return rotate_spec(spec, 24.0)


def build_level_18() -> LevelSpec:
    # Кольцевой лифт + Маятник
    cx, cy = 2360.0, 0.0
    ring_r = 620.0
    st_r = 1120.0
    spec = LevelSpec(
        level_number=18,
        design_id="L-18-LIFT-PENDULUM",
        name="level_18_lift_and_pendulum",
        start_planet="Start",
        finish_planet="Finish",
        lantern_planets=["StationNorth", "PendSouth", "StationEast"],
        macro_shape="ring_lift",
        planets=[
            make_planet("Start", 0, -160, radius=145, field_radius=395, gravity=1380, angular_speed=1.55),
            make_planet("PendWest", cx - st_r, cy + 80, radius=140, field_radius=375, gravity=1340, angular_speed=2.80, reversal_rate=2.25, tex_idx=0),
            make_planet(
                "RingLift", cx, cy, radius=145, field_radius=395, gravity=1380, angular_speed=1.40,
                orbit_a=(ring_r, 0.0), orbit_b=(0.0, ring_r), orbit_period=16.0,
            ),
            make_planet("StationNorth", cx, cy - st_r, radius=142, field_radius=390, gravity=1360, angular_speed=-1.70, tex_idx=1),
            make_planet("PendSouth", cx, cy + st_r, radius=140, field_radius=375, gravity=1340, angular_speed=-2.80, reversal_rate=2.25, tex_idx=2),
            make_planet("StationEast", cx + st_r, cy - 220, radius=142, field_radius=390, gravity=1360, angular_speed=1.75, tex_idx=3),
            make_planet("PendExit", cx + st_r, cy + 440, radius=140, field_radius=375, gravity=1340, angular_speed=2.80, reversal_rate=2.25, tex_idx=4),
            make_planet("ExitDock", cx + 2850, cy + 120, radius=145, field_radius=395, gravity=1380, angular_speed=-1.55, tex_idx=5),
            make_planet("Finish", cx + 4580, cy - 420, radius=165, field_radius=430, gravity=1480, angular_speed=1.20),
        ],
    )
    return rotate_spec(spec, -6.0)


def build_level_19() -> LevelSpec:
    # Пересадка на льду (Лифт + ледяные станции вокруг кольца)
    cx, cy = 2280.0, 0.0
    ring_r = 620.0
    st_r = 1120.0
    spec = LevelSpec(
        level_number=19,
        design_id="L-19-LIFT-ICE",
        name="level_19_ice_transfer",
        start_planet="Start",
        finish_planet="Finish",
        lantern_planets=["IceNorth", "IceSouth", "IceEast"],
        macro_shape="ring_lift",
        planets=[
            make_planet("Start", 0, 180, radius=145, field_radius=395, gravity=1380, angular_speed=1.60),
            make_planet("DockWest", cx - st_r, cy - 100, radius=145, field_radius=395, gravity=1380, angular_speed=-1.70, tex_idx=0),
            make_planet(
                "RingLift", cx, cy, radius=145, field_radius=395, gravity=1380, angular_speed=-1.40,
                orbit_a=(ring_r, 0.0), orbit_b=(0.0, ring_r), orbit_period=15.0,
            ),
            make_planet("IceNorth", cx, cy - st_r, radius=140, field_radius=385, gravity=1320, angular_speed=1.90, crumble_time=2.42),
            make_planet("IceSouth", cx, cy + st_r, radius=140, field_radius=385, gravity=1320, angular_speed=-1.90, crumble_time=2.42),
            make_planet("IceEast", cx + st_r, cy - 260, radius=140, field_radius=385, gravity=1320, angular_speed=1.90, crumble_time=2.42),
            make_planet("SafeExit", cx + st_r, cy + 440, radius=145, field_radius=395, gravity=1380, angular_speed=-1.70, tex_idx=1),
            make_planet("ExitDock", cx + 1960, cy + 120, radius=145, field_radius=395, gravity=1380, angular_speed=1.60, tex_idx=2),
            make_planet("Finish", cx + 3120, cy - 120, radius=165, field_radius=430, gravity=1480, angular_speed=-1.25),
        ],
    )
    return rotate_spec(spec, -12.0)


def build_level_20() -> LevelSpec:
    # Финал Сектора 4: Орбитальный вокзал (Лифт + Линейный паром + Маятник + Лёд)
    cx, cy = 2280.0, 0.0
    ring_r = 620.0
    st_r = 1120.0
    spec = LevelSpec(
        level_number=20,
        design_id="L-20-SECTOR4-FINALE",
        name="level_20_orbital_station",
        start_planet="Start",
        finish_planet="Finish",
        lantern_planets=["IceNorth", "PendSouth", "DriftEast"],
        macro_shape="ring_lift",
        planets=[
            make_planet("Start", 0, 100, radius=140, field_radius=355, gravity=1140, angular_speed=1.70),
            make_planet("PendEntry", cx - st_r, cy - 120, radius=140, field_radius=375, gravity=1340, angular_speed=2.80, reversal_rate=2.25, tex_idx=0),
            make_planet(
                "RingLift", cx, cy, radius=145, field_radius=395, gravity=1380, angular_speed=1.45,
                orbit_a=(ring_r, 0.0), orbit_b=(0.0, ring_r), orbit_period=16.0,
            ),
            make_planet("IceNorth", cx, cy - st_r, radius=140, field_radius=385, gravity=1320, angular_speed=-1.95, crumble_time=2.25),
            make_planet("PendSouth", cx, cy + st_r, radius=140, field_radius=375, gravity=1340, angular_speed=2.80, reversal_rate=2.25, tex_idx=1),
            make_planet("DriftEast", cx + st_r, cy - 260, radius=140, field_radius=350, gravity=1130, angular_speed=-1.75, tex_idx=2),
            make_planet(
                "ShuttleFerry", cx + 2680, cy + 40, radius=142, field_radius=390, gravity=1360, angular_speed=1.45,
                orbit_a=(0.0, 420.0), orbit_b=(0.0, 0.0), orbit_period=12.0,
            ),
            make_planet("IceBridge", cx + 1580, cy + 620, radius=140, field_radius=385, gravity=1320, angular_speed=-1.90, crumble_time=2.25),
            make_planet("Finish", cx + 4350, cy - 180, radius=165, field_radius=430, gravity=1480, angular_speed=-1.25),
        ],
    )
    return rotate_spec(spec, 165.0)


BUILDERS = [
    build_level_01, build_level_02, build_level_03, build_level_04, build_level_05,
    build_level_06, build_level_07, build_level_08, build_level_09, build_level_10,
    build_level_11, build_level_12, build_level_13, build_level_14, build_level_15,
    build_level_16, build_level_17, build_level_18, build_level_19, build_level_20,
]


def main() -> int:
    SPECS_DIR.mkdir(parents=True, exist_ok=True)
    LEVELS_DIR.mkdir(parents=True, exist_ok=True)
    results: list[AnalysisResult] = []
    failed = 0
    for idx, builder in enumerate(BUILDERS, start=1):
        spec = builder()
        res = analyze_level(spec)
        results.append(res)
        m = res.metrics
        spec_path = SPECS_DIR / f"level_{idx:02d}.json"
        save_level_json(spec, spec_path)
        tscn_path = LEVELS_DIR / f"level_{idx:02d}.tscn"
        export_tscn(spec, tscn_path)
        status = "OK" if res.passed_hard_gates else "FAIL"
        if not res.passed_hard_gates:
            failed += 1
        print(
            f"L{idx:02d} [{status}] score={res.quality_score:5.1f} "
            f"n={m['planet_count']:2d} rep={m['repulsor_count']} "
            f"hops={m['min_hops_to_finish']} routes={m['distinct_routes_count']} "
            f"win_min={m['min_window_deg']:4.1f} win_med={m['median_window_deg']:4.1f} "
            f"vis={m['next_hop_visible_ratio']:.2f} void={m['open_void_flight_ratio']:.2f} "
            f"cheese={m['full_charge_cheese_ratio']:.2f} ppref={m['partial_preferred_count']} "
            f"long_p={m['long_partial_flights_count']} long_f={m['long_full_flights_count']} "
            f"dead_l={len(m['dead_end_lanterns'])} dir={m['direction_deg']:6.1f}"
        )
        for iss in res.issues:
            print(f"    -> {iss}")

    camp = compare_campaign_diversity(results)
    print("\nCAMPAIGN:", json.dumps(camp, ensure_ascii=False, indent=2))
    return 1 if failed > 0 else 0


if __name__ == "__main__":
    raise SystemExit(main())
