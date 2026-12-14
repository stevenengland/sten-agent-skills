import json
import threading
import unittest
from http.server import ThreadingHTTPServer
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from app.server import OrderHandler
from app.store import OrderStore


class ServerTest(unittest.TestCase):
    def setUp(self):
        OrderHandler.store = OrderStore()
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), OrderHandler)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.base = f"http://127.0.0.1:{self.server.server_address[1]}"

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()

    def request(self, method, path, body=None):
        data = json.dumps(body).encode() if body is not None else None
        req = Request(self.base + path, data=data, method=method,
                      headers={"Content-Type": "application/json"})
        try:
            with urlopen(req) as resp:
                return resp.status, json.loads(resp.read())
        except HTTPError as err:
            return err.code, json.loads(err.read())

    def test_create_then_read(self):
        status, order = self.request("POST", "/orders", {"item": "tea", "quantity": 2})
        self.assertEqual(status, 201)
        self.assertEqual(self.request("GET", f"/orders/{order['id']}"), (200, order))

    def test_rejects_missing_item(self):
        status, _ = self.request("POST", "/orders", {"quantity": 1})
        self.assertEqual(status, 400)

    def test_lists_newest_first(self):
        self.request("POST", "/orders", {"item": "tea", "quantity": 1})
        self.request("POST", "/orders", {"item": "milk", "quantity": 1})
        status, body = self.request("GET", "/orders")
        self.assertEqual(status, 200)
        self.assertEqual([o["item"] for o in body["orders"]], ["milk", "tea"])


if __name__ == "__main__":
    unittest.main()
