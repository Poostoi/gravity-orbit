from __future__ import annotations

import json
import math
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
TOOLS_DIR = REPO_ROOT / "tools"
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from level_lab.analyzer import analyze_level, compare_campaign_diversity  # noqa: E402
from level_lab.blocks import MACRO_SHAPES, compile_level_spec  # noqa: E402
from level_lab.io import export_tscn, parse_tscn  # noqa: E402
from level_lab.models import LevelSpec, PlanetSpec  # noqa: E402
from level_lab.physics import (  # noqa: E402
    FastPhysicsWorld,
    calculate_jump_speed,
    planet_orbit_pos,
    planet_rotation_delta,
)
from level_lab.runner import parse_grid_values, run_eval, run_export, run_sweep  # noqa: E402


class TestLevelLabPhysics(unittest.TestCase):
    def test_jump_speed_curve_matches_godot(self) -> None:
        self.assertEqual(calculate_jump_speed(0.20), 0.0)
        self.assertAlmostEqual(calculate_jump_speed(0.25), 300.0, places=5)
        self.assertAlmostEqual(calculate_jump_speed(2.05), 900.0, places=5)
        mid = calculate_jump_speed(1.15)
        self.assertGreater(mid, 300.0)
        self.assertLess(mid, 600.0)

    def test_reversal_and_orbit_math(self) -> None:
        p = PlanetSpec(name="Rev", x=0, y=0, angular_speed=2.0, reversal_rate=1.5)
        delta = planet_rotation_delta(p, 0.0, 2.0)
        expected = 2.0 * (0.25 * 2.0 + 0.75 * math.sin(3.0) / 1.5)
        self.assertAlmostEqual(delta, expected, places=6)

        m = PlanetSpec(name="Ast", x=100, y=200, orbit_axis_a=(50, 0), orbit_axis_b=(0, 30), orbit_period=4.0)
        x0, y0 = planet_orbit_pos(m, 0.0)
        self.assertAlmostEqual(x0, 100.0, places=5)
        self.assertAlmostEqual(y0, 230.0, places=5)
        x1, y1 = planet_orbit_pos(m, 1.0)
        self.assertAlmostEqual(x1, 150.0, places=5)
        self.assertAlmostEqual(y1, 200.0, places=5)


class TestLevelLabIOAndBlocks(unittest.TestCase):
    def test_tscn_roundtrip(self) -> None:
        src = REPO_ROOT / "game/scenes/levels/level_08.tscn"
        spec = parse_tscn(src)
        self.assertEqual(spec.level_number, 8)
        self.assertEqual(spec.start_planet, "Start")
        self.assertEqual(spec.finish_planet, "Finish")
        self.assertTrue(any(p.is_reversing for p in spec.planets))

        with tempfile.TemporaryDirectory() as td:
            out_tscn = Path(td) / "exported_08.tscn"
            export_tscn(spec, out_tscn)
            reparsed = parse_tscn(out_tscn)
            self.assertEqual(len(reparsed.planets), len(spec.planets))
            self.assertEqual(reparsed.lantern_planets, spec.lantern_planets)
            for a, b in zip(spec.planets, reparsed.planets):
                self.assertEqual(a.name, b.name)
                self.assertAlmostEqual(a.x, b.x, places=1)
                self.assertAlmostEqual(a.y, b.y, places=1)
                self.assertAlmostEqual(a.gravity_strength, b.gravity_strength, places=1)

            # Also verify roundtrip for special archetypes (launch_sector, repulsor, fragile, orbit)
            synth = LevelSpec(
                level_number=99,
                name="synth_roundtrip",
                start_planet="Start",
                finish_planet="Finish",
                planets=[
                    PlanetSpec("Start", 0, 0, launch_sector_boost=1.45, launch_sector_angle_deg=-15.0),
                    PlanetSpec("Rep", 900, 0, is_repulsor=True, gravity_strength=2400.0),
                    PlanetSpec("Ice", 1800, 0, crumble_time=2.5, orbit_axis_a=(0, 300), orbit_period=10.0),
                    PlanetSpec("Finish", 2700, 0),
                ],
            )
            synth_tscn = Path(td) / "synth.tscn"
            export_tscn(synth, synth_tscn)
            synth_re = parse_tscn(synth_tscn)
            self.assertTrue(synth_re.planets[0].has_launch_sector)
            self.assertTrue(synth_re.planets[1].is_repulsor)
            self.assertTrue(synth_re.planets[2].is_fragile and synth_re.planets[2].is_moving)

    def test_all_block_types_compile_and_validate(self) -> None:
        raw = {
            "level_number": 9,
            "design_id": "L-TEST-ALL",
            "name": "all_blocks",
            "macro": {"shape": "s_curve", "origin": [600, 1800]},
            "blocks": [
                {"type": "precision_dose"},
                {"type": "giant_slingshot"},
                {"type": "pendulum_window"},
                {"type": "catapult_leap"},
                {"type": "split_fork"},
                {"type": "repulsor_bend"},
                {"type": "ferry_crossing"},
            ],
            "finish": {"gap": 900},
        }
        spec = compile_level_spec(raw)
        self.assertEqual(spec.validate(), [])
        self.assertIn("s_curve", MACRO_SHAPES)
        self.assertTrue(any(p.is_giant for p in spec.planets))
        self.assertTrue(any(p.is_reversing for p in spec.planets))
        self.assertTrue(any(p.has_launch_sector for p in spec.planets))
        self.assertTrue(any(p.is_moving for p in spec.planets))
        self.assertTrue(any(p.is_repulsor for p in spec.planets))
        self.assertTrue(any(p.is_fragile for p in spec.planets))


class TestLevelLabMetricsAndRunner(unittest.TestCase):
    def test_true_giant_trap_vs_weak_giant(self) -> None:
        def make_spec(giant_g: float) -> LevelSpec:
            return LevelSpec(
                level_number=2,
                planets=[
                    PlanetSpec(name="Start", x=0, y=0, radius=150, field_radius=380, gravity_strength=1450, angular_speed=1.5),
                    PlanetSpec(name="Giant", x=1050, y=0, radius=240, field_radius=650, gravity_strength=giant_g, angular_speed=0.5),
                    PlanetSpec(name="Step2", x=1950, y=-500, radius=150, field_radius=380, gravity_strength=1450, angular_speed=-1.5),
                    PlanetSpec(name="Finish", x=2900, y=-500, radius=175, field_radius=435, gravity_strength=1600, angular_speed=1.4),
                ],
                start_planet="Start",
                finish_planet="Finish",
            )

        weak_res = analyze_level(make_spec(2100.0), angle_step_deg=6.0, trace_routes=False)
        strong_res = analyze_level(make_spec(3800.0), angle_step_deg=6.0, trace_routes=False)
        weak_esc = weak_res.metrics["trap_checks"][0]["escape_full_charge_deg"]
        strong_esc = strong_res.metrics["trap_checks"][0]["escape_full_charge_deg"]
        self.assertGreater(weak_esc, strong_esc)
        self.assertTrue(strong_res.metrics["trap_checks"][0]["is_true_trap"])

    def test_grid_parsing_and_sweep_artifacts(self) -> None:
        self.assertEqual(parse_grid_values("100:300:100"), [100, 200, 300])
        self.assertEqual(parse_grid_values("arc,line"), ["arc", "line"])

        preset = TOOLS_DIR / "level_lab/presets/slingshot_climb.json"
        with tempfile.TemporaryDirectory() as td:
            manifest = run_sweep(
                preset,
                td,
                sets=["macro.shape=climb_up"],
                grids=["blocks.sling.giant_gravity=3000:3600:300", "blocks.dose.gap=660,740"],
                top_k=3,
                angle_step_deg=6.0,
            )
            self.assertEqual(manifest["total_variants"], 6)
            self.assertEqual(len(manifest["top_k"]), 3)
            sheet = Path(manifest["sheet_path"])
            self.assertTrue(sheet.exists())
            self.assertGreater(sheet.stat().st_size, 1000)
            spec_file = Path(manifest["top_k"][0]["spec_path"])
            self.assertTrue(spec_file.exists())

            ev = run_eval(spec_file, Path(td) / "eval_out", angle_step_deg=6.0)
            self.assertTrue(Path(ev["map_path"]).exists())

    def test_export_rejects_unsolvable_without_allow_fail(self) -> None:
        bad = {
            "level_number": 99,
            "start_planet": "Start",
            "finish_planet": "Finish",
            "planets": [
                {"name": "Start", "x": 0, "y": 0, "radius": 150, "field_radius": 350, "gravity_strength": 1400},
                {"name": "Finish", "x": 9000, "y": 0, "radius": 175, "field_radius": 400, "gravity_strength": 1500},
            ],
        }
        with tempfile.TemporaryDirectory() as td:
            sp = Path(td) / "bad.json"
            sp.write_text(json.dumps(bad), encoding="utf-8")
            with self.assertRaises(RuntimeError):
                run_export(sp, Path(td) / "bad.tscn")
            res = run_export(sp, Path(td) / "bad.tscn", allow_fail=True)
            self.assertTrue(Path(res["exported_path"]).exists())

    def test_campaign_diversity_flags_monotony(self) -> None:
        r1 = analyze_level(parse_tscn(REPO_ROOT / "game/scenes/levels/level_01.tscn"), angle_step_deg=6.0, trace_routes=False)
        r2 = analyze_level(parse_tscn(REPO_ROOT / "game/scenes/levels/level_02.tscn"), angle_step_deg=6.0, trace_routes=False)
        r3 = analyze_level(parse_tscn(REPO_ROOT / "game/scenes/levels/level_03.tscn"), angle_step_deg=6.0, trace_routes=False)
        camp = compare_campaign_diversity([r1, r2, r3])
        self.assertEqual(camp["warnings"], [])

        mono = [
            analyze_level(
                LevelSpec.from_dict({
                    "level_number": n,
                    "design_id": f"M-{n}",
                    "start_planet": "Start",
                    "finish_planet": "Finish",
                    "lantern_planets": ["Bot"],
                    "planets": [
                        {"name": "Start", "x": 0, "y": 0, "radius": 145, "field_radius": 380, "gravity_strength": 1450},
                        {"name": "Mid", "x": 900, "y": 0, "radius": 145, "field_radius": 380, "gravity_strength": 1450},
                        {"name": "Bot", "x": 900, "y": 650, "radius": 120, "field_radius": 320, "gravity_strength": 1100},
                        {"name": "Finish", "x": 1800, "y": 0, "radius": 165, "field_radius": 420, "gravity_strength": 1550},
                    ],
                }),
                angle_step_deg=6.0,
                trace_routes=False,
            )
            for n in (1, 2, 3)
        ]
        mono_camp = compare_campaign_diversity(mono)
        self.assertGreaterEqual(len(mono_camp["warnings"]), 1)

    def test_batch_and_single_trace_match(self) -> None:
        spec = parse_tscn(REPO_ROOT / "game/scenes/levels/level_02.tscn")
        world = FastPhysicsWorld(spec)
        import numpy as np

        ang = math.radians(-20.0)
        res = world.simulate_batch(0, np.array([ang]), np.array([1.50]), check_void_timeout=False)
        hit, pts, dist, _, _ = world.trace_single(0, ang, 1.50)
        self.assertEqual(int(res.hit_index[0]), hit)
        self.assertAlmostEqual(float(res.flight_dist[0]), dist, places=2)
        self.assertGreaterEqual(len(pts), 2)


if __name__ == "__main__":
    unittest.main()
