#!/usr/bin/env python3
"""Анализатор JSONL-телеметрии Gravity Orbit: отчёт (Markdown/JSON) и экспорт в SQLite."""

from __future__ import annotations

import argparse
import json
import sqlite3
import statistics
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any


def load_events(input_path: Path) -> list[dict[str, Any]]:
    """Загружает события из JSONL-файла или директории с *.jsonl."""
    files: list[Path] = []
    if input_path.is_file():
        files = [input_path]
    elif input_path.is_dir():
        files = sorted(p for p in input_path.rglob("*.jsonl") if p.is_file())
    else:
        raise FileNotFoundError(f"Путь не найден: {input_path}")

    events: list[dict[str, Any]] = []
    for path in files:
        for raw_line in path.read_text(encoding="utf-8").splitlines():
            line = raw_line.strip()
            if not line:
                continue
            try:
                obj = json.loads(line)
            except json.JSONDecodeError:
                continue
            if isinstance(obj, dict) and "event" in obj:
                if not isinstance(obj.get("payload"), dict):
                    obj["payload"] = {}
                events.append(obj)
    events.sort(key=lambda e: (int(e.get("ts_ms", 0)), int(e.get("seq", 0))))
    return events


def _percentile(values: list[float], pct: float) -> float:
    if not values:
        return 0.0
    ordered = sorted(values)
    idx = (len(ordered) - 1) * pct
    lo = int(idx)
    hi = min(lo + 1, len(ordered) - 1)
    frac = idx - lo
    return ordered[lo] * (1.0 - frac) + ordered[hi] * frac


def analyze_events(events: list[dict[str, Any]]) -> dict[str, Any]:
    """Строит полный аналитический отчёт по сырым событиям."""
    players: dict[str, dict[str, Any]] = {}
    sessions: dict[str, dict[str, Any]] = {}
    runs: dict[str, dict[str, Any]] = {}
    levels: dict[str, dict[str, Any]] = {}
    planets: dict[tuple[str, str], dict[str, Any]] = {}
    ads: dict[tuple[str, str], dict[str, Any]] = {}
    currency_earned: dict[tuple[str, str], dict[str, Any]] = {}
    currency_spent: dict[tuple[str, str, str], dict[str, Any]] = {}
    purchases: dict[str, dict[str, Any]] = {}
    first_clear_attempts: dict[str, list[int]] = defaultdict(list)

    for evt in events:
        name = str(evt.get("event", ""))
        ts_ms = int(evt.get("ts_ms", 0))
        pid = str(evt.get("player_id", "") or "unknown")
        sid = str(evt.get("session_id", "") or "unknown")
        platform = str(evt.get("platform_id", "") or "unknown")
        is_mobile = bool(evt.get("is_mobile", False))
        payload = evt.get("payload", {})

        p = players.setdefault(pid, {
            "player_id": pid,
            "platform_id": platform,
            "is_mobile": is_mobile,
            "sessions": set(),
            "completed_levels": set(),
            "max_level_num": 0,
            "last_incomplete_level": "",
            "last_planet_id": "",
            "last_checkpoint_id": "",
            "total_deaths": 0,
            "revives_used": 0,
            "spent_by_currency": defaultdict(float),
            "last_event_ts_ms": ts_ms,
        })
        p["sessions"].add(sid)
        p["last_event_ts_ms"] = max(p["last_event_ts_ms"], ts_ms)

        s = sessions.setdefault(sid, {
            "session_id": sid,
            "player_id": pid,
            "platform_id": platform,
            "is_mobile": is_mobile,
            "start_ts_ms": ts_ms,
            "end_ts_ms": ts_ms,
            "duration_sec": None,
            "events_count": 0,
        })
        s["start_ts_ms"] = min(s["start_ts_ms"], ts_ms)
        s["end_ts_ms"] = max(s["end_ts_ms"], ts_ms)
        s["events_count"] += 1

        if name == "session_end" and "duration_sec" in payload:
            s["duration_sec"] = float(payload["duration_sec"])

        level_key = str(payload.get("level_key", ""))
        run_id = str(payload.get("run_id", ""))
        if level_key:
            lvl = levels.setdefault(level_key, {
                "level_key": level_key,
                "level_number": int(payload.get("level_number", 0)),
                "is_bonus": bool(payload.get("is_bonus", False)),
                "players": set(),
                "starts": 0,
                "restarts": 0,
                "completes": 0,
                "fails": 0,
                "exits": 0,
                "life_lost": 0,
                "stuck_signals": 0,
                "complete_times": [],
                "pause_times": [],
            })
            lvl["players"].add(pid)

            if name == "level_start":
                lvl["starts"] += 1
                if str(payload.get("start_reason", "")) == "restart":
                    lvl["restarts"] += 1
                if level_key not in p["completed_levels"]:
                    p["last_incomplete_level"] = level_key
                p["last_planet_id"] = ""
                p["last_checkpoint_id"] = ""
                runs[run_id or f"{sid}:{level_key}:{ts_ms}"] = {
                    "run_id": run_id,
                    "player_id": pid,
                    "session_id": sid,
                    "level_key": level_key,
                    "attempt_number": int(payload.get("attempt_number", 1)),
                    "start_reason": str(payload.get("start_reason", "")),
                    "outcome": "abandoned",
                    "elapsed_sec": 0.0,
                    "pause_sec": 0.0,
                    "score": 0,
                    "deaths": 0,
                    "jumps": 0,
                    "revive_used": False,
                    "last_planet_id": "",
                }
            elif name == "level_complete":
                lvl["completes"] += 1
                elapsed = float(payload.get("elapsed_sec", 0.0))
                pause_sec = float(payload.get("pause_sec", 0.0))
                lvl["complete_times"].append(elapsed)
                lvl["pause_times"].append(pause_sec)
                if level_key not in p["completed_levels"]:
                    first_clear_attempts[level_key].append(int(payload.get("attempt_number", 1)))
                p["completed_levels"].add(level_key)
                p["max_level_num"] = max(p["max_level_num"], int(payload.get("level_number", 0)))
                if p["last_incomplete_level"] == level_key:
                    p["last_incomplete_level"] = ""
                if run_id in runs:
                    runs[run_id].update({
                        "outcome": "complete",
                        "elapsed_sec": elapsed,
                        "pause_sec": pause_sec,
                        "score": int(payload.get("score", 0)),
                        "deaths": int(payload.get("deaths", 0)),
                        "jumps": int(payload.get("jumps", 0)),
                        "revive_used": bool(payload.get("revive_used", False)),
                    })
            elif name == "level_fail":
                lvl["fails"] += 1
                p["last_incomplete_level"] = level_key
                p["last_planet_id"] = str(payload.get("last_planet_id", p["last_planet_id"]))
                p["last_checkpoint_id"] = str(payload.get("last_checkpoint_id", p["last_checkpoint_id"]))
                if run_id in runs:
                    runs[run_id].update({
                        "outcome": f"fail:{payload.get('reason', 'unknown')}",
                        "elapsed_sec": float(payload.get("elapsed_sec", 0.0)),
                        "score": int(payload.get("score", 0)),
                        "last_planet_id": str(payload.get("last_planet_id", "")),
                    })
            elif name == "level_exit":
                had_failed = bool(payload.get("had_failed", False))
                if not had_failed:
                    lvl["exits"] += 1
                if level_key not in p["completed_levels"]:
                    p["last_incomplete_level"] = level_key
                p["last_planet_id"] = str(payload.get("last_planet_id", p["last_planet_id"]))
                p["last_checkpoint_id"] = str(payload.get("last_checkpoint_id", p["last_checkpoint_id"]))
                if run_id in runs:
                    runs[run_id]["pause_sec"] = float(payload.get("pause_sec", 0.0))
                    if not had_failed:
                        runs[run_id].update({
                            "outcome": f"exit:{payload.get('reason', 'unknown')}",
                            "elapsed_sec": float(payload.get("elapsed_sec", 0.0)),
                            "score": int(payload.get("score", 0)),
                            "last_planet_id": str(payload.get("last_planet_id", "")),
                        })
            elif name == "life_lost":
                lvl["life_lost"] += 1
                p["total_deaths"] += 1
                planet_id = str(payload.get("from_planet") or payload.get("checkpoint_id") or "unknown")
                pl = _get_planet(planets, level_key, planet_id)
                pl["life_lost"] += 1
                pl["death_reasons"][str(payload.get("reason", "unknown"))] += 1
            elif name == "stuck_signal":
                lvl["stuck_signals"] += 1
                planet_id = str(payload.get("planet_id") or "unknown")
                pl = _get_planet(planets, level_key, planet_id)
                pl["stuck_signals"] += 1
                pl["stuck_kinds"][str(payload.get("kind", "unknown"))] += 1
            elif name == "charge_cancel":
                planet_id = str(payload.get("planet_id") or "unknown")
                pl = _get_planet(planets, level_key, planet_id)
                pl["charge_cancels"] += 1
            elif name == "jump_takeoff":
                planet_id = str(payload.get("planet_id") or "unknown")
                pl = _get_planet(planets, level_key, planet_id)
                pl["jumps"] += 1
                pl["wait_times"].append(float(payload.get("wait_on_planet_sec", 0.0)))
            elif name == "planet_landed":
                p["last_planet_id"] = str(payload.get("to_planet", p["last_planet_id"]))
                if payload.get("is_checkpoint"):
                    p["last_checkpoint_id"] = p["last_planet_id"]
            elif name == "revive_used":
                p["revives_used"] += 1

        if name == "ad_offer_shown":
            key = (str(payload.get("ad_type", "")), str(payload.get("placement", "")))
            ads.setdefault(key, {"ad_type": key[0], "placement": key[1], "offers": 0, "completed": 0, "failed": 0})
            ads[key]["offers"] += 1
        elif name == "ad_result":
            key = (str(payload.get("ad_type", "")), str(payload.get("placement", "")))
            ads.setdefault(key, {"ad_type": key[0], "placement": key[1], "offers": 0, "completed": 0, "failed": 0})
            if str(payload.get("outcome", "")) == "completed":
                ads[key]["completed"] += 1
            else:
                ads[key]["failed"] += 1
        elif name == "currency_earned":
            key = (str(payload.get("currency", "")), str(payload.get("source", "")))
            entry = currency_earned.setdefault(key, {"currency": key[0], "source": key[1], "count": 0, "amount": 0.0})
            entry["count"] += 1
            entry["amount"] += float(payload.get("amount", 0.0))
        elif name == "currency_spent":
            curr = str(payload.get("currency", ""))
            key = (curr, str(payload.get("sink", "")), str(payload.get("item_id", "")))
            entry = currency_spent.setdefault(key, {"currency": curr, "sink": key[1], "item_id": key[2], "count": 0, "amount": 0.0})
            amt = float(payload.get("amount", 0.0))
            entry["count"] += 1
            entry["amount"] += amt
            p["spent_by_currency"][curr] += amt
        elif name == "purchase":
            prod = str(payload.get("product_id", ""))
            stage = str(payload.get("stage", ""))
            entry = purchases.setdefault(prod, {"product_id": prod, "started": 0, "completed": 0, "failed": 0, "revenue": 0.0, "currency": str(payload.get("currency", ""))})
            if stage == "started":
                entry["started"] += 1
            elif stage == "completed":
                entry["completed"] += 1
                entry["revenue"] += float(payload.get("price", 0.0))
            else:
                entry["failed"] += 1

    session_durations: list[float] = []
    platform_counts: Counter[str] = Counter()
    mobile_counts: Counter[str] = Counter()
    for s in sessions.values():
        dur = s["duration_sec"]
        if dur is None:
            dur = max(0.0, (s["end_ts_ms"] - s["start_ts_ms"]) / 1000.0)
            s["duration_sec"] = round(dur, 2)
        session_durations.append(float(dur))
        platform_counts[s["platform_id"]] += 1
        mobile_counts["mobile" if s["is_mobile"] else "desktop"] += 1

    level_rows: list[dict[str, Any]] = []
    for key in sorted(levels.keys()):
        lvl = levels[key]
        times = lvl["complete_times"]
        pauses = lvl["pause_times"]
        attempts = first_clear_attempts.get(key, [])
        starts = lvl["starts"]
        completes = lvl["completes"]
        level_rows.append({
            "level_key": key,
            "level_number": lvl["level_number"],
            "is_bonus": lvl["is_bonus"],
            "unique_players": len(lvl["players"]),
            "starts": starts,
            "restarts": lvl["restarts"],
            "completes": completes,
            "completion_rate": round((completes / starts) * 100.0, 1) if starts > 0 else 0.0,
            "fails": lvl["fails"],
            "exits": lvl["exits"],
            "median_time_sec": round(statistics.median(times), 2) if times else 0.0,
            "p90_time_sec": round(_percentile(times, 0.9), 2) if times else 0.0,
            "avg_pause_sec": round(statistics.mean(pauses), 2) if pauses else 0.0,
            "avg_attempts_to_clear": round(statistics.mean(attempts), 2) if attempts else 0.0,
            "life_lost": lvl["life_lost"],
            "stuck_signals": lvl["stuck_signals"],
        })

    planet_hotspots: list[dict[str, Any]] = []
    for pl in planets.values():
        if pl["stuck_signals"] == 0 and pl["life_lost"] == 0 and pl["charge_cancels"] == 0:
            continue
        planet_hotspots.append({
            "level_key": pl["level_key"],
            "planet_id": pl["planet_id"],
            "stuck_signals": pl["stuck_signals"],
            "stuck_kinds": dict(pl["stuck_kinds"]),
            "life_lost": pl["life_lost"],
            "death_reasons": dict(pl["death_reasons"]),
            "charge_cancels": pl["charge_cancels"],
            "jumps": pl["jumps"],
            "median_wait_sec": round(statistics.median(pl["wait_times"]), 2) if pl["wait_times"] else 0.0,
        })
    planet_hotspots.sort(key=lambda r: (r["stuck_signals"] + r["life_lost"], r["charge_cancels"]), reverse=True)

    dropoffs: Counter[tuple[str, str]] = Counter()
    player_rows: list[dict[str, Any]] = []
    for p in players.values():
        if p["last_incomplete_level"]:
            dropoffs[(p["last_incomplete_level"], p["last_planet_id"] or p["last_checkpoint_id"] or "-")] += 1
        player_rows.append({
            "player_id": p["player_id"],
            "platform_id": p["platform_id"],
            "is_mobile": p["is_mobile"],
            "sessions": len(p["sessions"]),
            "levels_completed": len(p["completed_levels"]),
            "max_level_num": p["max_level_num"],
            "last_incomplete_level": p["last_incomplete_level"],
            "last_planet_id": p["last_planet_id"],
            "total_deaths": p["total_deaths"],
            "revives_used": p["revives_used"],
            "spent_by_currency": dict(p["spent_by_currency"]),
            "last_event_ts_ms": p["last_event_ts_ms"],
        })
    player_rows.sort(key=lambda r: r["last_event_ts_ms"], reverse=True)

    return {
        "overview": {
            "total_events": len(events),
            "unique_players": len(players),
            "unique_sessions": len(sessions),
            "median_session_sec": round(statistics.median(session_durations), 2) if session_durations else 0.0,
            "platforms": dict(platform_counts),
            "devices": dict(mobile_counts),
        },
        "levels": level_rows,
        "planet_hotspots": planet_hotspots[:25],
        "dropoffs": [
            {"level_key": k[0], "planet_id": k[1], "players": v}
            for k, v in dropoffs.most_common(20)
        ],
        "ads": list(ads.values()),
        "economy": {
            "earned": list(currency_earned.values()),
            "spent": list(currency_spent.values()),
            "purchases": list(purchases.values()),
        },
        "players": player_rows,
        "sessions": list(sessions.values()),
        "runs": list(runs.values()),
    }


def _get_planet(planets: dict[tuple[str, str], dict[str, Any]], level_key: str, planet_id: str) -> dict[str, Any]:
    return planets.setdefault((level_key, planet_id), {
        "level_key": level_key,
        "planet_id": planet_id,
        "stuck_signals": 0,
        "stuck_kinds": Counter(),
        "life_lost": 0,
        "death_reasons": Counter(),
        "charge_cancels": 0,
        "jumps": 0,
        "wait_times": [],
    })


def export_sqlite(events: list[dict[str, Any]], report: dict[str, Any], db_path: Path) -> None:
    """Экспортирует сырые события и агрегаты в SQLite для SQL-запросов."""
    if db_path.exists():
        db_path.unlink()
    db_path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(str(db_path))
    try:
        conn.executescript("""
            CREATE TABLE events (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                event TEXT NOT NULL,
                ts_ms INTEGER NOT NULL,
                seq INTEGER NOT NULL,
                player_id TEXT NOT NULL,
                session_id TEXT NOT NULL,
                platform_id TEXT NOT NULL,
                is_mobile INTEGER NOT NULL,
                level_key TEXT,
                payload_json TEXT NOT NULL
            );
            CREATE INDEX idx_events_name ON events(event);
            CREATE INDEX idx_events_player ON events(player_id);
            CREATE INDEX idx_events_level ON events(level_key);

            CREATE TABLE players (
                player_id TEXT PRIMARY KEY,
                platform_id TEXT NOT NULL,
                is_mobile INTEGER NOT NULL,
                sessions INTEGER NOT NULL,
                levels_completed INTEGER NOT NULL,
                max_level_num INTEGER NOT NULL,
                last_incomplete_level TEXT,
                last_planet_id TEXT,
                total_deaths INTEGER NOT NULL,
                revives_used INTEGER NOT NULL,
                last_event_ts_ms INTEGER NOT NULL
            );

            CREATE TABLE sessions (
                session_id TEXT PRIMARY KEY,
                player_id TEXT NOT NULL,
                platform_id TEXT NOT NULL,
                is_mobile INTEGER NOT NULL,
                start_ts_ms INTEGER NOT NULL,
                end_ts_ms INTEGER NOT NULL,
                duration_sec REAL NOT NULL,
                events_count INTEGER NOT NULL
            );

            CREATE TABLE level_runs (
                run_id TEXT PRIMARY KEY,
                player_id TEXT NOT NULL,
                session_id TEXT NOT NULL,
                level_key TEXT NOT NULL,
                attempt_number INTEGER NOT NULL,
                start_reason TEXT,
                outcome TEXT NOT NULL,
                elapsed_sec REAL NOT NULL,
                pause_sec REAL NOT NULL,
                score INTEGER NOT NULL,
                deaths INTEGER NOT NULL,
                jumps INTEGER NOT NULL,
                revive_used INTEGER NOT NULL,
                last_planet_id TEXT
            );
        """)
        conn.executemany(
            "INSERT INTO events(event, ts_ms, seq, player_id, session_id, platform_id, is_mobile, level_key, payload_json) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
            [
                (
                    e.get("event", ""),
                    int(e.get("ts_ms", 0)),
                    int(e.get("seq", 0)),
                    e.get("player_id", ""),
                    e.get("session_id", ""),
                    e.get("platform_id", ""),
                    1 if e.get("is_mobile") else 0,
                    (e.get("payload") or {}).get("level_key", ""),
                    json.dumps(e.get("payload") or {}, ensure_ascii=False),
                )
                for e in events
            ],
        )
        conn.executemany(
            "INSERT INTO players VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            [
                (
                    p["player_id"], p["platform_id"], 1 if p["is_mobile"] else 0,
                    p["sessions"], p["levels_completed"], p["max_level_num"],
                    p["last_incomplete_level"], p["last_planet_id"],
                    p["total_deaths"], p["revives_used"], p["last_event_ts_ms"],
                )
                for p in report["players"]
            ],
        )
        conn.executemany(
            "INSERT INTO sessions VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
            [
                (
                    s["session_id"], s["player_id"], s["platform_id"], 1 if s["is_mobile"] else 0,
                    s["start_ts_ms"], s["end_ts_ms"], float(s["duration_sec"] or 0.0), s["events_count"],
                )
                for s in report["sessions"]
            ],
        )
        conn.executemany(
            "INSERT OR REPLACE INTO level_runs VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            [
                (
                    r["run_id"] or f"{r['session_id']}:{r['level_key']}:{i}",
                    r["player_id"], r["session_id"], r["level_key"],
                    r["attempt_number"], r["start_reason"], r["outcome"],
                    r["elapsed_sec"], r["pause_sec"], r["score"], r["deaths"],
                    r["jumps"], 1 if r["revive_used"] else 0, r["last_planet_id"],
                )
                for i, r in enumerate(report["runs"])
            ],
        )
        conn.commit()
    finally:
        conn.close()


def format_markdown(report: dict[str, Any]) -> str:
    """Форматирует отчёт в читаемый Markdown."""
    ov = report["overview"]
    lines = [
        "# Отчёт телеметрии Gravity Orbit",
        "",
        "## Общая сводка",
        f"- Событий: **{ov['total_events']}**",
        f"- Уникальных игроков: **{ov['unique_players']}**",
        f"- Сессий: **{ov['unique_sessions']}** (медиана: **{ov['median_session_sec']} с**)",
        f"- Платформы: `{ov['platforms']}` | Устройства: `{ov['devices']}`",
        "",
        "## Прохождение уровней",
        "| Уровень | Игроки | Старты | Победы | % | Провалы | Выходы | Медиана (с) | P90 (с) | Попытки до победы | Смерти | Залипания |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for r in report["levels"]:
        lines.append(
            f"| {r['level_key']} | {r['unique_players']} | {r['starts']} | {r['completes']} | "
            f"{r['completion_rate']}% | {r['fails']} | {r['exits']} | {r['median_time_sec']} | "
            f"{r['p90_time_sec']} | {r['avg_attempts_to_clear']} | {r['life_lost']} | {r['stuck_signals']} |"
        )

    lines.extend([
        "",
        "## Проблемные планеты (залипания и смертность)",
        "| Уровень | Планета | Залипания | Смерти | Отмены заряда | Медиана ожидания (с) |",
        "|---|---|---:|---:|---:|---:|",
    ])
    for h in report["planet_hotspots"]:
        lines.append(
            f"| {h['level_key']} | {h['planet_id']} | {h['stuck_signals']} | {h['life_lost']} | "
            f"{h['charge_cancels']} | {h['median_wait_sec']} |"
        )

    if report["dropoffs"]:
        lines.extend(["", "## Где остановились игроки (Drop-off)", "| Уровень | Планета | Игроков |", "|---|---|---:|"])
        for d in report["dropoffs"]:
            lines.append(f"| {d['level_key']} | {d['planet_id']} | {d['players']} |")

    if report["ads"]:
        lines.extend(["", "## Реклама", "| Тип | Placement | Показы офера | Завершено | Ошибки/отказ |", "|---|---|---:|---:|---:|"])
        for a in report["ads"]:
            lines.append(f"| {a['ad_type']} | {a['placement']} | {a['offers']} | {a['completed']} | {a['failed']} |")

    econ = report["economy"]
    if econ["earned"] or econ["spent"] or econ["purchases"]:
        lines.extend(["", "## Экономика и покупки"])
        for s in econ["spent"]:
            lines.append(f"- Трата `{s['currency']}`: {s['amount']} (`{s['sink']}` / `{s['item_id']}`, раз: {s['count']})")
        for p in econ["purchases"]:
            lines.append(f"- Покупка `{p['product_id']}`: старт={p['started']}, завершено={p['completed']}, сумма={p['revenue']} {p['currency']}")

    return "\n".join(lines) + "\n"


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Анализатор телеметрии Gravity Orbit")
    parser.add_argument("--input", required=True, help="Путь к .jsonl файлу или директории с логами")
    parser.add_argument("--md-out", default="", help="Куда сохранить Markdown-отчёт")
    parser.add_argument("--json-out", default="", help="Куда сохранить JSON-отчёт")
    parser.add_argument("--sqlite", default="", help="Куда сохранить SQLite БД (events, players, sessions, level_runs)")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    events = load_events(Path(args.input))
    report = analyze_events(events)

    if args.sqlite:
        export_sqlite(events, report, Path(args.sqlite))

    md_text = format_markdown(report)
    if args.md_out:
        out = Path(args.md_out)
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(md_text, encoding="utf-8")

    if args.json_out:
        out = Path(args.json_out)
        out.parent.mkdir(parents=True, exist_ok=True)
        compact = {k: v for k, v in report.items() if k not in ("sessions", "runs")}
        out.write_text(json.dumps(compact, ensure_ascii=False, indent=2), encoding="utf-8")

    if not args.md_out and not args.json_out:
        print(md_text)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
