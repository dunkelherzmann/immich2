#!/usr/bin/env python3
"""A local stand-in for GitHub's releases API, for scripts/immich2-update-test.sh: no real release is needed or made.

    immich2_update_mock.py --port 8786 --tag v3.4.3-immich2.1 --apk NEW.apk [--name Immich2-3.4.3-dnklhrzmnn.apk]
                           [--delay SECONDS] [--rate BYTES_PER_SECOND]

Serves on 127.0.0.1 only (the phone reaches it through `adb reverse`):
    GET /repos/dunkelherzmann/immich2/releases/latest   the release, as GitHub's API answers it (tag, notes, assets with
                                                        their size and "sha256:" digest)
    GET /download/<name>                                the APK
Every request is logged to stderr, so the test can show the app asked only these two. --delay holds each release
answer and --rate slows the APK, so the test can take pictures of the app checking and downloading.
"""
import argparse
import hashlib
import http.server
import json
import os
import sys
import time

LATEST = "/repos/dunkelherzmann/immich2/releases/latest"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8786)
    ap.add_argument("--tag", required=True)
    ap.add_argument("--apk", required=True)
    ap.add_argument("--name", default="Immich2-3.4.3-dnklhrzmnn.apk")
    ap.add_argument("--notes", default="- Updates itself from GitHub\n- A test release from a local mock")
    ap.add_argument("--delay", type=float, default=0)
    ap.add_argument("--rate", type=int, default=0)
    args = ap.parse_args()
    apk = open(args.apk, "rb").read()
    base = f"http://127.0.0.1:{args.port}"
    release = json.dumps(
        {
            "tag_name": args.tag,
            "name": args.tag,
            "html_url": f"{base}/release/{args.tag}",
            "body": args.notes,
            "draft": False,
            "prerelease": False,
            "assets": [
                {
                    "name": args.name,
                    "browser_download_url": f"{base}/download/{args.name}",
                    "size": len(apk),
                    "digest": "sha256:" + hashlib.sha256(apk).hexdigest(),
                    "content_type": "application/vnd.android.package-archive",
                },
            ],
        }
    ).encode()

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):  # noqa: N802 (http.server's name)
            if self.path == LATEST:
                time.sleep(args.delay)
                body, kind = release, "application/json"
            elif self.path == f"/download/{args.name}":
                body, kind = apk, "application/vnd.android.package-archive"
            else:
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header("Content-Type", kind)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            if kind == "application/json" or not args.rate:
                self.wfile.write(body)
                return
            for at in range(0, len(body), args.rate // 10):
                self.wfile.write(body[at : at + args.rate // 10])
                time.sleep(0.1)

        def log_message(self, fmt, *a):
            sys.stderr.write(f"mock: {self.headers.get('User-Agent', '-')} {fmt % a}\n")
            sys.stderr.flush()

    print(f"mock: {args.tag} with {args.name} ({len(apk)} bytes) on {base}", file=sys.stderr, flush=True)
    http.server.ThreadingHTTPServer(("127.0.0.1", args.port), Handler).serve_forever()
    return 0


if __name__ == "__main__":
    sys.exit(main())
