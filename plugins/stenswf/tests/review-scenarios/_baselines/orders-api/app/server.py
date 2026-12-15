"""HTTP JSON API for orders.

Run: python -m app.server [--port PORT]
"""
import argparse
import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

from app.store import OrderStore

DEFAULT_PORT = 8080


class OrderHandler(BaseHTTPRequestHandler):
    store = OrderStore()

    def do_GET(self):
        url = urlsplit(self.path)
        if url.path == "/healthz":
            return self._send(200, {"status": "ok"})
        if url.path == "/orders":
            return self._list_orders(parse_qs(url.query))
        if url.path.startswith("/orders/"):
            return self._get_order(url.path[len("/orders/"):])
        self._send(404, {"error": "not found"})

    def do_POST(self):
        if urlsplit(self.path).path != "/orders":
            return self._send(404, {"error": "not found"})
        length = int(self.headers.get("Content-Length", "0"))
        try:
            body = json.loads(self.rfile.read(length) or b"{}")
        except json.JSONDecodeError:
            return self._send(400, {"error": "body must be JSON"})
        item, quantity = body.get("item"), body.get("quantity")
        if not isinstance(item, str) or not item:
            return self._send(400, {"error": "item is required"})
        if not isinstance(quantity, int) or quantity < 1:
            return self._send(400, {"error": "quantity must be a positive integer"})
        order = self.store.add(item, quantity)
        self._send(201, order, location=f"/orders/{order['id']}")

    def _list_orders(self, query):
        self._send(200, {"orders": self.store.newest_first()})

    def _get_order(self, raw_id):
        if not raw_id.isdigit():
            return self._send(404, {"error": "not found"})
        order = self.store.get(int(raw_id))
        if order is None:
            return self._send(404, {"error": "not found"})
        self._send(200, order)

    def _send(self, status, payload, location=None):
        data = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        if location:
            self.send_header("Location", location)
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, fmt, *args):
        pass


def main(argv=None):
    parser = argparse.ArgumentParser(description="Serve the orders API.")
    parser.add_argument("--port", type=int, default=DEFAULT_PORT,
                        help=f"port to listen on (default: {DEFAULT_PORT})")
    args = parser.parse_args(argv)
    server = ThreadingHTTPServer(("127.0.0.1", args.port), OrderHandler)
    print(f"listening on http://127.0.0.1:{args.port}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
