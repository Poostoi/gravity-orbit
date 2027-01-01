#!/usr/bin/env python3
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from level_lab.runner import run_audit, run_eval, run_export, run_play, run_stress, run_sweep


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="level_lab.py",
        description="Gravity Orbit Level Lab: fast physics analyzer, parametric block sweep, contact sheets, and Godot sandbox.",
    )
    sub = parser.add_subparsers(dest="command", required=True)

    p_audit = sub.add_parser("audit", help="Analyze existing .tscn level(s) and campaign diversity")
    p_audit.add_argument("target", help="Path to a .tscn file or directory of levels")
    p_audit.add_argument("--out", default="/tmp/gravity-level-lab-audit", help="Output directory")
    p_audit.add_argument("--angle-step", type=float, default=3.0, help="Angle sweep step in degrees")

    p_eval = sub.add_parser("eval", help="Evaluate a single level_spec.json or .tscn")
    p_eval.add_argument("--spec", required=True, help="Path to level_spec.json or .tscn")
    p_eval.add_argument("--out", default=None, help="Optional output directory for map.png and report.json")
    p_eval.add_argument("--angle-step", type=float, default=3.0, help="Angle sweep step in degrees")

    p_sweep = sub.add_parser("sweep", help="Batch --grid / --set parameter sweep with diverse top-K contact sheet")
    p_sweep.add_argument("--spec", required=True, help="Base level_spec.json (blocks or explicit planets)")
    p_sweep.add_argument("--set", action="append", default=[], dest="sets", help="Fixed override key=value")
    p_sweep.add_argument("--grid", action="append", default=[], dest="grids", help="Grid sweep key=a,b or key=start:end:step")
    p_sweep.add_argument("--top-k", type=int, default=6, help="Number of diverse elite variants to render")
    p_sweep.add_argument("--cols", type=int, default=2, help="Columns in contact sheet")
    p_sweep.add_argument("--angle-step", type=float, default=4.0, help="Angle sweep step during grid search")
    p_sweep.add_argument("--stress-runs", type=int, default=0, help="Optional bot stress runs per top-K finalist")
    p_sweep.add_argument("--stress-seed", type=int, default=20261227, help="Master seed for sweep stress runs")
    p_sweep.add_argument("--stress-workers", type=int, default=4, help="Worker processes for sweep stress runs")
    p_sweep.add_argument("--out", default="/tmp/gravity-level-lab-sweep", help="Output root directory")

    p_stress = sub.add_parser("stress", help="Run deterministic bot+pilot stress-test suite")
    p_stress.add_argument("--spec", required=True, help="Path to level_spec.json or .tscn")
    p_stress.add_argument("--compare", default=None, help="Optional second spec/.tscn for counterfactual A/B comparison")
    p_stress.add_argument("--runs", type=int, default=1000, help="Number of deterministic runs")
    p_stress.add_argument("--seed", type=int, default=20261227, help="Master RNG seed")
    p_stress.add_argument("--workers", type=int, default=4, help="Worker processes")
    p_stress.add_argument("--angle-step", type=float, default=3.0, help="Nav graph angle step in degrees")
    p_stress.add_argument("--out", default="/tmp/gravity-level-lab-stress", help="Output directory")

    p_export = sub.add_parser("export", help="Compile level_spec.json and export to Godot .tscn")
    p_export.add_argument("--spec", required=True, help="Path to level_spec.json")
    p_export.add_argument("--out", required=True, help="Destination .tscn path")
    p_export.add_argument("--level-number", type=int, default=None, help="Override level_number")
    p_export.add_argument("--design-id", default=None, help="Override metadata/_design_id")
    p_export.add_argument("--allow-fail", action="store_true", help="Export even if hard gates fail")

    p_play = sub.add_parser("play", help="Launch interactive Godot Level Lab sandbox")
    p_play.add_argument("--spec", default=None, help="Path to level_spec.json or .tscn")

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)

    if args.command == "audit":
        res = run_audit(args.target, args.out, angle_step_deg=args.angle_step)
        print(json.dumps(res, ensure_ascii=False, indent=2))
        return 0
    if args.command == "eval":
        res = run_eval(args.spec, args.out, angle_step_deg=args.angle_step)
        print(json.dumps(res, ensure_ascii=False, indent=2))
        return 0 if res.get("passed_hard_gates") else 2
    if args.command == "sweep":
        res = run_sweep(
            args.spec,
            args.out,
            sets=args.sets,
            grids=args.grids,
            top_k=args.top_k,
            cols=args.cols,
            angle_step_deg=args.angle_step,
            stress_runs=args.stress_runs,
            stress_seed=args.stress_seed,
            stress_workers=args.stress_workers,
        )
        print(json.dumps(res, ensure_ascii=False, indent=2))
        return 0
    if args.command == "stress":
        res = run_stress(
            args.spec,
            args.out,
            runs=args.runs,
            seed=args.seed,
            workers=args.workers,
            angle_step_deg=args.angle_step,
            compare_path=args.compare,
        )
        print(json.dumps(res, ensure_ascii=False, indent=2))
        return 0
    if args.command == "export":
        res = run_export(
            args.spec,
            args.out,
            level_number=args.level_number,
            design_id=args.design_id,
            allow_fail=args.allow_fail,
        )
        print(json.dumps(res, ensure_ascii=False, indent=2))
        return 0
    if args.command == "play":
        return run_play(args.spec, repo_root=Path(__file__).resolve().parent.parent)
    return 1


if __name__ == "__main__":
    sys.exit(main())
