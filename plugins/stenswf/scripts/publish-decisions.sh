#!/usr/bin/env bash
# Publish a slice's decision anchor to durable, non-local surfaces.
#
# `.stenswf/` is gitignored, so `.stenswf/<N>/decisions.md` dies with the
# working copy. This script renders the anchor's ACTIVE entries into a
# marker-delimited markdown block for the PR body and the wrap-up issue
# comment. Contract: plugins/stenswf/README.md#decision-anchor-contract.
#
# Usage:
#   publish-decisions.sh render [--excerpt] <issue>   # block on stdout
#   publish-decisions.sh pr-body <issue>              # block for a new PR body
#   publish-decisions.sh trailer <issue>              # commit-message trailers
#   publish-decisions.sh pr <issue> <pr>              # upsert into PR body
#   publish-decisions.sh issue <issue>                # upsert the decisions comment
#   publish-decisions.sh path <issue> <file>          # <file>, live else newest archived
#
# render            all active entries, regardless of category or Refs.
# render --excerpt  the committed docs/ tier: active ∩ {arch, decision} ∩ has
#                   a file-path Ref, and no markers or heading.
# pr-body           the compact PR form, for appending to a PR body before
#                   `gh pr create`: one line per entry the slice made itself,
#                   the PRD's entries as one count line. The issue comment
#                   keeps the full entries.
#
# Destinations check the publishing keys (README.md#policy-configuration):
# pr-body and pr check publishPrBody, issue publishIssueComment, trailer
# publishTrailers. A key set to false makes its mode a silent no-op. `render`
# is never gated, so the committed excerpt renders whatever the keys say.
# idLabels=false strips D<n>/AC#<n>/T<n> labels from pr-body, pr and trailer
# output; render and issue keep them.
# path              .stenswf/<issue>/<file> when non-empty, else the newest
#                   .stenswf/.archive/<issue>-*/<file>; exit 1, no output, when
#                   neither exists. Never gated.
# trailer           the repo-durable tier: `Decision:`/`Rationale:`/`Touches:`
#                   lines for entries not yet recorded in this branch's
#                   history. Contract: README.md#recording-in-git.
# pr / issue        idempotent: replace an existing block, preserve
#                   everything outside the markers, remove the block when
#                   the render is empty. `issue` owns ONE comment per issue
#                   and every publisher targets it, so the issue never
#                   accumulates contradicting blocks. `pr` writes the compact
#                   form, and only to a PR that closes exactly <issue> in
#                   slice scope: a PRD-scope PR carries no block, also while
#                   it closes only its first slice.
#
# A missing anchor is a silent no-op (exit 0), matching the read contract:
# absence is a context note, not an error.
set -eu

. "$(dirname "$0")/config.sh"
. "$(dirname "$0")/base-ref.sh"
. "$(dirname "$0")/extractors.sh"
. "$(dirname -- "${BASH_SOURCE[0]}")/repo-root.sh" && cd "$STENSWF_TOP" || exit 1

# Succeeds when the key allows publishing; an invalid value exits 1.
publishing() {
  _on=$(stenswf_config "$1") || exit 1
  [ "$_on" = "true" ]
}

# idLabels=false: the composed text drops its labels. Exits on an invalid value.
labels_off() {
  _l=$(stenswf_config idLabels) || exit 1
  [ "$_l" = "false" ]
}

# Remove D<n>, AC#<n> and T<n> labels from rendered or trailer text, then
# tidy the punctuation and drop fields left empty. Byte-wise for the em dash.
strip_labels() {
  _tok='(^|[^[:alnum:]_])(AC#[0-9]+|[DT][0-9]+)([^[:alnum:]_]|$)'
  LC_ALL=C sed -E \
    -e 's/^(- (⚠ )?)\*\*D[0-9]+\*\* /\1/' \
    -e 's@(#[0-9]+)/D[0-9]+@\1@g' \
    -e 's/^(### (⚠ )?)D[0-9]+ — /\1/' \
    -e "s/$_tok/\\1\\3/g" -e "s/$_tok/\\1\\3/g" \
    -e 's/([^[:space:]])[[:space:]]{2,}/\1 /g' \
    -e 's/,([[:space:]]*,)+/,/g' \
    -e 's/^(- \*\*[A-Za-z]+:\*\*|[A-Za-z]+:)[[:space:]]*((,|—)[[:space:]]*)+/\1 /' \
    -e 's/[[:space:]]*,[[:space:]]*$//' \
    -e '/^(- \*\*(Refs|Supersedes):\*\*|Touches:)[[:space:]]*$/d'
}

# Composed PR text: labels stripped when idLabels=false.
compose() {
  if labels_off; then strip_labels; else cat; fi
}

MARK_START='<!-- stenswf:decisions:start -->'
MARK_END='<!-- stenswf:decisions:end -->'
US=$(printf '\037')

# <issue>'s <file>: the live one if non-empty, else the newest archived one.
# Owner of the live-or-archived fallback that review/prd.md, apply's wrap-up
# and apply/decisions-excerpt.md need. Exit 1 with no output when neither.
issue_path() {
  _p=".stenswf/$1/$2"
  if [ -s "$_p" ]; then
    printf '%s\n' "$_p"
    return 0
  fi
  _p=$(ls -1d .stenswf/.archive/"$1"-*/"$2" 2>/dev/null | sort | tail -1)
  if [ -n "$_p" ] && [ -s "$_p" ]; then
    printf '%s\n' "$_p"
    return 0
  fi
  return 1
}

# Live anchor, else the newest archived one.
anchor_path() { issue_path "$1" decisions.md; }

# Parse an anchor into one US-separated record per ACTIVE entry:
#   id US header US category US source US rationale US refs US supersedes US parked
# Active = header `### D<n> `; strikethrough `### ~~D<n>~~` never matches.
# The header is carried verbatim so the em-dash title survives locales and
# awk variants that mishandle multibyte character classes.
parse_anchor() {
  awk -v CURATED="${2:-0}" '
    function val(s) {
      sub(/^- \*\*[^*]*:\*\*[[:space:]]*/, "", s)
      sub(/[[:space:]]+$/, "", s)
      return s
    }
    function reset() {
      id=""; header=""; cat=""; src=""; rat=""; refs=""; sup=""; parked=0; hasref=0
      last=""
    }
    function emit() {
      if (id == "") return
      if (CURATED == 1 && cat != "arch" && cat != "decision") { reset(); return }
      if (CURATED == 1 && hasref == 0) { reset(); return }
      printf "%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\n",
             id, header, cat, src, rat, refs, sup, parked
      reset()
    }
    BEGIN { reset() }
    /^### / {
      emit()
      if ($0 ~ /^### D[0-9]+ /) {
        header = $0
        sub(/[[:space:]]+$/, "", header)
        match($0, /D[0-9]+/)
        id = substr($0, RSTART, RLENGTH)
      }
      next
    }
    # Any other heading ends the entry: the `## Decided by coordinator` digest
    # (coordination.md) lists entries that render anyway, so it is skipped.
    /^##? / { emit(); next }
    id == "" { next }
    # A blank line ends any wrapped value. Nothing legitimately continues
    # across one, and without this a stray paragraph would be swallowed into
    # whichever field happened to come last.
    /^[[:space:]]*$/ { last = ""; next }
    /^- \*\*Category:\*\*/   { cat  = val($0); last = "cat";  next }
    /^- \*\*Source:\*\*/     { src  = val($0); last = "src";  next }
    /^- \*\*Rationale:\*\*/  { rat  = val($0); last = "rat";  next }
    /^- \*\*Supersedes:\*\*/ { sup  = val($0); last = "sup";  next }
    /^- \*\*Refs:\*\*/       { refs = val($0); last = "refs"; if (refs ~ /\//) hasref = 1; next }
    # Canonical field form, plus the legacy bare paragraph. Both anchored to
    # line start so the word "parked" inside a rationale never sets the flag.
    /^- \*\*Status:\*\*[[:space:]]*parked/ { parked = 1; last = ""; next }
    /^status:[[:space:]]*parked/           { parked = 1; last = ""; next }
    # Wrapped field value. Every doc in this repo hard-wraps at ~72 columns,
    # so an agent writing an anchor produces these routinely — dropping them
    # silently truncates the rationale on every surface at once, and the
    # entry still renders, so nothing looks wrong.
    last != "" {
      cont = $0
      sub(/^[[:space:]]+/, "", cont)
      sub(/[[:space:]]+$/, "", cont)
      if (cont == "") next
      if      (last == "cat")  cat  = cat  " " cont
      else if (last == "src")  src  = src  " " cont
      else if (last == "rat")  rat  = rat  " " cont
      else if (last == "sup")  sup  = sup  " " cont
      else if (last == "refs") { refs = refs " " cont; if (refs ~ /\//) hasref = 1 }
      next
    }
    END { emit() }
  ' "$1"
}

# One entry of a PRD anchor, as a US-separated record. Used to fill in the
# rationale that inherited stubs deliberately omit (inherit-decisions.sh
# writes `Source: #<PRD>/D<n>` and expects the reader to hop to a local
# file — a dangling pointer once published). Returns the whole record so
# the caller splits it once instead of re-parsing the anchor per field.
lookup_prd_entry() {
  _src=$(anchor_path "$1") || return 1
  parse_anchor "$_src" 0 | awk -F"$US" -v id="$2" '
    $1 == id { print; found = 1; exit }
    END { exit(found ? 0 : 1) }
  '
}

# Resolve an inherited stub in place, rewriting the caller's `cat`, `src` and
# `rat` loop variables. inherit-decisions.sh writes `Source: #<PRD>/D<n>` and
# no rationale, expecting the reader to hop to a local file; every durable
# surface has to inline the parent's reasoning instead. Both renderers need
# the identical resolution, and a second copy would drift.
resolve_inherited() {
  [ "$cat" = "inherited" ] || return 0
  _prd=$(printf '%s' "$src" | sed -n 's|^#\([0-9][0-9]*\)/.*$|\1|p')
  _stub_id=$(printf '%s' "$src" | sed -n 's|^#[0-9][0-9]*/\(D[0-9][0-9]*\)$|\1|p')
  [ -n "$_prd" ] && [ -n "$_stub_id" ] || return 0

  _rec=$(lookup_prd_entry "$_prd" "$_stub_id" 2>/dev/null) || _rec=""
  _rcat=$(printf '%s' "$_rec" | cut -d"$US" -f3)
  _rrat=$(printf '%s' "$_rec" | cut -d"$US" -f5)

  cat="${_rcat:-inherited}"
  # inherit-decisions.sh already suffixes the header; don't repeat it.
  case "$header" in
    *"inherited from #$_prd"*) ;;
    *) cat="$cat (inherited from #$_prd)" ;;
  esac
  rat="${_rrat:-see #$_prd — entry $_stub_id}"
  src="#$_prd"
}

render() {
  # --excerpt = the committed docs/ tier: strict curation filter, and no
  # markers or heading (the excerpt file supplies its own). The two always
  # travelled together, so they are one mode rather than two flags.
  _excerpt=0
  if [ "${1:-}" = "--excerpt" ]; then
    _excerpt=1
    shift
  fi
  _issue="${1:-}"
  [ -n "$_issue" ] || { echo "usage: publish-decisions.sh render [--excerpt] <issue>" >&2; exit 2; }

  _anchor=$(anchor_path "$_issue") || return 0
  _records=$(parse_anchor "$_anchor" "$_excerpt")
  [ -n "$_records" ] || return 0

  if [ "$_excerpt" = "0" ]; then
    printf '%s\n' "$MARK_START"
    printf '## Decisions\n\n'
    printf 'Recorded during the stenswf workflow for #%s. Superseded entries omitted.\n' "$_issue"
    printf 'Rendered from the local decision anchor by `publish-decisions.sh`.\n'
  fi

  printf '%s\n' "$_records" | while IFS="$US" read -r id header cat src rat refs sup parked; do
    resolve_inherited

    printf '\n'
    if [ "$parked" = "1" ]; then
      printf '### ⚠ %s\n' "${header#\#\#\# }"
    else
      printf '%s\n' "$header"
    fi
    printf '\n'
    [ -n "$cat" ]  && printf -- '- **Category:** %s\n' "$cat"
    [ -n "$src" ]  && printf -- '- **Source:** %s\n' "$src"
    [ -n "$rat" ]  && printf -- '- **Rationale:** %s\n' "$rat"
    [ -n "$refs" ] && printf -- '- **Refs:** %s\n' "$refs"
    [ -n "$sup" ]  && printf -- '- **Supersedes:** %s\n' "$sup"
    [ "$parked" = "1" ] && printf -- '- **Status:** parked — blocking until resolved\n'
    true
  done

  [ "$_excerpt" = "0" ] && printf '\n%s\n' "$MARK_END"
  return 0
}

# The compact PR form of the block: the slice's own active entries as one
# bullet each (title and rationale), a parked one flagged, and the inherited
# PRD entries as one count line. Category, Source, Refs and Supersedes stay
# on the issue comment, which `render` fills in full. A parked entry always
# gets a bullet, inherited or not: it blocks, so it must be seen.
render_compact() {
  _issue="${1:-}"
  [ -n "$_issue" ] || { echo "usage: publish-decisions.sh pr-body <issue>" >&2; exit 2; }

  _anchor=$(anchor_path "$_issue") || return 0
  _records=$(parse_anchor "$_anchor" 0)
  [ -n "$_records" ] || return 0

  # "PRD #37's 16 decisions", one per parent PRD, in order of first use.
  _follows=$(printf '%s\n' "$_records" | awk -F"$US" '
    $3 == "inherited" && $8 != "1" && match($4, /^#[0-9]+\//) {
      p = substr($4, 2, RLENGTH - 2)
      if (!(p in n)) order[++k] = p
      n[p]++
    }
    END {
      for (i = 1; i <= k; i++) {
        p = order[i]
        s = s (i > 1 ? ", " : "") "PRD #" p "'"'"'s " n[p] " decision" (n[p] == 1 ? "" : "s")
      }
      print s
    }')

  printf '%s\n' "$MARK_START"
  printf '## Decisions\n\n'
  printf 'Made for #%s; full entries are on its decisions comment.' "$_issue"
  [ -z "$_follows" ] || printf ' Also follows %s.' "$_follows"
  printf '\n'

  _first=1
  printf '%s\n' "$_records" | while IFS="$US" read -r id header cat src rat refs sup parked; do
    [ "$cat" != "inherited" ] || [ "$parked" = "1" ] || continue
    resolve_inherited
    _title="${header#\#\#\# $id }"
    _title="${_title#— }"
    if [ "$_first" = 1 ]; then printf '\n'; _first=0; fi
    if [ "$parked" = "1" ]; then
      printf -- '- ⚠ **%s** %s — parked, blocking until resolved%s\n' "$id" "$_title" "${rat:+: $rat}"
    else
      printf -- '- **%s** %s%s\n' "$id" "$_title" "${rat:+ — $rat}"
    fi
  done

  printf '\n%s\n' "$MARK_END"
}

# Decision trailer lines already recorded in this branch's history, one per line.
#
# The branch history is the record; there is no cache to drift, and `--amend`
# and rebase re-derive correctly because the rewritten log is what gets
# scanned. Scope is the branch's own commits — everything since it diverged
# from the default branch — so a key merged long ago on another branch never
# suppresses an emission here.
emitted_keys() {
  _base=$(git merge-base HEAD "$(integration_base 2>/dev/null)" 2>/dev/null) || _base=""

  # No remote, no merge-base, or a branch with no commits yet: fall back to a
  # bounded scan rather than failing. Over-emitting a duplicate trailer is a
  # cosmetic loss; under-emitting silently drops a decision from the record.
  if [ -n "$_base" ]; then
    git log "$_base..HEAD" --format=%B 2>/dev/null
  else
    git log -100 --format=%B 2>/dev/null
  fi | grep -E '^Decision: ' | sort -u
  return 0
}

# Succeeds when a recorded trailer line holds <text> (with -x, is <text>):
# one this branch holds or, for an inherited PRD decision ($_inh=1), one any
# commit HEAD reaches holds, such as a sibling slice merged before this
# branch was cut.
#   recorded [-x] <text>
recorded() {
  _rx=""; [ "$1" = -x ] && { _rx=x; shift; }
  printf '%s\n' "$_seen" | grep -q"$_rx"F -- "$1" && return 0
  [ "$_inh" = 1 ] && git log HEAD --format=%B --fixed-strings --grep="$1" 2>/dev/null \
    | grep -q"$_rx"F -- "$1"
}

# Emit one trailer, wrapped to a readable width. Folding takes the whole
# `Token: value` line, not just the value, so the token's own width counts
# toward the limit. Continuation lines are indented, which is what keeps a
# wrapped value one trailer instead of the overflow parsing as a new one.
fold_line() {
  printf '%s\n' "$( \
    printf '%s' "$1" \
      | tr '\n\t' '  ' \
      | tr -s ' ' \
      | fold -s -w 76 \
      | sed -e 's/[[:space:]]*$//' -e '2,$s/^/  /' \
  )"
}

# Commit-message trailers for entries this branch has not recorded yet.
#
# Emits nothing (exit 0) when the anchor is missing or everything is already
# recorded. Call sites interpolate the result under `Refs:` in one paragraph
# (see references/conventional-commits.md); `$(...)` strips the trailing
# newline, so an empty emission leaves a bare `Refs: #N` and the commit is
# unchanged.
# One trailer line, its labels stripped when idLabels=false; nothing if that
# leaves it empty.
emit() {
  _x="$1"
  [ "$_off" = 1 ] && _x=$(printf '%s\n' "$_x" | strip_labels)
  [ -z "$_x" ] || fold_line "$_x"
}

trailer() {
  _issue="${1:-}"
  [ -n "$_issue" ] || { echo "usage: publish-decisions.sh trailer <issue>" >&2; exit 2; }

  _anchor=$(anchor_path "$_issue") || return 0
  _records=$(parse_anchor "$_anchor" 0)
  [ -n "$_records" ] || return 0

  _seen=$(emitted_keys)
  _off=0
  labels_off && _off=1

  printf '%s\n' "$_records" | while IFS="$US" read -r id header cat src rat refs sup parked; do
    # A parked entry is an open question, not a decision. It is recorded when
    # it resolves and the flag comes off; until then the ⚠ in the PR body and
    # issue comment — the current-state surfaces — is where it belongs.
    [ "$parked" = "1" ] && continue

    # Anchor IDs are local to an issue (references/local-id-hygiene.md), so a
    # bare D1 is ambiguous the moment two issues' commits share a history.
    # An inherited stub is its PRD's decision and keeps the PRD's key, so a
    # PRD decision is recorded once, not once per slice (#86 K36).
    _key="#$_issue/$id" _inh=0
    if [ "$cat" = "inherited" ]; then
      _inh=1
      _src_key=$(printf '%s' "$src" | sed -n 's|^\(#[0-9][0-9]*/D[0-9][0-9]*\)$|\1|p')
      [ -z "$_src_key" ] || _key=$_src_key
    fi
    if recorded "Decision: $_key ["; then
      continue
    fi

    resolve_inherited

    # `### D1 — Title` → `Title`. The em dash is stripped as bytes, so no
    # locale-dependent character class is involved.
    _title="${header#\#\#\# $id }"
    _title="${_title#— }"

    if [ -n "$sup" ]; then
      # Qualify only the leading id list. The field is `D3 — <free-text
      # reason>`, and a reason mentioning another entry ("the D3 experiment
      # showed…") must not be rewritten into a claim about what was retired.
      _sup_ids=$(printf '%s' "$sup" | sed -n 's|^\(D[0-9][0-9]*\([[:space:]]*,[[:space:]]*D[0-9][0-9]*\)*\).*|\1|p')
      if [ -n "$_sup_ids" ]; then
        _sup_why=$(printf '%s' "${sup#"$_sup_ids"}" \
          | sed -e 's|^[[:space:]]*||' -e 's|^—[[:space:]]*||' -e 's|^-[[:space:]]*||')
        _sup_q=$(printf '%s' "$_sup_ids" | sed "s|\(D[0-9][0-9]*\)|#$_issue/\1|g")
        [ "$_off" = 1 ] && _sup_q="#$_issue"
        if [ -n "$_sup_why" ]; then
          _title="supersedes $_sup_q ($_sup_why) — $_title"
        else
          _title="supersedes $_sup_q — $_title"
        fi
      fi
    fi

    _dec=$(emit "Decision: $_key [${cat:-decision}] $_title")
    # Without labels the key is gone, so the recorded first line is the key.
    if [ "$_off" = 1 ] && recorded -x "${_dec%%
*}"; then
      continue
    fi
    printf '%s\n' "$_dec"
    [ -n "$rat" ]  && emit "Rationale: $rat"
    # `Touches:`, not `Refs:` — the commit convention already spends `Refs:`
    # on `Refs: #<issue> T<id>`, and one token cannot carry two meanings.
    [ -n "$refs" ] && emit "Touches: $refs"
    true
  done
  return 0
}

# Replace the marked block in a body file, in place, preserving everything
# outside the markers so a human's edits survive every refresh. An empty
# block removes it. Shared by both upsert paths — the PR body and the
# dedicated decisions comment behave identically by construction.
merge_block() {
  _bf="$1"; _blk="$2"
  _mt="$_bf.merge"

  awk -v s="$MARK_START" -v e="$MARK_END" '
    { sub(/\r$/, "") }
    $0 == s { skip = 1; next }
    $0 == e { skip = 0; next }
    skip == 0 { print }
  ' "$_bf" > "$_mt"

  # Trim trailing blank lines left behind by the removed block.
  awk 'BEGIN { n = 0 }
       { lines[NR] = $0; if ($0 ~ /[^[:space:]]/) n = NR }
       END { for (i = 1; i <= n; i++) print lines[i] }' "$_mt" > "$_bf"
  rm -f "$_mt"

  if [ -n "$_blk" ]; then
    [ -s "$_bf" ] && printf '\n' >> "$_bf"
    printf '%s\n' "$_blk" >> "$_bf"
  fi
}

upsert_pr() {
  _issue="${1:-}"; _pr="${2:-}"
  if [ -z "$_issue" ] || [ -z "$_pr" ]; then
    echo "usage: publish-decisions.sh pr <issue> <pr>" >&2
    exit 2
  fi

  # Only a PR that ships this issue alone carries its block. A PR closing
  # several issues is a PRD-scope PR: each slice's entries stay on its own
  # issue comment, and rendering one issue's block there would claim to
  # speak for all of them.
  _closes=$(gh pr view "$_pr" --json closingIssuesReferences \
              -q '.closingIssuesReferences[].number') || {
    echo "publish-decisions: cannot read PR $_pr closing issues" >&2
    return 1
  }
  _closes=$(printf '%s\n' "$_closes" | grep -v '^$' | sed 's/^/#/' | paste -sd' ' -)
  if [ "$_closes" != "#$_issue" ]; then
    echo "publish-decisions: PR $_pr closes ${_closes:-no issue}, not #$_issue alone; its decisions block is left alone" >&2
    return 0
  fi
  # A PRD-scope PR closes only its first slice at first, so the count alone
  # cannot tell. The scope is the shippers' (pr-threads.sh prd_scope): the
  # prScope key, and a slice with a prd_ref.
  _scope=$(stenswf_config prScope) || return 1
  if [ "$_scope" = prd ]; then
    _ibody=$(gh api "repos/{owner}/{repo}/issues/$_issue" -q .body) || {
      echo "publish-decisions: cannot read issue $_issue" >&2
      return 1
    }
    if [ -n "$(get_fm prd_ref /dev/stdin <<<"$_ibody")" ]; then
      echo "publish-decisions: PR $_pr ships #$_issue in PRD scope; its decisions block is left alone" >&2
      return 0
    fi
  fi

  _block=$(render_compact "$_issue" | compose)

  _tmp=$(mktemp)
  trap 'rm -f "$_tmp" "$_tmp.merge"' EXIT

  gh pr view "$_pr" --json body -q .body > "$_tmp" || {
    echo "publish-decisions: cannot read PR $_pr body" >&2
    return 1
  }

  merge_block "$_tmp" "$_block"
  gh pr edit "$_pr" --body-file "$_tmp"
}

# The issue's single decisions comment. Every lifecycle skill that publishes
# to the issue targets this same comment, so a superseded entry disappears
# from the issue exactly as it does from the PR body. Appending a fresh
# comment per run would leave stale blocks visible forever, contradicted by
# a newer one further down, with no cue which is current.
upsert_issue() {
  _issue="${1:-}"
  [ -n "$_issue" ] || { echo "usage: publish-decisions.sh issue <issue>" >&2; exit 2; }

  _block=$(render "$_issue")

  # Restrict to comments we authored, so a human quoting the block in their
  # own comment is never overwritten. If the login is unavailable, fall back
  # to marker-only matching rather than posting a duplicate.
  _me=$(gh api user --jq .login 2>/dev/null) || _me=""
  _filter='.[] | select(.body | contains("'"$MARK_START"'"))'
  [ -n "$_me" ] && _filter="$_filter | select(.user.login == \"$_me\")"
  _filter="$_filter | .id"

  # Assign before piping: a pipeline's status is `tail`'s, so piping here
  # would make a failed listing indistinguishable from "no comment yet" — and
  # the fallback for that is to POST, which is how a rate limit or transient
  # 5xx turns into a second decisions comment. The older one then lingers
  # with stale content forever, because the next run's `tail -1` targets the
  # newer. Failing loudly is the only safe answer; the `pr` path does the same.
  _list=$(gh api "repos/{owner}/{repo}/issues/$_issue/comments" --paginate \
            --jq "$_filter") || {
    echo "publish-decisions: cannot list comments on issue $_issue" >&2
    return 1
  }
  _cid=$(printf '%s\n' "$_list" | tail -1)

  if [ -z "$_cid" ]; then
    # Nothing published yet. An empty anchor stays silent — most lite slices
    # decide nothing worth recording, and an empty comment is noise.
    [ -n "$_block" ] || return 0
    printf '%s\n' "$_block" | gh issue comment "$_issue" --body-file -
    return
  fi

  _tmp=$(mktemp)
  trap 'rm -f "$_tmp" "$_tmp.merge"' EXIT

  gh api "repos/{owner}/{repo}/issues/comments/$_cid" --jq .body > "$_tmp" || {
    echo "publish-decisions: cannot read comment $_cid on issue $_issue" >&2
    return 1
  }

  merge_block "$_tmp" "$_block"

  # A comment body cannot be empty. If every entry was superseded and the
  # comment carried nothing else, say so rather than leaving the last
  # rendered state standing.
  [ -s "$_tmp" ] || printf '_All recorded decisions were superseded._\n' > "$_tmp"

  gh api --method PATCH "repos/{owner}/{repo}/issues/comments/$_cid" \
    -F body=@"$_tmp" >/dev/null
}

CMD="${1:-}"
shift || true
case "$CMD" in
  render)  render "$@" ;;
  pr-body) if publishing publishPrBody;       then render_compact "$@" | compose; fi ;;
  trailer) if publishing publishTrailers;     then trailer "$@"; fi ;;
  pr)      if publishing publishPrBody;       then upsert_pr "$@"; fi ;;
  issue)   if publishing publishIssueComment; then upsert_issue "$@"; fi ;;
  path)
    [ $# -eq 2 ] || { echo "usage: publish-decisions.sh path <issue> <file>" >&2; exit 2; }
    issue_path "$@" ;;
  *)
    echo "usage: publish-decisions.sh render [--excerpt] <issue> | pr-body <issue> | trailer <issue> | pr <issue> <pr> | issue <issue> | path <issue> <file>" >&2
    exit 2
    ;;
esac
