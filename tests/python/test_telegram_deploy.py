"""Юнит-тесты для инструментов сборки, локального сервера и Telegram CLI."""

from __future__ import annotations

import gzip
import io
import json
import sys
import tempfile
import threading
import unittest
import urllib.request
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parents[2]
if str(ROOT_DIR) not in sys.path:
    sys.path.insert(0, str(ROOT_DIR))

from tools import build_web, telegram_bot, web_server  # noqa: E402


class TestBuildWeb(unittest.TestCase):
    def test_load_env_and_public_config_excludes_secrets(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            env_file = tmp_path / ".env"
            env_file.write_text(
                "\n".join(
                    [
                        "# comment",
                        "TELEGRAM_BOT_TOKEN=secret-token-123",
                        "DEPLOY_SSH_HOST=1.2.3.4",
                        'ADSGRAM_BLOCK_ID="block-42"',
                        "MOCK_ADS=1",
                    ]
                ),
                encoding="utf-8",
            )
            out_dir = tmp_path / "build"
            out_dir.mkdir()
            (out_dir / "index.wasm").write_bytes(b"wasm-data" * 16)
            (out_dir / "index.pck").write_bytes(b"pck-data" * 16)
            (out_dir / "index.js").write_text("console.log('ok');", encoding="utf-8")

            build_web.export_web(
                out_dir=out_dir,
                godot_bin="godot",
                env_file=env_file,
                enable_gzip=True,
                skip_export=True,
            )

            cfg_text = (out_dir / "config.js").read_text(encoding="utf-8")
            self.assertIn("window.GRAVITY_CONFIG =", cfg_text)
            self.assertIn('"adsgramBlockId": "block-42"', cfg_text)
            self.assertIn('"mockAds": true', cfg_text)
            self.assertNotIn("secret-token-123", cfg_text)
            self.assertNotIn("1.2.3.4", cfg_text)

            self.assertTrue((out_dir / ".nojekyll").is_file())
            self.assertTrue((out_dir / "index.wasm.gz").is_file())
            self.assertTrue((out_dir / "index.pck.gz").is_file())
            self.assertTrue((out_dir / "index.js.gz").is_file())


class TestWebServer(unittest.TestCase):
    def test_healthz_mime_and_gzip(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out_dir = Path(tmp)
            wasm_bytes = b"\x00asm\x01\x00\x00\x00" + b"abcd" * 64
            (out_dir / "index.wasm").write_bytes(wasm_bytes)
            with gzip.open(out_dir / "index.wasm.gz", "wb") as gz:
                gz.write(wasm_bytes)
            (out_dir / "config.js").write_text("window.GRAVITY_CONFIG = {};\n", encoding="utf-8")

            server = web_server.create_server(out_dir, host="127.0.0.1", port=0, use_gzip=True)
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            base_url = f"http://127.0.0.1:{server.server_address[1]}"

            try:
                with urllib.request.urlopen(f"{base_url}/healthz") as resp:
                    self.assertEqual(resp.status, 200)
                    self.assertEqual(resp.read(), b"ok\n")

                with urllib.request.urlopen(f"{base_url}/config.js") as resp:
                    self.assertEqual(resp.status, 200)
                    self.assertIn("javascript", resp.headers.get("Content-Type", ""))

                req = urllib.request.Request(
                    f"{base_url}/index.wasm",
                    headers={"Accept-Encoding": "gzip"},
                )
                with urllib.request.urlopen(req) as resp:
                    self.assertEqual(resp.status, 200)
                    self.assertEqual(resp.headers.get("Content-Type"), "application/wasm")
                    self.assertEqual(resp.headers.get("Content-Encoding"), "gzip")
                    decompressed = gzip.GzipFile(fileobj=io.BytesIO(resp.read())).read()
                    self.assertEqual(decompressed, wasm_bytes)
            finally:
                server.shutdown()
                server.server_close()


class TestTelegramBotCli(unittest.TestCase):
    def test_validate_webapp_url(self) -> None:
        self.assertEqual(
            telegram_bot.validate_webapp_url(" https://example.com/game/ "),
            "https://example.com/game/",
        )
        with self.assertRaises(ValueError):
            telegram_bot.validate_webapp_url("http://example.com")
        with self.assertRaises(ValueError):
            telegram_bot.validate_webapp_url("")

    def test_payload_builders(self) -> None:
        menu = telegram_bot.build_menu_button_payload("https://example.com/", "Play!")
        self.assertEqual(
            menu,
            {
                "menu_button": {
                    "type": "web_app",
                    "text": "Play!",
                    "web_app": {"url": "https://example.com/"},
                }
            },
        )
        reply = telegram_bot.build_start_reply_payload(42, "https://example.com/", "Play!")
        self.assertEqual(reply["chat_id"], 42)
        btn = reply["reply_markup"]["inline_keyboard"][0][0]
        self.assertEqual(btn["web_app"]["url"], "https://example.com/")

    def test_setup_and_verify_with_mocks(self) -> None:
        calls: list[tuple[str, dict | None]] = []

        def fake_api(token: str, method: str, payload=None, timeout: int = 15):
            calls.append((method, payload))
            if method == "getMe":
                return {"ok": True, "result": {"username": "gravity_orbit_bot"}}
            return {"ok": True, "result": True}

        env = {
            "TELEGRAM_BOT_TOKEN": "123:ABC",
            "WEBAPP_URL": "https://example.github.io/gravity-orbit/",
            "TELEGRAM_BOT_MENU_TEXT": "Play",
        }
        rc = telegram_bot.cmd_setup(env, api_fn=fake_api)
        self.assertEqual(rc, 0)
        self.assertEqual([c[0] for c in calls], ["getMe", "setMyCommands", "setChatMenuButton"])

        html = "<script src='config.js'></script><script src='https://telegram.org/js/telegram-web-app.js'></script><canvas id='canvas'></canvas><script>window.GravityPlatform={};</script>"
        rc_verify = telegram_bot.cmd_verify(
            env,
            api_fn=fake_api,
            fetch_fn=lambda _u: (200, html),
            head_fn=lambda _u: 200,
        )
        self.assertEqual(rc_verify, 0)

        checked_urls: list[str] = []

        def record_head(url: str) -> int:
            checked_urls.append(url)
            return 200

        rc_tunnel = telegram_bot.cmd_verify(
            {"WEBAPP_URL": "https://abc.trycloudflare.com"},
            skip_bot=True,
            fetch_fn=lambda _u: (200, html),
            head_fn=record_head,
        )
        self.assertEqual(rc_tunnel, 0)
        self.assertIn("https://abc.trycloudflare.com/config.js", checked_urls)

        checked_urls.clear()
        rc_gh_noslash = telegram_bot.cmd_verify(
            {"WEBAPP_URL": "https://user.github.io/gravity-orbit"},
            skip_bot=True,
            fetch_fn=lambda _u: (200, html),
            head_fn=record_head,
        )
        self.assertEqual(rc_gh_noslash, 0)
        self.assertIn("https://user.github.io/gravity-orbit/index.wasm", checked_urls)


if __name__ == "__main__":
    unittest.main()
