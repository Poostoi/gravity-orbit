from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
TOOLS_DIR = REPO_ROOT / "tools"
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from level_lab.io import parse_tscn  # noqa: E402
from level_lab.models import LevelSpec, PlanetSpec  # noqa: E402
from level_lab.runner import run_stress, run_sweep  # noqa: E402
from level_lab.stress import (  # noqa: E402
    BOT_ARCHETYPES,
    DEATH_CAUSES,
    PILOT_NAMES,
    build_nav_model,
    compare_stress_reports,
    run_stress_suite,
    simulate_run,
)


def _sample_fork_level(giant_g: float = 1450.0, fragile_crumble: float = 0.0) -> LevelSpec:
    return LevelSpec(
        level_number=1,
        design_id="L-STRESS-TEST",
        name="stress_sample",
        start_planet="Start",
        finish_planet="Finish",
        lantern_planets=["LanternHigh"],
        planets=[
            PlanetSpec(name="Start", x=0, y=0, radius=130, field_radius=360, gravity_strength=1350, angular_speed=1.3),
            PlanetSpec(
                name="Mid",
                x=780,
                y=0,
                radius=240 if giant_g >= 2500.0 else 135,
                field_radius=660 if giant_g >= 2500.0 else 370,
                gravity_strength=giant_g,
                angular_speed=0.55 if giant_g >= 2500.0 else -1.2,
                crumble_time=fragile_crumble,
            ),
            PlanetSpec(
                name="LanternHigh",
                x=780,
                y=-620,
                radius=125,
                field_radius=360,
                gravity_strength=1350,
                angular_speed=1.2,
            ),
            PlanetSpec(name="Finish", x=2200, y=-120, radius=165, field_radius=420, gravity_strength=1550, angular_speed=1.1),
        ],
    )


class TestStressLab(unittest.TestCase):
    def test_seed_determinism_across_workers(self) -> None:
        spec = parse_tscn(REPO_ROOT / "game/scenes/levels/level_01.tscn")
        r1 = run_stress_suite(spec, runs=75, seed=12345, workers=1, angle_step_deg=6.0)
        r2 = run_stress_suite(spec, runs=75, seed=12345, workers=2, angle_step_deg=6.0)

        self.assertEqual(r1["winrate"], r2["winrate"])
        self.assertEqual(r1["pilot_bot_matrix"], r2["pilot_bot_matrix"])
        self.assertEqual(r1["death_hotspots"], r2["death_hotspots"])
        self.assertEqual(r1["death_causes"], r2["death_causes"])
        self.assertEqual(r1["frustration_index"], r2["frustration_index"])

    def test_all_bots_pilots_and_metrics_schema(self) -> None:
        spec = _sample_fork_level()
        rep = run_stress_suite(spec, runs=90, seed=20261227, workers=1, angle_step_deg=6.0)

        self.assertEqual(set(rep["pilot_winrates"].keys()), set(PILOT_NAMES))
        self.assertEqual(set(rep["bot_winrates"].keys()), set(BOT_ARCHETYPES))
        self.assertEqual(set(rep["death_causes"].keys()), set(DEATH_CAUSES))
        self.assertGreaterEqual(rep["pilot_winrates"]["expert"], rep["pilot_winrates"]["novice"])
        self.assertGreater(rep["lantern_collection_rate"], 0.0)
        self.assertIn("alerts", rep)
        self.assertGreaterEqual(len(rep["route_usage_share"]), 1)

    def test_fragile_crumble_and_giant_trap_causes(self) -> None:
        fragile_spec = LevelSpec(
            level_number=1,
            design_id="L-FRAGILE-TEST",
            name="fragile_only",
            start_planet="Start",
            finish_planet="Finish",
            planets=[
                PlanetSpec(
                    name="Start",
                    x=0,
                    y=0,
                    radius=130,
                    field_radius=360,
                    gravity_strength=1350,
                    angular_speed=1.3,
                    crumble_time=0.20,
                ),
                PlanetSpec(name="Finish", x=760, y=0, radius=165, field_radius=420, gravity_strength=1550, angular_speed=1.1),
            ],
        )
        fragile_rep = run_stress_suite(fragile_spec, runs=30, seed=77, workers=1, angle_step_deg=6.0)
        self.assertGreater(fragile_rep["death_causes"]["fragile_crumble"], 0.0)

        trap_spec = _sample_fork_level(giant_g=3900.0)
        trap_rep = run_stress_suite(trap_spec, runs=60, seed=99, workers=1, angle_step_deg=6.0)
        self.assertGreater(trap_rep["avg_self_landing_loops"], 0.0)
        self.assertLess(trap_rep["winrate"], 0.95)

    def test_compare_and_cli_artifacts(self) -> None:
        spec_a = _sample_fork_level(giant_g=1450.0)
        spec_b = _sample_fork_level(giant_g=3800.0)
        rep_a = run_stress_suite(spec_a, runs=45, seed=42, workers=1, angle_step_deg=6.0)
        rep_b = run_stress_suite(spec_b, runs=45, seed=42, workers=1, angle_step_deg=6.0)
        comp = compare_stress_reports(rep_a, rep_b)
        self.assertIn("winrate", comp["deltas"])
        self.assertAlmostEqual(
            comp["deltas"]["winrate"]["delta"],
            round(rep_b["winrate"] - rep_a["winrate"], 4),
            places=4,
        )

        with tempfile.TemporaryDirectory() as td:
            p_a = Path(td) / "a.json"
            p_b = Path(td) / "b.json"
            p_a.write_text(json.dumps(spec_a.to_dict()), encoding="utf-8")
            p_b.write_text(json.dumps(spec_b.to_dict()), encoding="utf-8")
            out = run_stress(p_a, Path(td) / "out", runs=45, seed=42, workers=1, angle_step_deg=6.0, compare_path=p_b)
            self.assertTrue(Path(out["report_json"]).exists())
            self.assertTrue(Path(out["report_md"]).exists())
            self.assertTrue(Path(out["comparison_json"]).exists())
            self.assertTrue(Path(out["comparison_md"]).exists())

    def test_sweep_with_stress_runs(self) -> None:
        preset = TOOLS_DIR / "level_lab/presets/slingshot_climb.json"
        with tempfile.TemporaryDirectory() as td:
            manifest = run_sweep(
                preset,
                td,
                sets=["macro.shape=climb_up"],
                grids=["blocks.dose.gap=660,740"],
                top_k=2,
                angle_step_deg=6.0,
                stress_runs=30,
                stress_seed=20261227,
                stress_workers=1,
            )
            self.assertEqual(len(manifest["top_k"]), 2)
            for rec in manifest["top_k"]:
                self.assertIn("stress_summary", rec)
                vdir = Path(rec["spec_path"]).parent
                self.assertTrue((vdir / "stress_report.json").exists())
                self.assertTrue((vdir / "stress_report.md").exists())

    def test_human_bots_pendulum_and_moving_orbit(self) -> None:
        pend_spec = LevelSpec(
            level_number=6,
            design_id="L-PEND-TEST",
            name="pend_sample",
            start_planet="Start",
            finish_planet="Finish",
            planets=[
                PlanetSpec(
                    name="Start", x=0, y=0, radius=140, field_radius=395,
                    gravity_strength=1380, angular_speed=2.4, reversal_rate=1.8,
                ),
                PlanetSpec(
                    name="Mid", x=960, y=-120, radius=145, field_radius=410,
                    gravity_strength=1420, angular_speed=-2.2, reversal_rate=1.6,
                ),
                PlanetSpec(
                    name="Finish", x=1980, y=40, radius=165, field_radius=430,
                    gravity_strength=1480, angular_speed=1.2,
                ),
            ],
        )
        pend_rep = run_stress_suite(pend_spec, runs=45, seed=20261227, workers=4, angle_step_deg=6.0)
        self.assertIn("human_pilot_winrates", pend_rep)
        self.assertIn("edge_failures", pend_rep)
        self.assertIn("human_edge_failures", pend_rep)
        self.assertIn("human_total_deaths", pend_rep)
        self.assertIn("planet_diagnostics", pend_rep)
        self.assertGreaterEqual(pend_rep["human_pilot_winrates"]["expert"], 0.70)

        moving_spec = LevelSpec(
            level_number=16,
            design_id="L-MOVING-TEST",
            name="moving_sample",
            start_planet="Start",
            finish_planet="Finish",
            planets=[
                PlanetSpec(name="Start", x=0, y=0, radius=145, field_radius=400, gravity_strength=1380, angular_speed=1.3),
                PlanetSpec(
                    name="Ferry", x=980, y=0, radius=145, field_radius=410,
                    gravity_strength=1420, angular_speed=-1.3,
                    orbit_axis_a=(0.0, 260.0), orbit_period=8.0,
                ),
                PlanetSpec(name="Finish", x=1980, y=0, radius=165, field_radius=430, gravity_strength=1480, angular_speed=1.2),
            ],
        )
        moving_rep = run_stress_suite(moving_spec, runs=45, seed=20261227, workers=4, angle_step_deg=6.0)
        self.assertGreaterEqual(moving_rep["human_pilot_winrates"]["expert"], 0.60)

        l01_spec = parse_tscn(REPO_ROOT / "game/scenes/levels/level_01.tscn")
        l01_rep = run_stress_suite(l01_spec, runs=60, seed=20261227, workers=4, angle_step_deg=6.0)
        self.assertNotIn("BOTTLENECK_EDGE", [a["code"] for a in l01_rep["alerts"]])


if __name__ == "__main__":
    unittest.main()
