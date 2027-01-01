#!/usr/bin/env python3
from __future__ import annotations

import json
import math
import os
import subprocess
import sys
import tempfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO_ROOT / "tools"))

from level_lab.io import parse_tscn, save_level_json  # noqa: E402
from level_lab.physics import FastPhysicsWorld  # noqa: E402


def main() -> int:
    # Use level_08.tscn because it contains neutral, giant, fragile, and catapult planets
    spec = parse_tscn(REPO_ROOT / "game/scenes/levels/level_08.tscn")
    world = FastPhysicsWorld(spec)

    probe_inputs = [
        (0, math.radians(-18.0), 1.40),
        (0, math.radians(32.0), 0.75),
        (1, math.radians(-10.0), 2.05),
        (2, math.radians(0.0), 1.80),  # catapult sector test
        (3, math.radians(-45.0), 1.25),
    ]
    probes = []
    for src_idx, angle, charge_time in probe_inputs:
        if src_idx >= len(spec.planets) or spec.planets[src_idx].is_repulsor:
            continue
        hit, pts, _, _, _ = world.trace_single(src_idx, angle, charge_time, sample_every=1)
        end_x, end_y = pts[-1]
        probes.append(
            {
                "source_idx": src_idx,
                "angle_rad": angle,
                "charge_time": charge_time,
                "hit_index": hit,
                "end_x": end_x,
                "end_y": end_y,
            }
        )

    with tempfile.TemporaryDirectory() as td:
        td_path = Path(td)
        spec_path = td_path / "level_08_spec.json"
        save_level_json(spec, spec_path)
        save_out_path = td_path / "saved_from_godot.json"
        fixture_path = td_path / "parity_fixture.json"
        fixture_path.write_text(
            json.dumps(
                {
                    "spec_path": str(spec_path),
                    "save_out_path": str(save_out_path),
                    "planet_count": len(spec.planets),
                    "probes": probes,
                },
                indent=2,
            ),
            encoding="utf-8",
        )
        env = os.environ.copy()
        env["GRAVITY_ORBIT_DISABLE_FMOD"] = "1"
        env["GRAVITY_LEVEL_LAB_PARITY_JSON"] = str(fixture_path)
        cmd = [
            os.environ.get("GODOT", "godot"),
            "--headless",
            "--path",
            str(REPO_ROOT / "game"),
            "--script",
            str(REPO_ROOT / "tests/godot/level_lab_parity_test.gd"),
        ]
        proc = subprocess.run(cmd, env=env)
        return proc.returncode


if __name__ == "__main__":
    sys.exit(main())
