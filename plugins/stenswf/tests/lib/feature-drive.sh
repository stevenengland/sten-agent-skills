# Plays a whole run of the driver on a PRD's feature branch: routes, acts as the
# workers would, and routes again. Source it after lib/feature-fixture.sh.
merges() { git log --merges --format=%s "$1" | grep -c "$2"; }

# The loop pair on <pr-url>: the specialists due, each thread and each piece of
# feedback handled, then convergence.
pair() {
  local n=${1##*/} ctx due k v rest
  ctx=$(pr_context "$n") || { echo "pair: no context" >&2; return 1; }
  due=$(specialists_due "$ctx" full); [ -z "$due" ] || note_specialists "$n" "$(head_of "$1")" "ran" $due >/dev/null
  echo "$n $(echo $due)" >> "$WORK/specialists"
  resolve_all "$1"
  while IFS=$'\t' read -r k v rest; do [ -z "$k" ] || { echo "$rest" >> "$WORK/fed"; feedback_handled "$n" "$k" "$v" applied "Done." >/dev/null; }; done < <(feedback_open "$n")
  converge_or_hold "$n" "$(head_of "$1")" >/dev/null
}
# drive <prd> [<stop-at-action>]: route and act until a hand-back, or until an
# action that starts with the second argument, which is not carried out. Each
# action goes to $LOG; on_<word> functions play what happens around it.
drive() {
  local act s i; : > "$LOG"
  for i in $(seq 80); do
    act=$(go "$1"); echo "$act" >> "$LOG"
    [ -z "${2:-}" ] || [[ $act != "$2"* ]] || { echo "$act"; return; }
    set -- "$1" "${2:-}" $act
    case $3 in
      START_FEATURE) ig feature_start "$4" >/dev/null ;;
      MERGE_SLICE) ig feature_merge "$4" "$5" "$6" > "$WORK/out" || cat "$WORK/out" >&2 ;;
      CLOSE_SLICE) ig feature_close "$4" "$5" >/dev/null ;;
      SYNC_FEATURE) ig feature_sync "$4" "${VERIFY:-true}" > "$WORK/out" 2>/dev/null || { cat "$WORK/out"; return; } ;;
      FINAL_PR) ig feature_final "$4" > "$WORK/out" || { cat "$WORK/out"; return; } ;;
      CLOSE) forge issue_close "$4" completed ;;
      DISPATCH)
        case $4 in
          review-loop+apply-loop) pair "$5" ;;
          ship-light) ship "$5" "$(file_of "$5")" >/dev/null; on_shipped "$5" ;;
        esac
        for s in $(grep -oE 'plan-light [0-9]+' <<<"$act" | cut -d' ' -f2); do planned "$s"; done ;;
      *) echo "$act"; return ;;
    esac
    set -- "$1" "$2"
  done; echo "no end after 80 actions"
}
LOG="$WORK/log"; file_of() { echo "s$1"; }; on_shipped() { :; }
did() { grep -c "^$1" "$WORK"/log*; }
