import importlib.util
import json
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

from PIL import Image

spec = importlib.util.spec_from_file_location("harness", Path(__file__).with_name("harness.py"))
h = importlib.util.module_from_spec(spec)
spec.loader.exec_module(h)


class HarnessTests(unittest.TestCase):
    def test_release_pixels(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "sheet.png"
            h.build_release(SimpleNamespace(output=str(out)))
            release = h.ROOT / h.load(h.PROFILE_PATH)["approved_release"]
            self.assertEqual(Image.open(out).convert("RGBA").tobytes(),
                             Image.open(release / "spritesheet.png").convert("RGBA").tobytes())

    def test_profile_inputs(self):
        profile = h.load(h.PROFILE_PATH)
        for phase in range(8):
            reference, guide = h.check_inputs(phase)
            self.assertTrue(reference.is_file())
            self.assertTrue(guide.is_file())
            self.assertTrue((h.ROOT / profile["phases"][str(phase)]["prompt"]).is_file())

    def test_user_accept_does_not_invent_pass(self):
        original = h.ROOT
        with tempfile.TemporaryDirectory() as tmp:
            try:
                h.ROOT = Path(tmp)
                run = h.ROOT / "runs/test"
                run.mkdir(parents=True)
                Image.new("RGBA", (4, 4)).save(run / "result.png")
                (run / "manifest.json").write_text(json.dumps({"phase_id": 2}))
                h.evaluate(SimpleNamespace(run_id="test", outcome="accept", failed=None,
                                           passed=None, user_approved=True, replace=False,
                                           notes="Explicit user acceptance"))
                m = h.load(run / "manifest.json")
                self.assertTrue(m["user_approved"])
                self.assertEqual(set(m["checks"].values()), {"unverified"})
            finally:
                h.ROOT = original

    def test_repeat_freezes_actual_inputs(self):
        original = h.ROOT
        with tempfile.TemporaryDirectory() as tmp:
            try:
                # Keep real configuration readable, but write the run into an isolated harness.
                h.ROOT = Path(tmp) / "sprite-walk-harness"
                h.ROOT.mkdir()
                profile = h.load(h.PROFILE_PATH)
                for relative in [profile["character_reference"],
                                 profile["phases"]["2"]["pose_guide"],
                                 profile["phases"]["2"]["prompt"]]:
                    target = h.ROOT / relative
                    target.parent.mkdir(parents=True, exist_ok=True)
                    target.write_bytes((original / relative).read_bytes())
                h.new_run(SimpleNamespace(phase="2", repeat_run=None))
                runs = list((h.ROOT / "runs").glob("*/manifest.json"))
                self.assertEqual(len(runs), 1)
                m = h.load(runs[0])
                self.assertEqual((runs[0].parent / "prompt.txt").read_bytes(),
                                 (original / profile["phases"]["2"]["prompt"]).read_bytes())
                self.assertTrue(Path(m["character_reference"]).is_file())
                self.assertTrue(Path(m["pose_guide"]).is_file())
                h.new_run(SimpleNamespace(phase="2", repeat_run=m["run_id"]))
                copies = list((h.ROOT / "runs").glob("*/manifest.json"))
                self.assertEqual(len(copies), 2)
                second = next(h.load(p) for p in copies if h.load(p)["repeat_of"])
                self.assertEqual(m["input_sha256"], second["input_sha256"])
                self.assertEqual(m["prompt_sha256"], second["prompt_sha256"])
            finally:
                h.ROOT = original


if __name__ == "__main__":
    unittest.main()
