#!/usr/bin/env python3
"""CLI для настройки, локального запуска и проверки Telegram Mini App бота Gravity Orbit."""

from __future__ import annotations

import argparse
import json
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Callable

try:
    from build_web import resolve_env
except ImportError:
    from tools.build_web import resolve_env

ROOT_DIR = Path(__file__).resolve().parent.parent
DEFAULT_MENU_TEXT = "Play Gravity Orbit"
TELEGRAM_API_BASE = "https://api.telegram.org"


def validate_webapp_url(url: str) -> str:
    """Проверяет, что WEBAPP_URL является валидным HTTPS URL для Telegram Mini App."""
    cleaned = url.strip()
    if not cleaned:
        raise ValueError("WEBAPP_URL не задан")
    parsed = urllib.parse.urlsplit(cleaned)
    if parsed.scheme.lower() != "https":
        raise ValueError(f"Telegram Mini App требует https://, получено: {cleaned}")
    if not parsed.netloc or any(ch.isspace() for ch in cleaned):
        raise ValueError(f"Некорректный WEBAPP_URL: {cleaned}")
    return cleaned


def resolve_base_url(webapp_url: str) -> str:
    """Вычисляет базовый URL каталога для относительных ассетов."""
    parsed = urllib.parse.urlsplit(webapp_url)
    path = parsed.path or "/"
    if path.endswith(".html"):
        base_path = path.rsplit("/", 1)[0] + "/"
    elif path.endswith("/"):
        base_path = path
    else:
        base_path = path + "/"
    return urllib.parse.urlunsplit((parsed.scheme, parsed.netloc, base_path, "", ""))


def build_menu_button_payload(webapp_url: str, text: str = DEFAULT_MENU_TEXT) -> dict[str, object]:
    """Формирует payload для Telegram Bot API setChatMenuButton."""
    return {
        "menu_button": {
            "type": "web_app",
            "text": text or DEFAULT_MENU_TEXT,
            "web_app": {"url": webapp_url},
        }
    }


def build_start_reply_payload(
    chat_id: int | str,
    webapp_url: str,
    text: str = DEFAULT_MENU_TEXT,
) -> dict[str, object]:
    """Формирует payload сообщения с inline-кнопкой запуска Mini App."""
    button_text = text or DEFAULT_MENU_TEXT
    return {
        "chat_id": chat_id,
        "text": "Gravity Orbit: прыгай между вращающимися планетами.",
        "reply_markup": {
            "inline_keyboard": [
                [{"text": button_text, "web_app": {"url": webapp_url}}],
            ]
        },
    }


def telegram_api_call(
    token: str,
    method: str,
    payload: dict[str, object] | None = None,
    timeout: int = 15,
) -> dict[str, object]:
    """Выполняет запрос к Telegram Bot API через stdlib urllib."""
    url = f"{TELEGRAM_API_BASE}/bot{token}/{method}"
    data = None
    headers = {"Accept": "application/json"}
    if payload is not None:
        data = json.dumps(payload).encode("utf-8")
        headers["Content-Type"] = "application/json"

    req = urllib.request.Request(url, data=data, headers=headers, method="POST" if data else "GET")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw = resp.read().decode("utf-8")
    except urllib.error.HTTPError as err:
        raw = err.read().decode("utf-8", errors="replace")
        try:
            err_json = json.loads(raw)
            desc = err_json.get("description") or str(err)
        except Exception:  # noqa: BLE001
            desc = str(err)
        raise RuntimeError(f"Telegram API {method} HTTP {err.code}: {desc}") from err
    parsed = json.loads(raw)
    if not parsed.get("ok"):
        desc = parsed.get("description", "unknown error")
        raise RuntimeError(f"Telegram API {method} error: {desc}")
    return parsed


def http_fetch(url: str, timeout: int = 15) -> tuple[int, str]:
    """Загружает URL и возвращает (status_code, body_text)."""
    req = urllib.request.Request(url, headers={"User-Agent": "GravityOrbitVerify/1.0"})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        status = getattr(resp, "status", resp.getcode())
        body = resp.read().decode("utf-8", errors="replace")
    return int(status), body


def http_head_or_get_status(url: str, timeout: int = 15) -> int:
    """Проверяет доступность ассета (HEAD, при 405 fallback на GET)."""
    req = urllib.request.Request(url, method="HEAD", headers={"User-Agent": "GravityOrbitVerify/1.0"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return int(getattr(resp, "status", resp.getcode()))
    except urllib.error.HTTPError as err:
        if err.code == 405:
            req_get = urllib.request.Request(url, headers={"User-Agent": "GravityOrbitVerify/1.0"})
            with urllib.request.urlopen(req_get, timeout=timeout) as resp:
                return int(getattr(resp, "status", resp.getcode()))
        raise


def cmd_setup(
    env: dict[str, str],
    webapp_url_override: str | None = None,
    api_fn: Callable[..., dict[str, object]] = telegram_api_call,
) -> int:
    token = env.get("TELEGRAM_BOT_TOKEN", "").strip()
    if not token:
        raise ValueError("TELEGRAM_BOT_TOKEN не задан в .env или окружении")
    webapp_url = validate_webapp_url(webapp_url_override or env.get("WEBAPP_URL", ""))
    menu_text = env.get("TELEGRAM_BOT_MENU_TEXT", "").strip() or DEFAULT_MENU_TEXT

    me = api_fn(token, "getMe", None)
    username = str((me.get("result") or {}).get("username", "")).strip()

    api_fn(
        token,
        "setMyCommands",
        {
            "commands": [
                {"command": "start", "description": "Открыть игру Gravity Orbit"},
                {"command": "play", "description": "Запустить Gravity Orbit"},
            ]
        },
    )
    api_fn(token, "setChatMenuButton", build_menu_button_payload(webapp_url, menu_text))

    bot_link = f"https://t.me/{username}" if username else "<unknown>"
    print(f"OK: бот настроен ({bot_link})")
    print(f"Menu button -> {webapp_url} ({menu_text})")
    return 0


def cmd_run(
    env: dict[str, str],
    webapp_url_override: str | None = None,
    api_fn: Callable[..., dict[str, object]] = telegram_api_call,
) -> int:
    token = env.get("TELEGRAM_BOT_TOKEN", "").strip()
    if not token:
        raise ValueError("TELEGRAM_BOT_TOKEN не задан в .env или окружении")
    webapp_url = validate_webapp_url(webapp_url_override or env.get("WEBAPP_URL", ""))
    menu_text = env.get("TELEGRAM_BOT_MENU_TEXT", "").strip() or DEFAULT_MENU_TEXT

    me = api_fn(token, "getMe", None)
    username = str((me.get("result") or {}).get("username", "")).strip()
    api_fn(token, "deleteWebhook", {"drop_pending_updates": False})
    print(f"Polling запущен для @{username or 'bot'} -> {webapp_url} (Ctrl+C для остановки)")

    offset = 0
    while True:
        try:
            updates_resp = api_fn(
                token,
                "getUpdates",
                {"offset": offset, "timeout": 25, "allowed_updates": ["message"]},
                timeout=35,
            )
            for item in updates_resp.get("result") or []:
                update_id = int(item.get("update_id", 0))
                if update_id >= offset:
                    offset = update_id + 1
                msg = item.get("message") or {}
                text = str(msg.get("text") or "").strip()
                chat_id = (msg.get("chat") or {}).get("id")
                if chat_id is None:
                    continue
                cmd = text.split()[0].split("@")[0].lower() if text else ""
                if cmd in ("/start", "/play"):
                    api_fn(token, "sendMessage", build_start_reply_payload(chat_id, webapp_url, menu_text))
        except KeyboardInterrupt:
            print("\nPolling остановлен.")
            return 0
        except Exception as exc:  # noqa: BLE001
            print(f"WARN: ошибка polling ({exc}), повтор через 3с...", file=sys.stderr)
            try:
                time.sleep(3)
            except KeyboardInterrupt:
                print("\nPolling остановлен.")
                return 0


def cmd_verify(
    env: dict[str, str],
    webapp_url_override: str | None = None,
    skip_bot: bool = False,
    api_fn: Callable[..., dict[str, object]] = telegram_api_call,
    fetch_fn: Callable[[str], tuple[int, str]] = http_fetch,
    head_fn: Callable[[str], int] = http_head_or_get_status,
) -> int:
    if not skip_bot:
        token = env.get("TELEGRAM_BOT_TOKEN", "").strip()
        if not token:
            raise ValueError("TELEGRAM_BOT_TOKEN не задан (или передайте --skip-bot)")
        me = api_fn(token, "getMe", None)
        username = str((me.get("result") or {}).get("username", "")).strip()
        print(f"OK: бот доступен (@{username or 'unknown'})")

    webapp_url = validate_webapp_url(
        webapp_url_override or env.get("WEBAPP_URL", "") or env.get("DEPLOY_PUBLIC_URL", "")
    )
    status, html = fetch_fn(webapp_url)
    if status != 200:
        raise RuntimeError(f"GET {webapp_url} вернул HTTP {status}")

    required_markers = ("telegram-web-app.js", "GravityPlatform", "canvas", "config.js")
    missing = [m for m in required_markers if m not in html]
    if missing:
        raise RuntimeError(f"В index.html отсутствуют маркеры: {', '.join(missing)}")

    base = resolve_base_url(webapp_url)

    for asset in ("config.js", "index.js", "index.wasm", "index.pck"):
        asset_url = urllib.parse.urljoin(base, asset)
        asset_status = head_fn(asset_url)
        if asset_status != 200:
            raise RuntimeError(f"Ассет {asset_url} вернул HTTP {asset_status}")

    print(f"OK: Mini App URL проверен ({webapp_url})")
    return 0


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Telegram Mini App CLI для Gravity Orbit")
    parser.add_argument("--env-file", default=".env", help="Путь к .env файлу")
    sub = parser.add_subparsers(dest="command", required=True)

    p_setup = sub.add_parser("setup", help="Проверить токен, команды и установить Menu Button")
    p_setup.add_argument("--url", default=None, help="Переопределить WEBAPP_URL")

    p_run = sub.add_parser("run", help="Запустить локальный long-polling бота (/start, /play)")
    p_run.add_argument("--url", default=None, help="Переопределить WEBAPP_URL")

    p_verify = sub.add_parser("verify", help="Проверить доступность бота и публичного Mini App URL")
    p_verify.add_argument("--url", default=None, help="Переопределить WEBAPP_URL")
    p_verify.add_argument("--skip-bot", action="store_true", help="Не проверять Telegram Bot API")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    env_path = Path(args.env_file)
    if not env_path.is_absolute():
        env_path = ROOT_DIR / env_path
    env = resolve_env(env_path)

    try:
        if args.command == "setup":
            return cmd_setup(env, webapp_url_override=args.url)
        if args.command == "run":
            return cmd_run(env, webapp_url_override=args.url)
        if args.command == "verify":
            return cmd_verify(env, webapp_url_override=args.url, skip_bot=args.skip_bot)
    except Exception as exc:  # noqa: BLE001
        print(f"FAIL: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
