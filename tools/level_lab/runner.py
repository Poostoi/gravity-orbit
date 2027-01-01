from __future__ import annotations

import copy
import hashlib
import itertools
import json
import os
import subprocess
import time
from pathlib import Path
from typing import Any

from .analyzer import AnalysisResult, analyze_level, compare_campaign_diversity
from .blocks import compile_level_spec
from .io import export_tscn, load_json_raw, parse_tscn, save_level_json
from .models import LevelSpec
from .render import render_contact_sheet, render_level_tile
from .stress import (
    compare_stress_reports,
    format_compare_markdown,
    format_stress_markdown,
    run_stress_suite,
)

MAX_GRID_VARIANTS = 250


def parse_cli_value(raw: str) -> Any:
    try:
        return json.loads(raw)
    except json.JSONDecodeError:
        return raw


def parse_grid_values(raw: str) -> list[Any]:
    raw_s = raw.strip()
    if raw_s.startswith("["):
        vals = json.loads(raw_s)
        if not isinstance(vals, list):
            raise ValueError(f"Expected JSON array for grid, got: {raw}")
        return vals
    if ":" in raw_s and "," not in raw_s:
        parts = raw_s.split(":")
        if len(parts) in (2, 3):
            try:
                start = float(parts[0])
                end = float(parts[1])
                step = float(parts[2]) if len(parts) == 3 else 1.0
            except ValueError:
                pass
            else:
                if step == 0.0:
                    raise ValueError("Grid range step cannot be 0")
                out: list[float] = []
                cur = start
                limit = 0
                while (cur <= end + 1e-9 if step > 0 else cur >= end - 1e-9) and limit < 500:
                    val = round(cur, 6)
                    out.append(int(val) if abs(val - round(val)) < 1e-9 and "." not in raw_s else val)
                    cur += step
                    limit += 1
                return out
    return [parse_cli_value(item.strip()) for item in raw_s.split(",") if item.strip()]


def apply_dot_path(obj: dict[str, Any], path: str, value: Any) -> None:
    parts = path.split(".")
    cur: Any = obj
    for i, part in enumerate(parts[:-1]):
        if isinstance(cur, list):
            if part.isdigit():
                cur = cur[int(part)]
            else:
                # Match list element by name or id
                found = next(
                    (el for el in cur if isinstance(el, dict) and (el.get("name") == part or el.get("id") == part)),
                    None,
                )
                if found is None:
                    raise KeyError(f"Element '{part}' not found in list at '{'.'.join(parts[:i])}'")
                cur = found
        elif isinstance(cur, dict):
            if part not in cur or cur[part] is None:
                cur[part] = {}
            cur = cur[part]
        else:
            raise TypeError(f"Cannot traverse into {type(cur).__name__} at '{part}'")
    leaf = parts[-1]
    if isinstance(cur, list):
        cur[int(leaf)] = value
    elif isinstance(cur, dict):
        cur[leaf] = value
    else:
        raise TypeError(f"Cannot assign '{leaf}' on {type(cur).__name__}")


def load_spec_or_tscn(path: str | Path) -> tuple[LevelSpec, dict[str, Any] | None]:
    p = Path(path)
    if p.suffix.lower() == ".tscn":
        return parse_tscn(p), None
    raw = load_json_raw(p)
    return compile_level_spec(raw), raw


def _variant_id(idx: int, raw_cfg: dict[str, Any]) -> str:
    payload = json.dumps(raw_cfg, sort_keys=True, ensure_ascii=False).encode("utf-8")
    digest = hashlib.sha1(payload).hexdigest()[:7]
    return f"{idx:03d}_{digest}"


def _select_diverse_top_k(results: list[tuple[str, dict[str, Any], AnalysisResult]], top_k: int) -> list[tuple[str, dict[str, Any], AnalysisResult]]:
    """Quality-Diversity selection (MAP-Elites style) across behavioral niches."""
    ordered = sorted(
        results,
        key=lambda item: (item[2].passed_hard_gates, item[2].quality_score),
        reverse=True,
    )
    if len(ordered) <= top_k:
        return ordered

    selected: list[tuple[str, dict[str, Any], AnalysisResult]] = []
    used_bins: set[tuple[int, int, int]] = set()
    remainder: list[tuple[str, dict[str, Any], AnalysisResult]] = []

    for item in ordered:
        m = item[2].metrics
        b_dir = int(round(float(m.get("direction_deg", 0.0)) / 25.0))
        b_cheese = int(round(float(m.get("full_charge_cheese_ratio", 0.0)) * 4.0))
        b_fly = int(round(float(m.get("max_flight_distance_px", 0.0)) / 350.0))
        niche = (b_dir, b_cheese, b_fly)
        if niche not in used_bins and len(selected) < top_k:
            used_bins.add(niche)
            selected.append(item)
        else:
            remainder.append(item)

    for item in remainder:
        if len(selected) >= top_k:
            break
        selected.append(item)
    return selected


def run_audit(target: str | Path, out_dir: str | Path, angle_step_deg: float = 3.0) -> dict[str, Any]:
    p = Path(target)
    files = sorted(p.glob("*.tscn")) if p.is_dir() else [p]
    if not files:
        raise FileNotFoundError(f"No .tscn files found in {p}")

    out = Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)

    results: list[AnalysisResult] = []
    for f in files:
        spec = parse_tscn(f)
        results.append(analyze_level(spec, angle_step_deg=angle_step_deg, trace_routes=True))

    campaign = compare_campaign_diversity(results)
    report_data = {
        "target": str(p),
        "campaign": campaign,
        "levels": [r.to_report_dict() for r in results],
    }
    report_path = out / "report.json"
    campaign_path = out / "campaign.json"
    sheet_path = out / "sheet.png"

    report_path.write_text(json.dumps(report_data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    campaign_path.write_text(json.dumps(campaign, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    render_contact_sheet(results, sheet_path, cols=2)

    return {
        "out_dir": str(out),
        "report_path": str(report_path),
        "campaign_path": str(campaign_path),
        "sheet_path": str(sheet_path),
        "campaign": campaign,
        "summary": [
            {
                "name": r.spec.name,
                "passed": r.passed_hard_gates,
                "score": round(r.quality_score, 1),
                "routes": r.metrics.get("distinct_routes_count", 0),
                "cheese": r.metrics.get("full_charge_cheese_ratio", 0.0),
                "dir": r.metrics.get("direction_deg", 0.0),
                "issues": len(r.issues),
            }
            for r in results
        ],
    }


def run_eval(spec_path: str | Path, out_dir: str | Path | None = None, angle_step_deg: float = 3.0) -> dict[str, Any]:
    spec, _ = load_spec_or_tscn(spec_path)
    res = analyze_level(spec, angle_step_deg=angle_step_deg, trace_routes=True)
    report = res.to_report_dict()
    if out_dir is not None:
        out = Path(out_dir)
        out.mkdir(parents=True, exist_ok=True)
        (out / "report.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        save_level_json(spec, out / "compiled_spec.json")
        tile = render_level_tile(res, width=960, height=580)
        map_path = out / "map.png"
        tile.save(map_path)
        report["map_path"] = str(map_path)
        report["compiled_spec_path"] = str(out / "compiled_spec.json")
    return report


def run_sweep(
    spec_path: str | Path,
    out_root: str | Path,
    sets: list[str] | None = None,
    grids: list[str] | None = None,
    top_k: int = 6,
    cols: int = 2,
    angle_step_deg: float = 4.0,
    stress_runs: int = 0,
    stress_seed: int = 20261227,
    stress_workers: int = 4,
) -> dict[str, Any]:
    raw_base = load_json_raw(spec_path)
    for item in sets or []:
        if "=" not in item:
            raise ValueError(f"Invalid --set expression: {item}")
        k, v = item.split("=", 1)
        apply_dot_path(raw_base, k.strip(), parse_cli_value(v.strip()))

    grid_keys: list[str] = []
    grid_lists: list[list[Any]] = []
    for item in grids or []:
        if "=" not in item:
            raise ValueError(f"Invalid --grid expression: {item}")
        k, v = item.split("=", 1)
        vals = parse_grid_values(v)
        if not vals:
            raise ValueError(f"Empty grid values for '{k}'")
        grid_keys.append(k.strip())
        grid_lists.append(vals)

    combos = list(itertools.product(*grid_lists)) if grid_keys else [()]
    if len(combos) > MAX_GRID_VARIANTS:
        raise ValueError(f"Grid produces {len(combos)} variants, exceeding limit {MAX_GRID_VARIANTS}")

    run_id = time.strftime("run_%Y%m%d_%H%M%S")
    run_dir = Path(out_root) / run_id
    run_dir.mkdir(parents=True, exist_ok=True)
    variants_dir = run_dir / "variants"
    variants_dir.mkdir(exist_ok=True)

    evaluated: list[tuple[str, dict[str, Any], AnalysisResult]] = []
    t0 = time.monotonic()

    for idx, combo in enumerate(combos):
        cfg = copy.deepcopy(raw_base)
        overrides: dict[str, Any] = {}
        for k, val in zip(grid_keys, combo):
            apply_dot_path(cfg, k, val)
            overrides[k] = val
        vid = _variant_id(idx, cfg)
        cfg["name"] = f"{raw_base.get('name', 'variant')}_{vid}"
        spec = compile_level_spec(cfg)
        res = analyze_level(spec, angle_step_deg=angle_step_deg, trace_routes=False)
        evaluated.append((vid, overrides, res))

    top_items = _select_diverse_top_k(evaluated, top_k=top_k)

    # Trace polylines only for top-K variants (fast!)
    top_results: list[AnalysisResult] = []
    top_records: list[dict[str, Any]] = []
    for vid, overrides, res in top_items:
        traced = analyze_level(res.spec, angle_step_deg=min(angle_step_deg, 3.0), trace_routes=True)
        top_results.append(traced)
        vdir = variants_dir / vid
        vdir.mkdir(parents=True, exist_ok=True)
        spec_out = vdir / "spec.json"
        save_level_json(traced.spec, spec_out)
        rec = traced.to_report_dict()
        rec["variant_id"] = vid
        rec["overrides"] = overrides
        rec["spec_path"] = str(spec_out)
        if stress_runs > 0:
            s_rep = run_stress_suite(
                traced.spec,
                runs=stress_runs,
                seed=stress_seed,
                workers=stress_workers,
                angle_step_deg=min(angle_step_deg, 3.0),
            )
            (vdir / "stress_report.json").write_text(
                json.dumps(s_rep, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
            )
            (vdir / "stress_report.md").write_text(format_stress_markdown(s_rep), encoding="utf-8")
            rec["stress_summary"] = {
                "runs": s_rep["runs"],
                "winrate": s_rep["winrate"],
                "cheese_winrate": s_rep["cheese_winrate"],
                "frustration_index": s_rep["frustration_index"],
                "shortcut_rate": s_rep["shortcut_rate"],
                "alerts_count": len(s_rep["alerts"]),
            }
        top_records.append(rec)

    sheet_path = run_dir / "sheet.png"
    render_contact_sheet(top_results, sheet_path, cols=cols)

    elapsed = round(time.monotonic() - t0, 2)
    manifest = {
        "run_id": run_id,
        "source_spec": str(Path(spec_path).resolve()),
        "total_variants": len(evaluated),
        "passed_variants": sum(1 for _, _, r in evaluated if r.passed_hard_gates),
        "elapsed_seconds": elapsed,
        "sheet_path": str(sheet_path),
        "top_k": top_records,
    }
    report_all = {
        "manifest": {k: v for k, v in manifest.items() if k != "top_k"},
        "top_k": top_records,
        "all_ranked": [
            {
                "variant_id": vid,
                "overrides": ov,
                "passed": r.passed_hard_gates,
                "score": round(r.quality_score, 2),
                "routes": r.metrics.get("distinct_routes_count", 0),
                "cheese": r.metrics.get("full_charge_cheese_ratio", 0.0),
                "max_flight": r.metrics.get("max_flight_distance_px", 0.0),
                "issues_count": len(r.issues),
            }
            for vid, ov, r in sorted(
                evaluated, key=lambda x: (x[2].passed_hard_gates, x[2].quality_score), reverse=True
            )
        ],
    }
    (run_dir / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    (run_dir / "report.json").write_text(json.dumps(report_all, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return manifest


def run_export(
    spec_path: str | Path,
    out_tscn: str | Path,
    level_number: int | None = None,
    design_id: str | None = None,
    allow_fail: bool = False,
) -> dict[str, Any]:
    spec, _ = load_spec_or_tscn(spec_path)
    if level_number is not None:
        spec.level_number = level_number
    if design_id is not None:
        spec.design_id = design_id
    res = analyze_level(spec, angle_step_deg=3.0, trace_routes=False)
    if not res.passed_hard_gates and not allow_fail:
        raise RuntimeError(
            "Refusing to export level that failed hard gates (use --allow-fail to override): "
            + "; ".join(res.issues)
        )
    out = export_tscn(spec, out_tscn)
    return {
        "exported_path": str(out),
        "passed_hard_gates": res.passed_hard_gates,
        "quality_score": round(res.quality_score, 2),
        "issues": res.issues,
    }


def run_play(spec_path: str | Path | None = None, repo_root: Path | None = None) -> int:
    root = repo_root or Path(__file__).resolve().parents[2]
    game_dir = root / "game"
    env = os.environ.copy()
    compiled_path: Path | None = None
    if spec_path is not None:
        p = Path(spec_path).resolve()
        if p.suffix.lower() == ".tscn":
            spec = parse_tscn(p)
            compiled_path = Path("/tmp") / f"level_lab_play_{p.stem}.json"
            save_level_json(spec, compiled_path)
        else:
            raw = load_json_raw(p)
            if "blocks" in raw:
                spec = compile_level_spec(raw)
                compiled_path = Path("/tmp") / f"level_lab_play_{p.stem}.json"
                save_level_json(spec, compiled_path)
            else:
                compiled_path = p
        env["GRAVITY_LEVEL_LAB_SPEC"] = str(compiled_path)

    cmd = [os.environ.get("GODOT", "godot"), "--path", str(game_dir), "res://scenes/level_lab.tscn"]
    if compiled_path is not None:
        cmd.extend(["--", f"--spec={compiled_path}"])
    proc = subprocess.run(cmd, env=env)
    return proc.returncode


def run_stress(
    spec_path: str | Path,
    out_dir: str | Path,
    runs: int = 1000,
    seed: int = 20261227,
    workers: int = 4,
    angle_step_deg: float = 3.0,
    compare_path: str | Path | None = None,
) -> dict[str, Any]:
    out = Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)

    spec_a, _ = load_spec_or_tscn(spec_path)
    report_a = run_stress_suite(
        spec_a, runs=runs, seed=seed, workers=workers, angle_step_deg=angle_step_deg
    )
    rep_a_json = out / "stress_report.json"
    rep_a_md = out / "stress_report.md"
    rep_a_json.write_text(json.dumps(report_a, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    rep_a_md.write_text(format_stress_markdown(report_a), encoding="utf-8")

    result: dict[str, Any] = {
        "out_dir": str(out),
        "report_json": str(rep_a_json),
        "report_md": str(rep_a_md),
        "report": report_a,
    }

    if compare_path is not None:
        spec_b, _ = load_spec_or_tscn(compare_path)
        report_b = run_stress_suite(
            spec_b, runs=runs, seed=seed, workers=workers, angle_step_deg=angle_step_deg
        )
        rep_b_json = out / "stress_report_b.json"
        rep_b_md = out / "stress_report_b.md"
        rep_b_json.write_text(json.dumps(report_b, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        rep_b_md.write_text(format_stress_markdown(report_b), encoding="utf-8")

        comp = compare_stress_reports(report_a, report_b)
        comp_json = out / "comparison.json"
        comp_md = out / "comparison.md"
        comp_json.write_text(json.dumps(comp, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        comp_md.write_text(format_compare_markdown(comp), encoding="utf-8")
        result["report_b_json"] = str(rep_b_json)
        result["comparison_json"] = str(comp_json)
        result["comparison_md"] = str(comp_md)
        result["comparison"] = comp

    return result
