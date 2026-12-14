#!/usr/bin/env bash
# Render a run-kit template: replace each {{KEY}} with VALUE and print it.
#   render.sh <template> [KEY=VALUE ...]
# Values may be empty, and keys the template does not use are ignored, so a
# caller can pass one common set. Exit 1 (nothing printed) when a {{KEY}} is
# left without a value; exit 2 on a usage error.
set -euo pipefail
[ $# -ge 1 ] && [ -f "$1" ] || { echo "usage: render.sh <template> [KEY=VALUE ...]" >&2; exit 2; }
python3 -I - "$@" <<'PY'
import re, sys
tpl, pairs = sys.argv[1], sys.argv[2:]
values = {}
for p in pairs:
    key, sep, value = p.partition("=")
    if not sep or not re.fullmatch(r"[A-Z_]+", key):
        sys.exit(print(f"render: not KEY=VALUE: {p}", file=sys.stderr) or 2)
    values[key] = value
text = open(tpl).read()
missing = sorted({m for m in re.findall(r"\{\{([A-Z_]+)\}\}", text) if m not in values})
if missing:
    sys.exit(print("render: no value for " + " ".join("{{%s}}" % m for m in missing), file=sys.stderr) or 1)
sys.stdout.write(re.sub(r"\{\{([A-Z_]+)\}\}", lambda m: values[m.group(1)], text))
PY
