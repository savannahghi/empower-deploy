"""Serve the built frontend, with SPA history fallback and feature flags.

`ng serve` rebuilds in memory, which this machine cannot spare alongside the
rest of the stack. This serves dist/ instead, so what is tested is the bundle
that would actually be deployed.

It also answers GrowthBook's feature endpoint from deploy/feature-flags.json.
The app reads flags at startup and gates real behaviour on them — Keycloak
login among it — so without a flag source it falls back to the Slade auth
server, which this release does not have.
"""
import json
import os
import sys
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer

ROOT = sys.argv[1] if len(sys.argv) > 1 else "frontend/dist/advantage/browser"
FLAGS = os.getenv("FEATURE_FLAGS_FILE", "deploy/fixtures/feature-flags.json")
ERP_ME = os.getenv("ERP_ME_FILE", "deploy/fixtures/erp-me.json")
PORT = int(os.getenv("FRONTEND_PORT", "4200"))


class SPAHandler(SimpleHTTPRequestHandler):
    """Falls back to index.html so client-side routes resolve."""

    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=ROOT, **kwargs)

    def do_GET(self):
        if self.path.startswith("/api/features/"):
            self.send_json(FLAGS)

            return

        # After Keycloak login the app fetches the user's workstations from ERP
        # before it will navigate anywhere. ERP is not part of this release, so
        # answer with the one workstation whose org unit chain the seeds wired
        # through to clinical.
        if self.path.rstrip("/") == "/api/erp/me":
            self.send_json(ERP_ME)

            return

        super().do_GET()

    def do_POST(self):
        # GrowthBook posts usage telemetry back to the same host. Accept and
        # discard it rather than leaving 501s in the console.
        self.send_response(204)
        self.end_headers()

    def send_json(self, path):
        body = open(path, "rb").read()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.end_headers()
        self.wfile.write(body)

    def send_head(self):
        path = self.translate_path(self.path)
        if not os.path.exists(path) and "." not in os.path.basename(path):
            # Only client-side routes fall back to index.html. An unmatched API
            # path must 404: answering 200 with the app shell disguises a
            # misconfigured base URL as a request that returned nothing.
            if "/api/" in self.path:
                self.send_error(404, "No such API route on the static server")

                return None

            self.path = "/index.html"

        return super().send_head()

    def log_message(self, fmt, *args):
        if not self.path.startswith(("/assets", "/Roboto")):
            super().log_message(fmt, *args)


if __name__ == "__main__":
    print(f"serving {ROOT} on http://localhost:{PORT}")
    ThreadingHTTPServer(("0.0.0.0", PORT), SPAHandler).serve_forever()
