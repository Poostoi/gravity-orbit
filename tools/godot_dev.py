#!/usr/bin/env python3
"""Project-local Godot launch, test and graphical capture commands."""

import argparse
import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get("GODOT", "godot")
ERRORS = re.compile(r"SCRIPT ERROR:|^\s*ERROR:|Parse Error:|\bFATAL\b|signal 11", re.MULTILINE)
EXIT_LEAK = re.compile(r"^ERROR: \d+ resources? still in use at exit")


def diagnostics(output):
    lines = [line.strip() for line in output.splitlines()]
    leaks = [line for line in lines if EXIT_LEAK.search(line)]
    errors = [line for line in lines if ERRORS.search(line) and not EXIT_LEAK.search(line)]
    return errors[:8], leaks[:8]


def execute(command, log, env, timeout):
    try:
        process = subprocess.Popen(command, cwd=ROOT, env=env, stdout=subprocess.PIPE,
                                   stderr=subprocess.STDOUT, text=True, errors="replace",
                                   start_new_session=os.name == "posix")
        try:
            output, _ = process.communicate(timeout=timeout)
            code = process.returncode
        except subprocess.TimeoutExpired:
            def stop_group(force=False):
                try:
                    if os.name == "posix":
                        os.killpg(process.pid, signal.SIGKILL if force else signal.SIGTERM)
                    elif force:
                        process.kill()
                    else:
                        process.terminate()
                except ProcessLookupError:
                    pass

            stop_group()
            try:
                output, _ = process.communicate(timeout=2)
            except subprocess.TimeoutExpired:
                stop_group(force=True)
                try:
                    output, _ = process.communicate(timeout=2)
                except subprocess.TimeoutExpired as exc:
                    output = exc.stdout or b""
                    if isinstance(output, bytes):
                        output = output.decode(errors="replace")
                    process.stdout.close()
            finally:
                stop_group(force=True)
            output += "\nTIMEOUT\n"
            code = 124
    except OSError as exc:
        output, code = str(exc) + "\n", 127
    log.write_text(output)
    errors, leaks = diagnostics(output)
    return {"exit": code, "errors": errors, "shutdown_leaks": leaks, "log": str(log)}, output


def verify(out, env):
    results = []
    for target, markers in (("test", ("Gameplay tests: OK", "Level design tests: OK", "Progression tests: OK")),
                            ("test-audio", ("Audio tests: OK",))):
        result, output = execute(["make", target], out / (target + ".log"), env, 300)
        result["missing"] = [marker for marker in markers if marker not in output]
        result["suites"] = len(markers) - len(result["missing"])
        results.append(result)
    ok = all(r["exit"] == 0 and not r["errors"] and not r["missing"] for r in results)
    return {"status": "passed" if ok else "failed", "suites": sum(r["suites"] for r in results),
            "skips": None, "results": results}


def capture(out, env):
    for name in ("xvfb-run", GODOT, "ffmpeg", "ffprobe"):
        if not shutil.which(name):
            return {"status": "failed", "error": "Missing executable: " + name}
    frames = out / "frames"
    frames.mkdir()
    env["GRAVITY_CAPTURE_DIR"] = str(frames)
    command = ["xvfb-run", "-a", "-s", "-screen 0 1280x720x24", GODOT, "--path", "game",
               "--resolution", "1280x720",
               "--rendering-driver", "opengl3", "--script", str(ROOT / "tests/godot/agent_capture.gd")]
    result, output = execute(command, out / "capture.log", env, 120)
    marker = re.search(r"Agent capture: OK \((\d+) checks, (\d+) frames\)", output)
    if result["exit"] or result["errors"] or not marker:
        return {"status": "failed", "capture": result, "marker_found": bool(marker)}
    count = len(list(frames.glob("frame_*.png")))
    if count != int(marker[2]) or count < 30 or not (frames / "gameplay.png").is_file():
        return {"status": "failed", "capture": result, "frames": count, "error": "Incomplete frames"}
    video = out / "gameplay.mp4"
    encoded, _ = execute(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-framerate", "30",
                          "-i", str(frames / "frame_%05d.png"), "-c:v", "libx264", "-pix_fmt", "yuv420p",
                          "-movflags", "+faststart", str(video)], out / "ffmpeg.log", env, 120)
    probe, info = execute(["ffprobe", "-v", "error", "-show_entries", "stream=width,height,nb_frames,duration",
                           "-of", "json", str(video)], out / "ffprobe.log", env, 30)
    ok = encoded["exit"] == 0 and probe["exit"] == 0 and video.is_file() and '"nb_frames"' in info
    return {"status": "passed" if ok else "failed", "checks": int(marker[1]), "frames": count,
            "screenshot": str(frames / "gameplay.png"), "video": str(video),
            "capture": result, "encode": encoded, "probe": probe}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("run", "verify", "capture"))
    parser.add_argument("--out", type=Path, help="new output directory for logs and captures")
    parser.add_argument("--quit-after", type=int, help="bound a run to this many frames")
    args = parser.parse_args()
    if args.quit_after is not None and (args.action != "run" or args.quit_after < 2):
        parser.error("--quit-after requires run and at least 2 frames")
    out = args.out.resolve() if args.out else Path(tempfile.mkdtemp(prefix="gravity-orbit-devtools-"))
    if args.out:
        out.mkdir(parents=True, exist_ok=False)
    env = os.environ.copy()
    if args.action != "run" or args.quit_after:
        env["XDG_DATA_HOME"] = str(out / "xdg-data")
        env["GRAVITY_ORBIT_DISABLE_FMOD"] = "1"
        if sys.platform.startswith("linux") and "ALSA_CONFIG_PATH" not in env:
            alsa = out / "alsa-null.conf"
            alsa.write_text("pcm.!default { type null }\n")
            env["ALSA_CONFIG_PATH"] = str(alsa)
    if args.action == "run":
        log = out / "run.log"
        try:
            with log.open("w") as stream:
                command = [GODOT, "--path", "game"]
                if args.quit_after:
                    command += ["--quit-after", str(args.quit_after)]
                proc = subprocess.Popen(command, cwd=ROOT, env=env,
                                        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
                for line in proc.stdout:
                    stream.write(line)
                    print(line, end="", flush=True)
                code = proc.wait()
            errors, leaks = diagnostics(log.read_text())
            result = {"status": "passed" if code == 0 and not errors else "failed", "exit": code,
                      "errors": errors, "shutdown_leaks": leaks, "log": str(log)}
        except OSError as exc:
            result = {"status": "failed", "error": str(exc)}
    else:
        result = verify(out, env) if args.action == "verify" else capture(out, env)
    result["output"] = str(out)
    (out / "summary.json").write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps(result, ensure_ascii=False))
    return 0 if result["status"] == "passed" else 1


if __name__ == "__main__":
    sys.exit(main())
