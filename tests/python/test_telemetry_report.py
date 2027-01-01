"""Тесты Python-анализатора телеметрии и публичного web-конфига."""

from __future__ import annotations

import json
import sqlite3
import tempfile
import unittest
from pathlib import Path
import sys

ROOT_DIR = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(ROOT_DIR / "tools"))

import build_web  # noqa: E402
import telemetry_report  # noqa: E402


class TelemetryReportTests(unittest.TestCase):
    def test_analyze_and_sqlite_export(self) -> None:
        events = [
            {
                "schema_version": 1, "event": "session_start", "ts_ms": 1000, "seq": 1,
                "player_id": "p1", "session_id": "s1", "platform_id": "telegram", "is_mobile": True,
                "payload": {"max_unlocked_level": 1, "unlocked_count": 1},
            },
            {
                "schema_version": 1, "event": "level_start", "ts_ms": 1100, "seq": 2,
                "player_id": "p1", "session_id": "s1", "platform_id": "telegram", "is_mobile": True,
                "payload": {"run_id": "r1", "level_key": "L01", "level_number": 1, "attempt_number": 1, "start_reason": "initial"},
            },
            {
                "schema_version": 1, "event": "stuck_signal", "ts_ms": 1500, "seq": 3,
                "player_id": "p1", "session_id": "s1", "platform_id": "telegram", "is_mobile": True,
                "payload": {"run_id": "r1", "level_key": "L01", "planet_id": "PlanetB", "kind": "wait_idle", "value": 12.5},
            },
            {
                "schema_version": 1, "event": "life_lost", "ts_ms": 2000, "seq": 4,
                "player_id": "p1", "session_id": "s1", "platform_id": "telegram", "is_mobile": True,
                "payload": {"run_id": "r1", "level_key": "L01", "reason": "void_flight", "from_planet": "PlanetB", "checkpoint_id": "PlanetA", "lives_left": 0},
            },
            {
                "schema_version": 1, "event": "ad_offer_shown", "ts_ms": 2100, "seq": 5,
                "player_id": "p1", "session_id": "s1", "platform_id": "telegram", "is_mobile": True,
                "payload": {"ad_type": "rewarded", "placement": "revive", "level_key": "L01"},
            },
            {
                "schema_version": 1, "event": "ad_result", "ts_ms": 2200, "seq": 6,
                "player_id": "p1", "session_id": "s1", "platform_id": "telegram", "is_mobile": True,
                "payload": {"ad_type": "rewarded", "placement": "revive", "outcome": "completed", "duration_ms": 100},
            },
            {
                "schema_version": 1, "event": "level_complete", "ts_ms": 3000, "seq": 7,
                "player_id": "p1", "session_id": "s1", "platform_id": "telegram", "is_mobile": True,
                "payload": {"run_id": "r1", "level_key": "L01", "level_number": 1, "attempt_number": 1, "elapsed_sec": 14.2, "pause_sec": 1.0, "score": 2, "max_score": 3, "deaths": 1, "jumps": 5, "revive_used": True},
            },
            {
                "schema_version": 1, "event": "currency_spent", "ts_ms": 3100, "seq": 8,
                "player_id": "p1", "session_id": "s1", "platform_id": "telegram", "is_mobile": True,
                "payload": {"currency": "stardust", "amount": 25, "sink": "shop", "item_id": "skin_1"},
            },
            {
                "schema_version": 1, "event": "level_start", "ts_ms": 4000, "seq": 1,
                "player_id": "p2", "session_id": "s2", "platform_id": "yandex", "is_mobile": False,
                "payload": {"run_id": "r2", "level_key": "L02", "level_number": 2, "attempt_number": 1, "start_reason": "select"},
            },
            {
                "schema_version": 1, "event": "level_exit", "ts_ms": 5000, "seq": 2,
                "player_id": "p2", "session_id": "s2", "platform_id": "yandex", "is_mobile": False,
                "payload": {"run_id": "r2", "level_key": "L02", "level_number": 2, "reason": "level_select", "elapsed_sec": 9.0, "last_planet_id": "PlanetC", "last_checkpoint_id": "PlanetC"},
            },
        ]

        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            jsonl_path = tmp_dir / "events.jsonl"
            jsonl_path.write_text("\n".join(json.dumps(e) for e in events) + "\n", encoding="utf-8")

            loaded = telemetry_report.load_events(tmp_dir)
            self.assertEqual(len(loaded), len(events))

            report = telemetry_report.analyze_events(loaded)
            self.assertEqual(report["overview"]["unique_players"], 2)
            self.assertEqual(report["overview"]["unique_sessions"], 2)
            self.assertEqual(len(report["levels"]), 2)
            self.assertEqual(report["levels"][0]["completes"], 1)
            self.assertEqual(report["planet_hotspots"][0]["planet_id"], "PlanetB")
            self.assertEqual(report["dropoffs"][0], {"level_key": "L02", "planet_id": "PlanetC", "players": 1})
            self.assertEqual(report["ads"][0]["completed"], 1)
            self.assertEqual(report["economy"]["spent"][0]["amount"], 25.0)

            db_path = tmp_dir / "analytics.db"
            telemetry_report.export_sqlite(loaded, report, db_path)
            conn = sqlite3.connect(str(db_path))
            try:
                cnt_events = conn.execute("SELECT COUNT(*) FROM events").fetchone()[0]
                cnt_players = conn.execute("SELECT COUNT(*) FROM players").fetchone()[0]
                cnt_runs = conn.execute("SELECT COUNT(*) FROM level_runs").fetchone()[0]
                self.assertEqual(cnt_events, len(events))
                self.assertEqual(cnt_players, 2)
                self.assertEqual(cnt_runs, 2)
            finally:
                conn.close()

            md = telemetry_report.format_markdown(report)
            self.assertIn("# Отчёт телеметрии Gravity Orbit", md)
            self.assertIn("PlanetB", md)

    def test_fail_then_exit_does_not_double_count_and_web_abandoned_dropoff(self) -> None:
        events = [
            {
                "schema_version": 1, "event": "level_start", "ts_ms": 1000, "seq": 1,
                "player_id": "p1", "session_id": "s1", "platform_id": "web", "is_mobile": False,
                "payload": {"run_id": "r1", "level_key": "L01", "level_number": 1, "attempt_number": 1},
            },
            {
                "schema_version": 1, "event": "level_fail", "ts_ms": 2000, "seq": 2,
                "player_id": "p1", "session_id": "s1", "platform_id": "web", "is_mobile": False,
                "payload": {"run_id": "r1", "level_key": "L01", "reason": "lives_depleted", "elapsed_sec": 8.0, "last_planet_id": "PlanetA"},
            },
            {
                "schema_version": 1, "event": "level_exit", "ts_ms": 2500, "seq": 3,
                "player_id": "p1", "session_id": "s1", "platform_id": "web", "is_mobile": False,
                "payload": {"run_id": "r1", "level_key": "L01", "reason": "level_select", "elapsed_sec": 8.0, "pause_sec": 0.5, "had_failed": True, "last_planet_id": "PlanetA"},
            },
            {
                "schema_version": 1, "event": "level_start", "ts_ms": 3000, "seq": 1,
                "player_id": "p2", "session_id": "s2", "platform_id": "web", "is_mobile": True,
                "payload": {"run_id": "r2", "level_key": "L03", "level_number": 3, "attempt_number": 1},
            },
        ]
        report = telemetry_report.analyze_events(events)
        l01 = next(r for r in report["levels"] if r["level_key"] == "L01")
        self.assertEqual(l01["fails"], 1)
        self.assertEqual(l01["exits"], 0)
        r1 = next(r for r in report["runs"] if r["run_id"] == "r1")
        self.assertEqual(r1["outcome"], "fail:lives_depleted")
        self.assertEqual(r1["pause_sec"], 0.5)
        self.assertIn({"level_key": "L03", "planet_id": "-", "players": 1}, report["dropoffs"])

    def test_build_public_config_telemetry_fields(self) -> None:
        cfg = build_web.build_public_config({
            "TELEMETRY_ENDPOINT": "https://metrics.example.com/v1/events",
            "TELEMETRY_API_KEY": "pub-token",
            "YM_COUNTER_ID": "99887766",
        })
        self.assertTrue(cfg["telemetryEnabled"])
        self.assertEqual(cfg["telemetryEndpoint"], "https://metrics.example.com/v1/events")
        self.assertEqual(cfg["telemetryApiKey"], "pub-token")
        self.assertEqual(cfg["ymCounterId"], "99887766")


if __name__ == "__main__":
    unittest.main()
