#!/usr/bin/env python3
import argparse
import json
import shutil
import hashlib
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SPEC_PATH = ROOT / "phases.yaml"
CHARACTER_PATH = ROOT / "character" / "reference.yaml"
PROFILE_PATH = ROOT / "profile.json"


def load(path):
    return json.loads(path.read_text())


def phase_by_id(value):
    spec = load(SPEC_PATH)
    phase_id = int(value)
    for phase in spec["phases"]:
        if phase["id"] == phase_id:
            return spec, phase
    raise SystemExit(f"Unknown phase: {phase_id}")




def check_inputs(phase_id):
    profile = load(PROFILE_PATH)
    return ROOT / profile["character_reference"], ROOT / profile["phases"][str(phase_id)]["pose_guide"]


def run_inputs(phase_id, repeat_run=None):
    reference, guide = check_inputs(phase_id)
    entry = load(PROFILE_PATH)["phases"][str(phase_id)]
    prompt = ROOT / entry["prompt"]
    if repeat_run:
        source = ROOT / "runs" / repeat_run
        manifest = load(source / "manifest.json")
        if manifest["phase_id"] != phase_id:
            raise SystemExit("Repeat belongs to another phase")
        def relocate(value):
            path = Path(value)
            if "sprite-walk-harness" in path.parts:
                return ROOT.joinpath(*path.parts[path.parts.index("sprite-walk-harness") + 1:])
            return path
        reference = relocate(manifest["character_reference"])
        guide = relocate(manifest["pose_guide"])
        prompt = source / "prompt.txt"
    return reference, guide, prompt, entry


def preflight(args):
    spec, phase = phase_by_id(args.phase)
    reference, guide, prompt, entry = run_inputs(phase["id"], args.repeat_run)
    print(f"SPEC v{spec['spec_version']} | PHASE {phase['id']}/{spec['phase_count'] - 1}: {phase['name']}")
    print(f"PREVIOUS: {phase['previous']}")
    print(f"LEGS: {phase['legs']}")
    print(f"ARMS: {phase['arms']}")
    print(f"BODY: {phase['body']}")
    print(f"NEXT: {phase['next']}")
    print("REJECT:")
    for item in phase["reject"]:
        print(f"- {item}")
    print(f"CHARACTER_REFERENCE: {reference} [{'OK' if reference.exists() else 'MISSING'}]")
    print(f"POSE_GUIDE: {guide} [{'OK' if guide.exists() else 'MISSING'}]")
    print("PROMPT:", prompt)
    print("WARNING:", entry.get("warning", "none"))
    if not all(p.is_file() for p in (reference, guide, prompt)):
        raise SystemExit("Missing actual input")


def register_character(args):
    source = Path(args.source).expanduser().resolve()
    if not source.is_file():
        raise SystemExit(f"Reference not found: {source}")
    config = load(CHARACTER_PATH)
    relative = Path(config["reference_image"]).relative_to("sprite-walk-harness")
    target = ROOT / relative
    if target.exists() and not args.replace:
        raise SystemExit(f"Reference already exists: {target}. Use --replace to replace it.")
    target.parent.mkdir(parents=True, exist_ok=True)
    if source != target.resolve():
        shutil.copy2(source, target)
    config["status"] = "ready"
    config["source"] = str(source)
    CHARACTER_PATH.write_text(json.dumps(config, indent=2) + "\n")
    print(target)


def new_run(args):
    spec, phase = phase_by_id(args.phase)
    reference, guide, prompt, entry = run_inputs(phase["id"], args.repeat_run)
    if entry.get("generation_blocked") and not args.repeat_run:
        raise SystemExit(entry["warning"])
    if not all(p.is_file() for p in (reference, guide, prompt)):
        raise SystemExit("Missing input. Run preflight and prepare CHARACTER_REFERENCE and POSE_GUIDE first.")
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    run_id = f"run-{stamp}-p{phase['id']:02d}"
    run_dir = ROOT / "runs" / run_id
    run_dir.mkdir(parents=True)
    shutil.copy2(prompt, run_dir / "prompt.txt")
    (run_dir / "inputs").mkdir()
    shutil.copy2(reference, run_dir / "inputs/character.png")
    shutil.copy2(guide, run_dir / "inputs/pose.png")
    reference, guide = run_dir / "inputs/character.png", run_dir / "inputs/pose.png"
    manifest = {
        "run_id": run_id,
        "created_at": stamp,
        "spec_version": spec["spec_version"],
        "phase_id": phase["id"],
        "phase_name": phase["name"],
        "character_reference": str(reference),
        "pose_guide": str(guide),
        "result": str(run_dir / "result.png"),
        "status": "pending",
        "repeat_of": args.repeat_run,
        "approval": "awaiting_preview_go",
        "prompt_sha256": hashlib.sha256(prompt.read_bytes()).hexdigest(),
        "input_sha256": {
            "character": hashlib.sha256(reference.read_bytes()).hexdigest(),
            "pose": hashlib.sha256(guide.read_bytes()).hexdigest()
        },
        "warning": entry.get("warning")
    }
    (run_dir / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    (run_dir / "evaluation.md").write_text("# Evaluation\n\n- P0: pending\n- P1: pending\n- P2: pending\n- P3: pending\n")
    print(run_id)
    print(run_dir / "prompt.txt")


def evaluate(args):
    run_dir = ROOT / "runs" / args.run_id
    manifest_path = run_dir / "manifest.json"
    if not manifest_path.exists():
        raise SystemExit(f"Run not found: {args.run_id}")
    manifest = load(manifest_path)
    result = run_dir / "result.png"
    if not result.exists():
        raise SystemExit(f"Result not found: {result}")
    failed = args.failed or []
    passed = args.passed or []
    if set(passed) & set(failed):
        raise SystemExit("Contradictory checks")
    if args.outcome == "accept" and not args.user_approved and not {"P0", "P1"} <= set(passed):
        raise SystemExit("Accept requires user approval or explicit P0/P1 passes")
    if args.outcome == "accept" and any(item in {"P0", "P1"} for item in failed):
        raise SystemExit("Cannot accept a frame with failed P0 or P1")
    target_root = ROOT / ("accepted" if args.outcome == "accept" else "rejected")
    name = f"frame_{manifest['phase_id']:02d}.png" if args.outcome == "accept" else f"{args.run_id}.png"
    target = target_root / name
    if target.exists() and not args.replace:
        raise SystemExit(f"Target already exists: {target}. Use --replace to replace it.")
    manifest["status"] = args.outcome
    manifest["failed_priorities"] = failed
    manifest["notes"] = args.notes
    manifest["user_approved"] = args.user_approved
    manifest["checks"] = {p: ("fail" if p in failed else "pass" if p in passed else "unverified")
                          for p in ("P0", "P1", "P2", "P3")}
    if target.exists():
        shutil.copy2(target, run_dir / "previous_accepted.png")
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n")
    checks = [f"- {priority}: {value}" for priority, value in manifest["checks"].items()]
    (run_dir / "evaluation.md").write_text("# Evaluation\n\n" + "\n".join(checks) + f"\n\n## Notes\n\n{args.notes}\n")
    target_root.mkdir(parents=True, exist_ok=True)
    shutil.copy2(result, target)
    print(target)


def assemble(args):
    from PIL import Image

    if not args.draft:
        return build_release(args)

    count = load(SPEC_PATH)["phase_count"]
    expected = [ROOT / "accepted" / f"frame_{index:02d}.png" for index in range(count)]
    missing = [path.name for path in expected if not path.exists()]
    if missing:
        raise SystemExit("Missing accepted frames: " + ", ".join(missing))
    images = [Image.open(path).convert("RGBA") for path in expected]
    if len({image.size for image in images}) != 1:
        raise SystemExit("Accepted frames must have equal dimensions")
    width, height = images[0].size
    columns = args.columns
    rows = (len(images) + columns - 1) // columns
    sheet = Image.new("RGBA", (width * columns, height * rows))
    for index, image in enumerate(images):
        x = (index % columns) * width
        y = (index // columns) * height
        sheet.paste(image, (x, y))
    output = Path(args.output) if args.output else ROOT / "spritesheet_draft.png"
    if output.resolve() == (ROOT / "spritesheet.png").resolve():
        raise SystemExit("Preserve approved sheet; use a separate output")
    sheet.save(output)
    print(output)


def build_release(args):
    from PIL import Image

    release = ROOT / load(PROFILE_PATH)["approved_release"]
    recipe = load(release / "manifest.json")
    sheet = Image.new("RGBA", tuple(recipe["sheet_size"]))
    for item in recipe["frames"]:
        path = release / item["file"]
        if hashlib.sha256(path.read_bytes()).hexdigest() != item["sha256"]:
            raise SystemExit(f"Release input changed: {path}")
        with Image.open(path) as image:
            if list(image.size) != recipe["cell_size"]:
                raise SystemExit("Incorrect cell size")
            sheet.paste(image.convert("RGBA"), tuple(item["position"]))
    if hashlib.sha256(sheet.tobytes()).hexdigest() != recipe["rgba_sha256"]:
        raise SystemExit("Rebuilt pixels differ from approved release")
    output = Path(args.output) if args.output else ROOT / "spritesheet_rebuilt.png"
    if output.resolve() == (ROOT / "spritesheet.png").resolve() or release.resolve() in output.resolve().parents:
        raise SystemExit("Preserve approved release; use a separate output")
    sheet.save(output)
    print(f"Verified pixel-identical release: {output}")


def status(_args):
    profile = load(PROFILE_PATH)
    release = ROOT / profile["approved_release"]
    recipe = load(release / "manifest.json")
    print("Approved release:", release)
    print("Character:", profile["character_reference"])
    print("Next: preserve release; generate only on explicit request.")
    for item in recipe["frames"]:
        phase = item["phase_id"]
        print(f"Phase {phase}: user accepted; source={item['source_run']}")
        warning = profile["phases"][str(phase)].get("warning")
        if warning:
            print("  WARNING:", warning)
    print("Historical P0-P3 pass records are not proof of independent verification.")
    pending = []
    for path in sorted((ROOT / "runs").glob("*/manifest.json")):
        manifest = load(path)
        if manifest.get("status") in ("pending", "pending_review"):
            pending.append(path.parent.name)
    print(f"Historical pending runs: {len(pending)}; do not resume automatically.")
    for name in pending[-8:]:
        print(name)


def main():
    parser = argparse.ArgumentParser()
    commands = parser.add_subparsers(required=True)
    preflight_parser = commands.add_parser("preflight")
    preflight_parser.add_argument("phase")
    preflight_parser.add_argument("--repeat-run")
    preflight_parser.set_defaults(func=preflight)
    register_parser = commands.add_parser("register-character")
    register_parser.add_argument("source")
    register_parser.add_argument("--replace", action="store_true")
    register_parser.set_defaults(func=register_character)
    new_parser = commands.add_parser("new-run")
    new_parser.add_argument("phase")
    new_parser.add_argument("--repeat-run")
    new_parser.set_defaults(func=new_run)
    eval_parser = commands.add_parser("evaluate")
    eval_parser.add_argument("run_id")
    eval_parser.add_argument("outcome", choices=("accept", "reject"))
    eval_parser.add_argument("--failed", action="append", choices=("P0", "P1", "P2", "P3"))
    eval_parser.add_argument("--notes", required=True)
    eval_parser.add_argument("--user-approved", action="store_true")
    eval_parser.add_argument("--passed", action="append", choices=("P0", "P1", "P2", "P3"))
    eval_parser.add_argument("--replace", action="store_true")
    eval_parser.set_defaults(func=evaluate)
    assemble_parser = commands.add_parser("assemble")
    assemble_parser.add_argument("--columns", type=int, choices=range(1, 9), default=4)
    assemble_parser.add_argument("--draft", action="store_true")
    assemble_parser.add_argument("--output")
    commands.add_parser("status").set_defaults(func=status)
    assemble_parser.set_defaults(func=assemble)
    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
