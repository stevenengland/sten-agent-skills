# orders

A small HTTP JSON API for orders. Python 3.11 or later, standard library only.

## Run

    python -m app.server --port 8080

The server listens on 127.0.0.1, on port 8080 unless `--port` is given.

## API

- `POST /orders` with `{"item": "<name>", "quantity": <positive integer>}` →
  `201`, the order, and `Location: /orders/<id>`.
- `GET /orders/<id>` → `200` and the order; `404` when there is none.
- `GET /orders` → `200` and `{"orders": [...]}`, newest first.
- `GET /healthz` → `200` and `{"status": "ok"}`.

## Test

    python -m unittest discover -s tests -t .
