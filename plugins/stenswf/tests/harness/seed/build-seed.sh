#!/usr/bin/env bash
# Build gh-seed/state.json: one raw (not stenswf-shaped) feature request, #1,
# body = seed/issue-1.md byte for byte, reported by alex-user (not the viewer).
#   seed/build-seed.sh
set -euo pipefail
IT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
t=2026-12-14T09:00:00Z
mkdir -p "$IT/gh-seed"
jq -n --rawfile body "$IT/seed/issue-1.md" --arg t "$t" '
  {repo: {owner: "test-owner", name: "stenswf-it", default_branch: "master", review_required: true},
   viewer: "stenswf-it-bot",
   next_number: 2, next_id: 100,
   checks_default: [{name: "test", required: true, state: "SUCCESS", workflow: "ci"}],
   checks_by_sha: {},
   fail_rules: [],
   issues: {
     "1": {number: 1, title: "Clean up `.stenswf/` folders of closed issues", body: $body,
           state: "open", state_reason: null, labels: [], assignees: [], author: "alex-user",
           created_at: $t, updated_at: $t, closed_at: null, comments: [], parent: null, sub_issues: []}},
   pulls: {}}' > "$IT/gh-seed/state.json.tmp"
mv "$IT/gh-seed/state.json.tmp" "$IT/gh-seed/state.json"
echo "seed written: $IT/gh-seed/state.json"
