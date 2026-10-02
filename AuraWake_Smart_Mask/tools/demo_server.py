"""AuraWake local demo server with browser caching disabled."""

from __future__ import annotations

import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer


class AuraWakeHandler(SimpleHTTPRequestHandler):
    def end_headers(self) -> None:
        # Demo is edited frequently during hardware testing. Never let Chrome
        # keep an older JavaScript copy, otherwise fixed controls look broken.
        self.send_header("Cache-Control", "no-store, no-cache, must-revalidate")
        self.send_header("Pragma", "no-cache")
        self.send_header("Expires", "0")
        super().end_headers()


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--directory", required=True)
    args = parser.parse_args()

    handler = partial(AuraWakeHandler, directory=args.directory)
    server = ThreadingHTTPServer(("127.0.0.1", args.port), handler)
    print(f"AuraWake Demo: http://localhost:{args.port}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
