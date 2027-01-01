#!/usr/bin/env python3
"""Локальный HTTP-сервер для web-билда Gravity Orbit с MIME-типами и gzip."""

from __future__ import annotations

import argparse
import functools
import mimetypes
import os
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote, urlsplit

MIME_OVERRIDES = {
    ".html": "text/html; charset=utf-8",
    ".js": "application/javascript; charset=utf-8",
    ".wasm": "application/wasm",
    ".pck": "application/octet-stream",
    ".png": "image/png",
    ".svg": "image/svg+xml",
    ".json": "application/json; charset=utf-8",
}


class GravityHTTPHandler(SimpleHTTPRequestHandler):
    """Раздаёт статику из build/, /healthz и предсжатые .gz файлы."""

    def __init__(self, *args, directory: str, use_gzip: bool = True, **kwargs):
        self.use_gzip = use_gzip
        super().__init__(*args, directory=directory, **kwargs)

    def end_headers(self) -> None:
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def guess_type(self, path: str) -> str:
        ext = Path(path).suffix.lower()
        if ext in MIME_OVERRIDES:
            return MIME_OVERRIDES[ext]
        guessed, _ = mimetypes.guess_type(path)
        return guessed or "application/octet-stream"

    def do_GET(self) -> None:
        if self._handle_healthz(send_body=True):
            return
        if self._try_serve_gzip(send_body=True):
            return
        super().do_GET()

    def do_HEAD(self) -> None:
        if self._handle_healthz(send_body=False):
            return
        if self._try_serve_gzip(send_body=False):
            return
        super().do_HEAD()

    def _handle_healthz(self, send_body: bool) -> bool:
        req_path = urlsplit(self.path).path
        if req_path != "/healthz":
            return False
        body = b"ok\n"
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if send_body:
            self.wfile.write(body)
        return True

    def _try_serve_gzip(self, send_body: bool) -> bool:
        if not self.use_gzip:
            return False
        accept_enc = self.headers.get("Accept-Encoding", "")
        if "gzip" not in accept_enc.lower():
            return False

        req_path = unquote(urlsplit(self.path).path)
        if req_path.endswith("/") or req_path.endswith(".gz"):
            return False

        fs_path = Path(self.translate_path(req_path))
        gz_path = Path(f"{fs_path}.gz")
        if not gz_path.is_file():
            return False

        content_type = self.guess_type(str(fs_path))
        size = os.path.getsize(gz_path)
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Encoding", "gzip")
        self.send_header("Vary", "Accept-Encoding")
        self.send_header("Content-Length", str(size))
        self.end_headers()
        if send_body:
            with gz_path.open("rb") as f:
                self.copyfile(f, self.wfile)
        return True


def create_server(
    directory: Path,
    host: str = "127.0.0.1",
    port: int = 8000,
    use_gzip: bool = True,
) -> ThreadingHTTPServer:
    handler = functools.partial(
        GravityHTTPHandler,
        directory=str(directory.resolve()),
        use_gzip=use_gzip,
    )
    return ThreadingHTTPServer((host, port), handler)


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Локальный web-сервер Gravity Orbit")
    parser.add_argument("--dir", default="build", help="Каталог со сборкой")
    parser.add_argument("--host", default="127.0.0.1", help="Адрес прослушивания")
    parser.add_argument("--port", type=int, default=8000, help="Порт")
    parser.add_argument("--no-gzip", action="store_true", help="Не отдавать .gz файлы")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    directory = Path(args.dir)
    if not directory.is_dir():
        raise SystemExit(f"Каталог не найден: {directory}. Сначала выполните: make export-web")

    server = create_server(
        directory=directory,
        host=args.host,
        port=args.port,
        use_gzip=not args.no_gzip,
    )
    print(f"Serving {directory.resolve()} on http://{args.host}:{server.server_address[1]}")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nОстановка сервера...")
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
