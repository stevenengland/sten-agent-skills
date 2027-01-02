# The sandbox repository as the driver's checkout, with lib/fake-gh.sh's GitHub and
# what the route's suites (route*.test.sh) share. Source it after HERE.
. "$HERE/lib/assert.sh"
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)
# shellcheck source=../scripts/route.sh
source "$ROOT/scripts/route.sh"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
# The PR scope comes from stenswf_config prScope: isolate it from the
# developer's own git config. PRD scope here; the suites about slice scope unset
# it, and a test that needs one scope names it.
export GIT_CONFIG_GLOBAL="$WORK/global.gitconfig" GIT_CONFIG_NOSYSTEM=1
printf '[user]\n\tname = Route Test\n\temail = route@test.invalid\n' > "$GIT_CONFIG_GLOBAL"
export STENSWF_PR_SCOPE=prd
# One owner merge per slice: the route of a PRD without a feature branch. The
# other one is integration*.test.sh's.
export STENSWF_OWNER_REVIEW=slice

. "$HERE/lib/fake-gh.sh"
# The sandbox repo is the driver's checkout; prd_target reads its origin,
# and the driver's first step fetches its default branch.
git init -q --bare "$WORK/sandbox-origin.git" && git remote add origin "$WORK/sandbox-origin.git"
git commit -q --allow-empty -m init && git push -q origin HEAD:master 2>/dev/null
prd 107   # the tracer's PRD lists no slices
issue 108 "slice — AFK" true 107

env_file() { printf '%s\n' "$@" > "$WORK/envelope.txt"; echo "$WORK/envelope.txt"; }
# Under `bash -e`, as a driver may run it, route_next still prints its one line.
under_e() { bash -ec 'source "$1/scripts/route.sh"; route_next "${@:2}"' _ "$ROOT" "$@" 2>/dev/null; }
plan_lite()  { mkdir -p ".stenswf/$1" && echo plan > ".stenswf/$1/plan-light.md"; }
plan_heavy() { mkdir -p ".stenswf/$1" && echo '{"tasks": []}' > ".stenswf/$1/manifest.json"; }
U=https://github.com/o/r/issues

# The slice's PR, and the head its loop pair converged on.
PR=https://github.com/o/r/pull/130
jq '.pulls["130"] = {number: 130, url: "https://github.com/o/r/pull/130", state: "OPEN", headRefName: "impl/130-x"}' "$GH" > "$GH.t" && mv "$GH.t" "$GH"
H=5aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
# pr <head> [<name>:<STATE>[:req]...]: the PR's head and its checks.
pr() { local h=$1 c; shift
  c=$(for x in "$@"; do IFS=: read -r n st r <<<"$x"
    jq -nc --arg n "$n" --arg s "$st" --arg r "$r" '{name: $n, state: $s, required: ($r == "req")}'; done | jq -sc .)
  jq --arg u "$PR" --arg h "$h" --argjson c "$c" '.pulls[$u | split("/") | last] += {number: ($u | split("/") | last | tonumber),
    url: $u, state: "CLOSED", headRefOid: $h, checks: $c}' "$GH" > "$GH.t" && mv "$GH.t" "$GH"; }
set_pr() { jq --arg u "${PR##*/}" ".pulls[\$u] |= ($1)" "$GH" > "$GH.t" && mv "$GH.t" "$GH"; }
# Its review threads: a new one, one left open on purpose, a disputed one.
T_NEW='[{"id": 1100, "comments": [{"body": "please rename this"}]}]'
T_LEFT='[{"id": 1100, "comments": [{"body": "x"}, {"body": "no: <!-- stenswf-left-open: out of scope -->"}]}]'
T_DISPUTED='[{"id": 1100, "comments": [{"body": "x"}, {"body": "<!-- stenswf-left-open: y -->"}, {"body": "<!-- stenswf-reraise: ab -->"}]}]'
# evidence <pr-number> <sha> <outcome line>: a final-only verification kept
# for that PR and head (final_checks_save, scripts/pr-threads.sh).
evidence() { mkdir -p .stenswf/_checks && printf '%s %s final-only %s\n' "$1" "$2" "$3" > ".stenswf/_checks/$1"; }
RR="$ROOT/scripts/run-record.sh"
# The heads of two slice PRs.
HA=5a01aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa; HB=5b02bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
# converged <pr> <head> [<check>:<STATE>...]: the pair converged on <head>, with those checks.
converged() { local n=$1 h=$2 c; shift 2
  c=$(for x in "$@"; do jq -nc --arg n "${x%%:*}" --arg s "${x#*:}" '{name: $n, state: $s, required: true}'; done | jq -sc .)
  jq --arg n "$n" --arg m "reviewer loop: nothing more to say

<!-- stenswf-converged: $h -->" --argjson c "$c" '.pulls[$n].comments = [{body: $m}] | .pulls[$n].checks = $c' \
  "$GH" > "$GH.t" && mv "$GH.t" "$GH"; }
mkrun() { mkdir -p ".stenswf/_runs/$1"; printf '# Run x\n\nphase: %s\nissue: %s\n' "$2" "$3" > ".stenswf/_runs/$1/state.md"; }
# The driver's first step, run as written: it finds its run or starts one and
# records the route's issues, so a restart on any of them keeps the run.
driver_entry() { driver_step1 "$1" | tail -n1; }
driver_step1() { local b
  b=$(awk '/^## Driver/ { d = 1 } d && $0 == "   ```bash" { on = 1; next } on && $0 == "   ```" { exit } on { print substr($0, 4) }' \
    "$ROOT/skills/coordinate/SKILL.md")
  b=${b//<issue>/$1}; b=${b//\{plugin\}\/scripts\//$ROOT/scripts/}
  bash -c "$b"$'\n''echo "$RUN"' 2>/dev/null; }
# The driver parks a worker's human-tier checkpoint with the block
# coordination-route.md#unattended gives, replayed; $DRUN is the driver's run.
PARK_BLOCK=$(given "$(fenced_bash "comment to a file and post it on the checkpoint's issue, keyed by its ID:" "$ROOT/references/coordination-route.md")" RUN)
# park <issue> <worker skill>: the worker's open checkpoint on <issue>, parked by the driver.
park() { local w c f b
  w=$(bash "$RR" run_start "$2"); c=$(bash "$RR" checkpoint_open "$w" "Which retention period?" "$1")
  f=$(mktemp); printf 'Which retention period?\n\nDECISION_NEEDED\nDecision:       Which retention period?\n' > "$f"
  b=${PARK_BLOCK//\{plugin\}\/scripts/$ROOT/scripts}; b=${b//\{plugin\}\/skills\/visual-pr/$ROOT/skills/visual-pr}; b=${b//<checkpoint-id>/$c}; b=${b//<issue>/$1}; b=${b//<comment-file>/$f}
  RUN=$DRUN bash -c "$b" >/dev/null 2>&1; rm -f "$f"
  printf '%s\n' "$c"; }
unattended() { STENSWF_UNATTENDED=1 route_next "$@"; }
