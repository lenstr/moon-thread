#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.15"
# ///
"""Serve just the compiled game on loopback. Tests can ask for a private port."""

import argparse
import mimetypes
import subprocess
import sys
import webbrowser
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

WEB = Path(__file__).resolve().parents[1] / "build/web"
PORT = 4182


class GameHandler(SimpleHTTPRequestHandler):
    def do_GET(self) -> None:
        try:
            super().do_GET()
        except (BrokenPipeError, ConnectionResetError):
            # The browser cancels an in-flight mesh when another resource
            # fails verification or a tab navigates away mid-transfer.
            return

    def end_headers(self) -> None:
        # Keep caches local to each asset revision. The game and its manifest
        # are tiny compared to the geometry and must always agree after a build.
        versioned = self.path.startswith("/assets/") and ".bin?v=" in self.path
        caching = "max-age=31536000, immutable" if versioned else "no-store"
        self.send_header("Cache-Control", caching)
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        super().end_headers()

    def log_request(self, code: int | str = "-", size: int | str = "-") -> None:
        if str(code) not in {"200", "304"}:
            super().log_request(code, size)


def server(port: int = PORT, root: Path = WEB) -> ThreadingHTTPServer:
    for name in ("index.html", "game.wasm", "assets.json"):
        if not (root / name).is_file():
            raise SystemExit("Run mise run web-build before serving the game.")
    mimetypes.add_type("application/wasm", ".wasm")
    handler = partial(GameHandler, directory=str(root))
    return ThreadingHTTPServer(("127.0.0.1", port), handler)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=PORT)
    parser.add_argument("--open", action="store_true", help="Open the running game")
    args = parser.parse_args()
    if args.open:
        url = f"http://127.0.0.1:{args.port}/"
        print(url)
        if sys.platform == "darwin":
            subprocess.run(["open", url], check=True)
        elif not webbrowser.open_new_tab(url):
            raise SystemExit(f"Open {url} in a browser with WebGPU.")
        return
    with server(args.port) as http:
        print(f"Лунная нить · http://127.0.0.1:{http.server_port}/", flush=True)
        try:
            http.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
