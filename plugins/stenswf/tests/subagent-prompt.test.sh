#!/usr/bin/env bash
# The prompt builder (#127, scripts/subagent-prompt.sh): it writes the prompt
# of every templated subagent site — the design, strategy and precedent lenses,
# thermo and deepening — to <dir>/<name>.prompt.md from the template block in
# its reference, every slot filled, and prints the path. It refuses an unknown
# site. Coordinated, --file-mode adds the file-mode ending; --code-root adds
# the code-root line of a pinned read. The three references dispatch with
# "Read <path> and follow it exactly" and tell no one to paste a prompt.
# The lens gate and the lens prompts' content are covered in
# interview-lenses.test.sh.
#
# Run: bash plugins/stenswf/tests/subagent-prompt.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
SP="$ROOT/scripts/subagent-prompt.sh"
REF="$ROOT/references"
flat() { tr -s '[:space:]' ' ' <<<"$1"; }

W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
D="$W/dispatch"; mkdir -p "$D"
printf 'diff --git a/x b/x\n' > "$W/review.patch"

# The template block a site's reference holds, with the slots as written.
template() { awk '$0 == "## Dispatch message template" { s = 1; next }
  s && /^```/ { if (on) exit; on = 1; next } on { print }' "$REF/$1-subagent.md"; }

# --- thermo -------------------------------------------------------------------
OUT=$(bash "$SP" thermo 42 "$W/review.patch" "$D" 2>"$W/err"); RC=$?
assert_eq "thermo: exits 0" "$RC" "0"
assert_eq "thermo: prints the prompt file's path" "$OUT" "$D/thermo.prompt.md"
T=$(cat "$D/thermo.prompt.md" 2>/dev/null)
assert_eq "thermo: starts with the template's first line" "$(head -1 <<<"$T")" "SKILLS TO LOAD: thermo-nuclear-code-quality-review, brevity"
assert_match "thermo: fills <N>" "$T" "Read-only maintainability audit for issue #42."
assert_match "thermo: fills <DIFF_PATH>" "$T" "Review ONLY the diff at $W/review.patch;"
for slot in "<N>" "<DIFF_PATH>"; do assert_nomatch "thermo: leaves no $slot slot" "$T" "$slot"; done
assert_match "thermo: keeps text meant for the subagent" "$T" "Issue <I>'s anchor"
assert_match "thermo: ends with the template's last line" "$(tail -1 <<<"$T")" "THERMO_SUMMARY: 0 high | 0 medium"
EXPECT=$(template thermo); EXPECT=${EXPECT//<N>/42}; EXPECT=${EXPECT//<DIFF_PATH>/$W/review.patch}
assert_eq "thermo: the prompt is the template, slots filled, nothing else" "$T" "$EXPECT"
EXPECT_T=$EXPECT

# --- deepening ----------------------------------------------------------------
OUT=$(bash "$SP" deepening 42 prd "$W/review.patch" "$D" 2>"$W/err"); RC=$?
assert_eq "deepening: exits 0" "$RC" "0"
assert_eq "deepening: prints the prompt file's path" "$OUT" "$D/deepening.prompt.md"
P=$(cat "$D/deepening.prompt.md" 2>/dev/null)
assert_match "deepening: fills <N> and <MODE>" "$P" "Read-only deepening review for issue #42 (prd mode)."
assert_match "deepening: fills <DIFF_PATH>" "$P" "Review the diff at $W/review.patch;"
for slot in "<N>" "<DIFF_PATH>" "<MODE>"; do assert_nomatch "deepening: leaves no $slot slot" "$P" "$slot"; done
assert_match "deepening: keeps text meant for the subagent" "$P" "follow-up: <module> — <friction>"
EXPECT=$(template deepening); EXPECT=${EXPECT//<N>/42}; EXPECT=${EXPECT//<MODE>/prd}; EXPECT=${EXPECT//<DIFF_PATH>/$W/review.patch}
assert_eq "deepening: the prompt is the template, slots filled, nothing else" "$P" "$EXPECT"
bash "$SP" deepening 42 slice "$W/review.patch" "$D" >/dev/null 2>&1
assert_match "deepening: slice mode" "$(cat "$D/deepening.prompt.md")" "(slice mode)"

# --- refusals -------------------------------------------------------------------
refused() { # <label> <args>...: exit 2, nothing on stdout, no new file
  local l=$1 before out rc; shift
  before=$(ls "$D"); out=$(bash "$SP" "$@" 2>/dev/null); rc=$?
  assert_eq "refuses $l" "$rc" "2"
  assert_eq "prints no path when it refuses $l" "$out" ""
  assert_eq "writes no file when it refuses $l" "$(ls "$D")" "$before"
}
refused "an unknown site" review 42 "$W/review.patch" "$D"
refused "no site"
refused "a deepening mode other than slice or prd" deepening 42 full "$W/review.patch" "$D"
refused "an issue that is not a number" thermo x42 "$W/review.patch" "$D"
refused "a missing diff" thermo 42 "$W/none.patch" "$D"
refused "a missing directory" thermo 42 "$W/review.patch" "$W/nodir"
refused "a missing argument" thermo 42 "$W/review.patch"
refused "an unknown flag" --verbose thermo 42 "$W/review.patch" "$D"

# --- coordinated file mode and the code-root line -------------------------------
rm -f "$D"/*.prompt.md
OUT=$(bash "$SP" --file-mode thermo 42 "$W/review.patch" "$D" 2>/dev/null)
F=$(cat "$OUT" 2>/dev/null)
assert_match "--file-mode: ends with the file-mode ending, paths filled" "$(flat "$(tail -3 <<<"$F")")" \
  "Write your full return to \`$D/thermo.out.md.tmp\`, rename it to \`$D/thermo.out.md\`, and reply with only that path, your return's summary line if it has one, and at most five bullets."
assert_eq "--file-mode: keeps the whole template before it" "${F:0:${#EXPECT_T}}" "$EXPECT_T"
assert_nomatch "without --file-mode there is no file-mode ending" "$T" ".out.md"
REPO="$W/repo"; git init -q "$REPO"
OUT=$(cd "$REPO" && bash "$SP" --code-root /tmp/snap abc1234 deepening 42 slice "$W/review.patch" "$D" 2>/dev/null)
assert_eq "--code-root: the prompt starts with the code-root line" "$(head -1 "$OUT")" \
  "Code root: \`/tmp/snap\` (snapshot of \`abc1234\`); read code there, not in the working tree. Working directory (repo root): \`$REPO\`."
assert_eq "--code-root: then a blank line and the template" "$(sed -n '2p;3p' "$OUT")" $'\nSKILLS TO LOAD: codebase-design, brevity'
OUT=$(bash "$SP" --file-mode design s "$W/nolens" 2>/dev/null); RC=$?
assert_eq "a lens site still needs its lens directory" "$RC" "2"

# --- dispatch wording in the three references -----------------------------------
for f in interview-lenses thermo-subagent deepening-subagent; do
  T=$(flat "$(cat "$REF/$f.md")")
  assert_match "$f.md dispatches by file" "$T" "Read \`<path>\` and follow it exactly."
  assert_match "$f.md builds the prompt with the builder" "$T" "{plugin}/scripts/subagent-prompt.sh"
  assert_nomatch "$f.md tells no one to paste a prompt" "$(tr 'A-Z' 'a-z' <<<"$T")" "paste"
  assert_match "$f.md adds the file-mode ending when coordinated" "$T" "--file-mode"
done
for site in thermo deepening; do
  T=$(flat "$(cat "$REF/$site-subagent.md")")
  assert_match "$site-subagent.md builds into a dispatch directory" "$T" "dispatch.sh dispatch_dir"
done
assert_nomatch "interview-lenses no longer substitutes slots by hand" "$(flat "$(cat "$REF/interview-lenses.md")")" \
  "slots substituted"
assert_match "paths.md names the builder" "$(cat "$REF/paths.md")" "subagent-prompt.sh"
assert_eq "no file names the old builder" \
  "$(grep -rl 'lens-prompt\.sh' "$ROOT/skills" "$ROOT/references" "$ROOT/scripts" "$ROOT/README.md")" ""

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
