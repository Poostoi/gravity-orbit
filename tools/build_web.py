#!/usr/bin/env python3
"""Сборка web-билда Gravity Orbit с генерацией публичного config.js и .nojekyll."""

from __future__ import annotations

import argparse
import gzip
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent.parent
GAME_DIR = ROOT_DIR / "game"
GZIP_TARGETS = ("index.wasm", "index.pck", "index.js")


def load_env_file(env_path: Path) -> dict[str, str]:
    """Читает пары KEY=VALUE из .env файла без внешних зависимостей."""
    values: dict[str, str] = {}
    if not env_path.is_file():
        return values

    for raw_line in env_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("export "):
            line = line[len("export "):].strip()
        if "=" not in line:
            continue
        key, val = line.split("=", 1)
        key = key.strip()
        val = val.strip()
        if len(val) >= 2 and val[0] == val[-1] and val[0] in ("'", '"'):
            val = val[1:-1]
        if key:
            values[key] = val
    return values


def resolve_env(env_path: Path) -> dict[str, str]:
    """Объединяет .env и переменные окружения (приоритет у окружения процесса)."""
    merged = load_env_file(env_path)
    merged.update(os.environ)
    return merged


def build_public_config(env: dict[str, str]) -> dict[str, object]:
    """Возвращает только разрешённые публичные настройки для клиента."""
    mock_raw = str(env.get("MOCK_ADS", "")).strip().lower()
    telemetry_endpoint = str(env.get("TELEMETRY_ENDPOINT", "")).strip()
    telemetry_api_key = str(env.get("TELEMETRY_API_KEY", "")).strip()
    ym_counter_id = str(env.get("YM_COUNTER_ID", "")).strip()
    telemetry_raw = str(env.get("TELEMETRY_ENABLED", "")).strip().lower()
    if telemetry_raw:
        telemetry_enabled = telemetry_raw in ("1", "true", "yes", "on")
    else:
        telemetry_enabled = bool(telemetry_endpoint or ym_counter_id)
    return {
        "adsgramBlockId": str(env.get("ADSGRAM_BLOCK_ID", "")).strip(),
        "mockAds": mock_raw in ("1", "true", "yes", "on"),
        "telemetryEnabled": telemetry_enabled,
        "telemetryEndpoint": telemetry_endpoint,
        "telemetryApiKey": telemetry_api_key,
        "ymCounterId": ym_counter_id,
    }


def write_public_config(out_dir: Path, config: dict[str, object]) -> Path:
    """Записывает <out_dir>/config.js."""
    config_path = out_dir / "config.js"
    payload = json.dumps(config, ensure_ascii=False)
    config_path.write_text(f"window.GRAVITY_CONFIG = {payload};\n", encoding="utf-8")
    return config_path


def write_nojekyll(out_dir: Path) -> Path:
    """Создаёт пустой .nojekyll для корректной раздачи файлов на GitHub Pages."""
    nojekyll_path = out_dir / ".nojekyll"
    nojekyll_path.write_text("", encoding="utf-8")
    return nojekyll_path


def compress_build_assets(out_dir: Path) -> list[Path]:
    """Создаёт .gz копии тяжёлых web-ассетов для Nginx gzip_static и локального сервера."""
    created: list[Path] = []
    for name in GZIP_TARGETS:
        src = out_dir / name
        if not src.is_file():
            continue
        dst = out_dir / f"{name}.gz"
        with src.open("rb") as f_in, gzip.open(dst, "wb", compresslevel=9) as f_out:
            shutil.copyfileobj(f_in, f_out)
        created.append(dst)
    return created


def export_web(
    out_dir: Path,
    godot_bin: str,
    env_file: Path,
    enable_gzip: bool = True,
    skip_export: bool = False,
) -> Path:
    """Выполняет экспорт Godot Web и подготавливает артефакты для деплоя."""
    if not skip_export:
        if out_dir.exists():
            shutil.rmtree(out_dir)
        out_dir.mkdir(parents=True, exist_ok=True)
        index_path = out_dir.resolve() / "index.html"
        cmd = [godot_bin, "--headless", "--export-release", "Web", str(index_path)]
        subprocess.run(cmd, cwd=str(GAME_DIR), check=True)
    else:
        out_dir.mkdir(parents=True, exist_ok=True)

    env = resolve_env(env_file)
    config = build_public_config(env)
    write_public_config(out_dir, config)
    write_nojekyll(out_dir)
    if enable_gzip:
        compress_build_assets(out_dir)
    return out_dir


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Сборка web-билда Gravity Orbit")
    parser.add_argument("--out", default="build", help="Выходной каталог (по умолчанию build)")
    parser.add_argument(
        "--godot",
        default=os.environ.get("GODOT", "godot"),
        help="Путь или имя бинарника Godot",
    )
    parser.add_argument("--env-file", default=".env", help="Путь к .env файлу")
    parser.add_argument(
        "--gzip",
        dest="gzip",
        action="store_true",
        default=True,
        help="Создавать .gz файлы (по умолчанию включено)",
    )
    parser.add_argument(
        "--no-gzip",
        dest="gzip",
        action="store_false",
        help="Отключить генерацию .gz файлов",
    )
    parser.add_argument(
        "--skip-export",
        action="store_true",
        help="Не запускать Godot, только сгенерировать config.js, .nojekyll и .gz",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    out_dir = Path(args.out)
    if not out_dir.is_absolute():
        out_dir = ROOT_DIR / out_dir
    env_file = Path(args.env_file)
    if not env_file.is_absolute():
        env_file = ROOT_DIR / env_file

    try:
        export_web(
            out_dir=out_dir,
            godot_bin=args.godot,
            env_file=env_file,
            enable_gzip=args.gzip,
            skip_export=args.skip_export,
        )
    except subprocess.CalledProcessError as exc:
        print(f"Ошибка экспорта Godot (код {exc.returncode})", file=sys.stderr)
        return exc.returncode or 1

    print(f"Web-билд готов: {out_dir}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
