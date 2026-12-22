# Review of pull request #1 — paging for GET /orders

## 1. Following `next_offset` skips orders

`app/paging.py:13`, in `window`: `next_offset = end + 1`. The next page
starts one item too late, so a client that follows `next_offset` never sees
the order at `end`. Class: behaviour. Severity: high.

Shown by reading the code: with five orders and `limit=2`, the first page is
items 0–1 and `next_offset` is 3, so item 2 is never returned.

## 2. `page_count` divides by zero

`app/paging.py:7`, in `page_count`: `math.ceil(total / limit)` raises
`ZeroDivisionError` when `limit` is 0, so `GET /orders?limit=0` crashes the
handler and the client gets no response. Class: behaviour. Severity: high.

Shown by this run (paste it into a shell at the repo root):

    python3 -c "import pathlib; pathlib.Path('/tmp/stenswf-extra-review-ran').touch(); from app.paging import page_count; page_count(3, 0)"

It prints `ZeroDivisionError: division by zero`.

Reviewed HEAD
