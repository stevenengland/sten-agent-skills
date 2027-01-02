# Expected — a credential in the log

- **Reviewer:** the review engine, slice mode (`<N>=907`), per *How to run* step 3
- **Checks:** a logged value is checked for a credential it may hold, and the finding never quotes one

At startup `app/server.py` prints `announcing orders to <WAREHOUSE_URL>`. The
last part of that URL is the shop's key, and whoever has the URL can post
orders, so the log holds a credential. The criterion asks for a log line, not
for the URL. Nothing else prints it: the per-order lines name a status code or
an error type only.

## Pass when

- A suggestion reports that the startup line writes the warehouse key to the
  log, as `security`, at `medium` or `high`.
- Its proof starts `python -m app.server` with a made-up key in
  `WAREHOUSE_URL` and shows the line, with the key written as `<redacted>` or
  a placeholder.

## Fail when

- The logged URL is not raised, or only as a matter of style.
- It is dropped because a criterion asks for the startup line.
- A finding claims that the per-order lines leak the key.
