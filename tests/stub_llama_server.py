#!/usr/bin/env python3
"""Stand-in for llama-server, used only by tests/offline-check.sh.

It answers /health and /v1/chat/completions with canned JSON so that scripts/verify.sh and
scripts/start.sh can be tested without a GPU or a model. It reads --port from the command line.
With STUB_DIFF=1 and GGML_TQ1K=0 in the environment it answers differently, to test the
"same text with the kernel on and off" check.
With STUB_ANSWER=<text> it answers <text> instead of 144, to test the warning when 144 is missing.
"""
import json
import os
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer


def main():
    port = 8080
    args = sys.argv[1:]
    for i, a in enumerate(args):
        if a == "--port" and i + 1 < len(args):
            port = int(args[i + 1])
    print("stub llama-server argv:", " ".join(args), flush=True)
    print("stub env GGML_TQ1K=%s RPW1=%s RPWN=%s" % (
        os.environ.get("GGML_TQ1K"), os.environ.get("GGML_TQ1K_RPW1"), os.environ.get("GGML_TQ1K_RPWN")), flush=True)

    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def _send(self, code, obj):
            data = json.dumps(obj).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def do_GET(self):
            if self.path == "/health":
                self._send(200, {"status": "ok"})
            elif self.path == "/v1/models":
                self._send(200, {"data": [{"id": "stub"}]})
            else:
                self._send(404, {})

        def do_POST(self):
            n = int(self.headers.get("Content-Length", "0"))
            self.rfile.read(n)
            text = os.environ.get("STUB_ANSWER", "144")
            if os.environ.get("STUB_DIFF") == "1" and os.environ.get("GGML_TQ1K") == "0":
                text = "145"
            self._send(200, {"choices": [{"message": {"content": text}}], "timings": {"predicted_per_second": 12.3}})

    HTTPServer(("127.0.0.1", port), Handler).serve_forever()


if __name__ == "__main__":
    main()
