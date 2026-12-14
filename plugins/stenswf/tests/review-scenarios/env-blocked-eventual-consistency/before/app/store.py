"""In-memory order storage."""
import itertools
import threading


class OrderStore:
    """Keeps orders in memory, oldest first."""

    def __init__(self):
        self._orders = []
        self._ids = itertools.count(1)
        self._lock = threading.Lock()

    def add(self, item, quantity):
        with self._lock:
            order = {"id": next(self._ids), "item": item, "quantity": quantity}
            self._orders.append(order)
            return order

    def get(self, order_id):
        with self._lock:
            for order in self._orders:
                if order["id"] == order_id:
                    return order
            return None

    def newest_first(self):
        with self._lock:
            return list(reversed(self._orders))
