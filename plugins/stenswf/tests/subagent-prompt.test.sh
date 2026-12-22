#!/usr/bin/env bash
# The prompt builder (#127, scripts/subagent-prompt.sh): it writes the prompt
# of every templated subagent site — the design, strategy and precedent lenses,
# thermo, deepening and security — to <dir>/<name>.prompt.md from the template block in
# its reference, every slot filled, and prints the path. It refuses an unknown
# site. Each skill to load is named by its absolute SKILL.md path. Coordinated,
# --file-mode adds the file-mode ending; --code-root adds the code-root line of
# a pinned read. A template block that is missing, or names a skill the plugin
# lacks, writes nothing. The four references dispatch with "Read <path> and
# follow it exactly".
# The lens gate and the lens prompts' content are covered in
# interview-lenses.test.sh.
#
# Run: bash plugins/stenswf/tests/subagent-prompt.test.sh
set -uo pipefail

HERE=$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
. "$HERE/lib/sandbox.sh"
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
PROOT=$(CDPATH= cd -P -- "$ROOT" && pwd -P)
SP="$ROOT/scripts/subagent-prompt.sh"
REF="$ROOT/references"
flat() { tr -s '[:space:]' ' ' <<<"$1"; }

W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
D="$W/dispatch"; mkdir -p "$D"
printf 'diff --git a/x b/x\n' > "$W/review.patch"

# The template block a site's reference holds, with the slots as written and
# its SKILLS TO LOAD names as absolute SKILL.md paths.
template() { awk -v root="$PROOT" '$0 == "## Dispatch message template" { s = 1; next }
  s && /^```/ { if (on) exit; on = 1; next }
  on && sub(/^SKILLS TO LOAD: /, "") { n = split($0, a, /, /); $0 = "SKILLS TO LOAD: "
    for (i = 1; i <= n; i++) $0 = $0 (i > 1 ? ", " : "") root "/skills/" a[i] "/SKILL.md" }
  on { print }' "$REF/$1-subagent.md"; }

# --- thermo -------------------------------------------------------------------
OUT=$(bash "$SP" thermo 42 "$W/review.patch" "$D" 2>"$W/err"); RC=$?
assert_eq "thermo: exits 0" "$RC" "0"
assert_eq "thermo: prints the prompt file's path" "$OUT" "$D/thermo.prompt.md"
T=$(cat "$D/thermo.prompt.md" 2>/dev/null)
assert_eq "thermo: starts with the template's first line" "$(head -1 <<<"$T")" \
  "SKILLS TO LOAD: $PROOT/skills/thermo-nuclear-code-quality-review/SKILL.md, $PROOT/skills/brevity/SKILL.md"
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

# --- security -----------------------------------------------------------------
OUT=$(bash "$SP" security 42 slice "$W/review.patch" "$D" 2>"$W/err"); RC=$?
assert_eq "security: exits 0 and prints the prompt file's path" "$RC $OUT" "0 $D/security.prompt.md"
EXPECT=$(template security); EXPECT=${EXPECT//<N>/42}; EXPECT=${EXPECT//<MODE>/slice}; EXPECT=${EXPECT//<DIFF_PATH>/$W/review.patch}
assert_eq "security: the prompt is the template, slots filled, nothing else" "$(cat "$D/security.prompt.md" 2>/dev/null)" "$EXPECT"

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
refused "a security mode other than slice or prd" security 42 full "$W/review.patch" "$D"
refused "an issue that is not a number" thermo x42 "$W/review.patch" "$D"
refused "a missing diff" thermo 42 "$W/none.patch" "$D"
refused "a missing directory" thermo 42 "$W/review.patch" "$W/nodir"
refused "a missing argument" thermo 42 "$W/review.patch"
refused "an unknown flag" --verbose thermo 42 "$W/review.patch" "$D"

# --- coordinated file mode and the code-root line -------------------------------
rm -f "$D"/*.prompt.md
OUT=$(bash "$SP" --file-mode thermo 42 "$W/review.patch" "$D" 2>/dev/null)
F=$(cat "$OUT" 2>/dev/null)
ENDING="Write your full return, exactly as the prompt above asks for it, to \`$D/thermo.out.md.tmp\`, then rename it to \`$D/thermo.out.md\`. Those two files are the one exception to the rule against editing files; write nothing else. Then reply with only that path, your return's summary line if it has one, and at most five bullets."
assert_eq "--file-mode: ends with the file-mode ending, paths filled" "$(flat "$(tail -4 <<<"$F")")" "$ENDING "
assert_eq "--file-mode: keeps the whole template before it" "${F:0:${#EXPECT_T}}" "$EXPECT_T"
assert_nomatch "without --file-mode there is no file-mode ending" "$T" ".out.md"
REPO="$W/repo"; git init -q "$REPO"
OUT=$(cd "$REPO" && bash "$SP" --code-root /tmp/snap abc1234 deepening 42 slice "$W/review.patch" "$D" 2>/dev/null)
assert_eq "--code-root: the prompt starts with the code-root line" "$(head -1 "$OUT")" \
  "Code root: \`/tmp/snap\` (snapshot of \`abc1234\`); read code there, not in the working tree. Working directory (repo root): \`$REPO\`."
assert_eq "--code-root: then a blank line and the template" "$(sed -n '2p;3p' "$OUT")" $'\n'"SKILLS TO LOAD: $PROOT/skills/codebase-design/SKILL.md, $PROOT/skills/brevity/SKILL.md"
OUT=$(bash "$SP" --file-mode design s "$W/nolens" 2>/dev/null); RC=$?
assert_eq "a lens site still needs its lens directory" "$RC" "2"

# --- all six sites, inline and file mode -------------------------------------
L="$W/lens"; mkdir -p "$L"
printf 'orientation <SUBJECT> stays\n' > "$L/orientation.md"; printf 'pinned <N> stays\n' > "$L/pinned.md"
printf 'Q1 What seam? <SUBJECT> stays\nQ2 Who owns it?\nQ3 Done before?\n' > "$L/questions.md"
printf 'Q1 heavy (no-tiebreaker) → seam\nQ2 heavy (no-tiebreaker) → ownership\nQ3 heavy (no-tiebreaker) → prior-art\n' > "$L/gate.md"
build() { # <file-mode flag or ""> <site>: build into the site's directory, print the path
  local fm=$1 site=$2
  case $site in
    thermo) bash "$SP" ${fm:+"$fm"} thermo 42 "$W/review.patch" "$D" ;;
    deepening|security) bash "$SP" ${fm:+"$fm"} "$site" 42 slice "$W/review.patch" "$D" ;;
    *) bash "$SP" ${fm:+"$fm"} "$site" '#42' "$L" ;;
  esac 2>/dev/null
}
for fm in "" --file-mode; do
  m=${fm:-inline}
  for site in design strategy precedent thermo deepening security; do
    case $site in thermo|deepening|security) dir=$D ;; *) dir=$L ;; esac
    rm -f "$dir/$site.prompt.md"
    out=$(build "$fm" "$site"); rc=$?
    assert_eq "$m $site: exits 0 and prints its prompt path" "$rc $out" "0 $dir/$site.prompt.md"
    G=$(cat "$dir/$site.prompt.md" 2>/dev/null)
    skills=$(sed -n 's/^SKILLS TO LOAD: //p' <<<"$G")
    bad=""; IFS=, read -ra list <<<"$skills"
    for k in "${list[@]}"; do k=${k# }; case $k in "$PROOT"/skills/*/SKILL.md) [ -f "$k" ] || bad="$bad $k" ;; *) bad="$bad $k" ;; esac; done
    assert_eq "$m $site: loads each skill by an existing absolute SKILL.md path" "${#list[@]}:$bad" "${#list[@]}:"
    for slot in "<N>" "<DIFF_PATH>" "<MODE>" "<ORIENTATION>" "<QUESTIONS>" "<PINNED>"; do
      assert_nomatch "$m $site: leaves no $slot slot" "$(grep -v 'stays$' <<<"$G")" "$slot"
    done
    case $site in thermo|deepening|security) ;; *)
      assert_nomatch "$m $site: fills <SUBJECT> in the template" "$(grep -v 'stays$' <<<"$G")" "<SUBJECT>"
      for line in 'orientation <SUBJECT> stays' 'Q1 What seam? <SUBJECT> stays' 'pinned <N> stays'; do
        case $line in Q1*) [ "$site" = design ] || continue ;; esac
        assert_eq "$m $site: inserts a context line verbatim: $line" "$(grep -cxF "$line" <<<"$G")" "1"
      done ;;
    esac
    if [ -n "$fm" ]; then
      assert_match "$m $site: allows writing only its own result pair" "$(flat "$G")" \
        "to \`$dir/$site.out.md.tmp\`, then rename it to \`$dir/$site.out.md\`. Those two files are the one exception"
    else
      assert_nomatch "$m $site: stays fully read-only" "$G" ".out.md"
      assert_match "$m $site: forbids editing any file" "$(flat "$G")" "MUST NOT edit any"
    fi
  done
done

# --- a broken template writes nothing -------------------------------------------
B="$W/plugin"; mkdir -p "$B"; cp -R "$ROOT/scripts" "$ROOT/references" "$ROOT/skills" "$B/"
sed -i.bak '/^## Dispatch message template/d' "$B/references/thermo-subagent.md"
sed -i.bak 's/^SKILLS TO LOAD: codebase-design, brevity$/SKILLS TO LOAD: codebase-design, nosuch/' "$B/references/deepening-subagent.md"
rm -f "$D"/*.prompt.md
for args in "thermo 42 $W/review.patch $D" "deepening 42 prd $W/review.patch $D"; do
  site=${args%% *}
  for fm in "" --file-mode; do
    # shellcheck disable=SC2086 # the arguments hold no spaces
    out=$(bash "$B/scripts/subagent-prompt.sh" $fm $args 2>"$W/err"); rc=$?
    assert_eq "${fm:-inline} $site with a broken template: exits 2 and prints no path" "$rc $out" "2 "
    assert_eq "${fm:-inline} $site with a broken template: writes no file" "$(ls -A "$D")" ""
  done
done
assert_match "a missing template block is named" "$(bash "$B/scripts/subagent-prompt.sh" thermo 42 "$W/review.patch" "$D" 2>&1)" \
  "no '## Dispatch message template' block"
assert_match "a skill the plugin lacks is named" "$(bash "$B/scripts/subagent-prompt.sh" deepening 42 prd "$W/review.patch" "$D" 2>&1)" \
  "SKILLS TO LOAD names 'nosuch'"

# --- dispatch wording in the four references -----------------------------------
for f in interview-lenses thermo-subagent deepening-subagent security-subagent; do
  T=$(flat "$(cat "$REF/$f.md")")
  assert_match "$f.md dispatches by file" "$T" "The dispatch message is only: \"Read \`<path>\` and follow it exactly.\""
  assert_match "$f.md builds the prompt with the builder" "$T" "{plugin}/scripts/subagent-prompt.sh"
done
# Thermo, deepening and security share one directory rule; the others link it.
DD=$(flat "$(between '^## Dispatch directory' "$REF/thermo-subagent.md" '^## Dispatch message')")
assert_match "the dispatch directory rule takes one dispatch_dir" "$DD" 'dispatch.sh" dispatch_dir <N>'
assert_match "…adds --file-mode when coordinated" "$DD" "--file-mode"
assert_match "…pins a review's reads to the fetched PR head" "$DD" "'s fetched PR head \`\$HEAD_SHA\`"
assert_match "…cleans up after every requested pass" "$DD" "every pass it requested"
for f in deepening security; do
  assert_match "$f uses the shared rule" "$(cat "$REF/$f-subagent.md")" "(thermo-subagent.md#dispatch-directory)"
done
assert_nomatch "interview-lenses no longer substitutes slots by hand" "$(flat "$(cat "$REF/interview-lenses.md")")" \
  "slots substituted"
assert_match "paths.md names the builder" "$(cat "$REF/paths.md")" "subagent-prompt.sh"
assert_eq "no file names the old builder" \
  "$(grep -rl 'lens-prompt\.sh' "$ROOT/skills" "$ROOT/references" "$ROOT/scripts" "$ROOT/README.md")" ""

printf '\n1..%d\n# pass %d fail %d\n' "$((PASS + FAIL))" "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
