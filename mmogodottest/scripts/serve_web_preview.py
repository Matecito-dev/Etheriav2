#!/usr/bin/env python3
"""Serve the Godot web export locally and proxy same-origin /api requests."""

from __future__ import annotations

import argparse
import http.client
import json
import mimetypes
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit


PROJECT_ROOT = Path(__file__).resolve().parent.parent
WEB_ROOT = PROJECT_ROOT / "builds" / "web"
FORWARD_REQUEST_HEADERS = {
    "accept",
    "authorization",
    "content-type",
    "cookie",
    "if-match",
    "if-none-match",
    "if-modified-since",
    "if-unmodified-since",
    "range",
    "user-agent",
    "x-admin-secret",
    "x-csrf-token",
}
FORWARD_RESPONSE_HEADERS = {
    "cache-control",
    "content-disposition",
    "content-encoding",
    "content-length",
    "content-range",
    "content-type",
    "etag",
    "expires",
    "last-modified",
    "location",
    "retry-after",
    "set-cookie",
    "vary",
}


def parse_api_origin(value: str) -> tuple[str, int]:
    parsed = urlsplit(value)
    if parsed.scheme != "http" or parsed.hostname not in {"127.0.0.1", "localhost"}:
        raise argparse.ArgumentTypeError("API origin must be local HTTP (localhost or 127.0.0.1).")
    if parsed.path not in {"", "/"} or parsed.query or parsed.fragment:
        raise argparse.ArgumentTypeError("API origin must not include a path, query, or fragment.")
    return parsed.hostname, parsed.port or 3001


class PreviewHandler(SimpleHTTPRequestHandler):
    api_host = "127.0.0.1"
    api_port = 3001

    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(WEB_ROOT), **kwargs)

    def end_headers(self) -> None:
        self.send_header("X-Content-Type-Options", "nosniff")
        super().end_headers()

    def do_GET(self) -> None:
        self._dispatch()

    def do_HEAD(self) -> None:
        self._dispatch()

    def do_POST(self) -> None:
        self._dispatch()

    def do_PUT(self) -> None:
        self._dispatch()

    def do_PATCH(self) -> None:
        self._dispatch()

    def do_DELETE(self) -> None:
        self._dispatch()

    def do_OPTIONS(self) -> None:
        self._dispatch()

    def _dispatch(self) -> None:
        path = urlsplit(self.path).path
        if path == "/api" or path.startswith("/api/"):
            self._proxy_api()
            return
        if self.command not in {"GET", "HEAD"}:
            self.send_error(405, "Only /api requests accept mutations.")
            return
        if self.command == "HEAD":
            super().do_HEAD()
        else:
            super().do_GET()

    def _proxy_api(self) -> None:
        length = int(self.headers.get("Content-Length", "0") or "0")
        request_body = self.rfile.read(length) if length > 0 else None
        headers = {
            name: value
            for name, value in self.headers.items()
            if name.lower() in FORWARD_REQUEST_HEADERS
        }
        # Keep browser cookies on localhost while asking the local Next host to
        # validate this as a request from its own local origin.
        headers["Origin"] = f"http://localhost:{self.api_port}"

        connection = http.client.HTTPConnection(self.api_host, self.api_port, timeout=30)
        try:
            connection.request(self.command, self.path, body=request_body, headers=headers)
            response = connection.getresponse()
        except (OSError, http.client.HTTPException) as error:
            connection.close()
            body = json.dumps(
                {
                    "error": "GODOT_PREVIEW_API_UNAVAILABLE",
                    "message": f"No se pudo conectar con la API local en localhost:{self.api_port}.",
                },
                ensure_ascii=False,
            ).encode("utf-8")
            self.send_response(502, "Bad Gateway")
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(body)
            self.log_error("API proxy failed: %s", error)
            return

        try:
            self.send_response(response.status, response.reason)
            for name, value in response.getheaders():
                if name.lower() in FORWARD_RESPONSE_HEADERS:
                    self.send_header(name, value)
            self.end_headers()
            if self.command != "HEAD":
                while chunk := response.read(64 * 1024):
                    self.wfile.write(chunk)
        except (BrokenPipeError, ConnectionResetError):
            pass
        finally:
            response.close()
            connection.close()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bind", default="127.0.0.1", help="Local bind address (default: 127.0.0.1).")
    parser.add_argument("--port", type=int, default=4173, help="Preview port (default: 4173).")
    parser.add_argument(
        "--api-origin",
        type=parse_api_origin,
        default=parse_api_origin("http://127.0.0.1:3001"),
        help="Local Next.js origin (default: http://127.0.0.1:3001).",
    )
    args = parser.parse_args()
    if not (WEB_ROOT / "index.html").is_file():
        parser.error(f"Web export not found at {WEB_ROOT}; export the Godot Web preset first.")
    PreviewHandler.api_host, PreviewHandler.api_port = args.api_origin
    mimetypes.add_type("application/wasm", ".wasm")
    server = ThreadingHTTPServer((args.bind, args.port), PreviewHandler)
    print(f"Godot Web: http://localhost:{args.port}/")
    print(f"API proxy: http://localhost:{args.port}/api -> http://{PreviewHandler.api_host}:{PreviewHandler.api_port}")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("Stopping Godot web preview.")
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
