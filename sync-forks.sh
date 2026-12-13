#!/usr/bin/env bash
# sync-forks.sh - fast-forward sync every fork under a GitHub owner from its upstream.
#
# Replaces the GitHub Actions workflow Opfour/repo-maintenance/.github/workflows/sync-forks.yml,
# which GitHub kept auto-disabling after 60 days of repo inactivity in a public repo.
#
# Sync is always a fast-forward via POST /repos/{owner}/{repo}/merge-upstream, so local
# divergence on a fork is never destroyed: those return 409 and are reported at the end.
#
# Usage:
#   sync-forks.sh [--dry-run] [--only a,b,c] [--limit N] [--quiet]
#
# Skip list: ~/.config/fork-sync/skip.txt (one repo name per line, # comments allowed)
# Log:       ~/.hermes/logs/fork-sync.log (rotated at 5 MB)
# Exit:      0 all clean, 1 some repos conflicted/failed, 2 fatal

set -uo pipefail
export PATH="$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin"
export GH_PAGER=cat

OWNER="${FORK_SYNC_OWNER:-Opfour}"
LOG="$HOME/.hermes/logs/fork-sync.log"
SKIP_FILE="$HOME/.config/fork-sync/skip.txt"
LOCK="/tmp/fork-sync.$(id -u).lock"

DRY=0; QUIET=0; ONLY=""; LIMIT=0
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=1 ;;
    --quiet)   QUIET=1 ;;
    --only)    ONLY="${2:-}"; shift ;;
    --limit)   LIMIT="${2:-0}"; shift ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
  shift
done

mkdir -p "$(dirname "$LOG")" "$(dirname "$SKIP_FILE")"
[ -f "$SKIP_FILE" ] || printf '%s\n' \
  '# Repos deliberately NOT auto-synced with upstream.' \
  '# One repo name per line. Keep forks here that carry custom commits.' \
  > "$SKIP_FILE"

# single instance only
exec 9>"$LOCK"
if ! flock -n 9; then
  echo "another sync-forks run is active, exiting" >&2
  exit 0
fi

log() { printf '%s %s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" "$*" >>"$LOG"; }
say() { [ "$QUIET" = 1 ] || printf '%s\n' "$*"; }

# rotate at 5MB
if [ -f "$LOG" ] && [ "$(stat -c%s "$LOG")" -gt 5242880 ]; then
  mv -f "$LOG" "$LOG.1"
fi

command -v gh >/dev/null || { echo "gh not found" >&2; exit 2; }
gh auth status >/dev/null 2>&1 || { echo "gh not authenticated" >&2; exit 2; }

# built-in skip list: upstream-owned non-forks plus repos with intentional local divergence
BUILTIN_SKIP=" aigf op4 g33kinfo infp posthog python scripts survival "

declare -A SKIP=()
while IFS= read -r line; do
  line="${line%%#*}"; line="$(printf '%s' "$line" | tr -d '[:space:]')"
  [ -n "$line" ] && SKIP["$line"]=1
done < "$SKIP_FILE"
for r in $BUILTIN_SKIP; do SKIP["$r"]=1; done

log "=== run start (dry=${DRY} only='${ONLY}' limit=${LIMIT}) ==="

if [ -n "$ONLY" ]; then
  mapfile -t NAMES < <(printf '%s' "$ONLY" | tr ',' '\n' | sed '/^$/d')
  declare -A BRANCH=()
  for n in "${NAMES[@]}"; do
    BRANCH["$n"]="$(gh api "repos/$OWNER/$n" --jq '.default_branch' 2>/dev/null)"
  done
else
  mapfile -t LIST < <(gh api "user/repos?per_page=100&affiliation=owner" --paginate \
    --jq '.[] | select(.fork==true) | "\(.name)\t\(.default_branch)"' 2>/dev/null | sort)
  NAMES=(); declare -A BRANCH=()
  for row in "${LIST[@]}"; do
    n="${row%%$'\t'*}"; BRANCH["$n"]="${row#*$'\t'}"; NAMES+=("$n")
  done
fi
[ "${#NAMES[@]}" -gt 0 ] || { log "FATAL no forks listed"; exit 2; }

synced=0; uptodate=0; conflict=0; failed=0; skipped=0; gone=0; n=0
CONFLICTS=(); FAILURES=(); GONE=()

for repo in "${NAMES[@]}"; do
  [ -n "${SKIP[$repo]:-}" ] && { skipped=$((skipped+1)); continue; }
  [ "$LIMIT" -gt 0 ] && [ "$n" -ge "$LIMIT" ] && break
  b="${BRANCH[$repo]:-}"
  if [ -z "$b" ]; then
    failed=$((failed+1)); FAILURES+=("$repo"); log "failed   $repo :: no default branch"; continue
  fi
  n=$((n+1))

  if [ "$DRY" = 1 ]; then say "would sync $OWNER/$repo ($b)"; continue; fi

  err="$(mktemp)"
  out="$(gh api -X POST "repos/$OWNER/$repo/merge-upstream" -f "branch=$b" 2>"$err")"; rc=$?
  errtxt="$(tr '\n' ' ' <"$err")"; rm -f "$err"
  mt="$(printf '%s' "$out" | sed -n 's/.*"merge_type":"\([A-Za-z-]*\)".*/\1/p')"

  if [ $rc -eq 0 ] && [ "$mt" = "fast-forward" ]; then
    synced=$((synced+1)); say "synced    $repo"; log "synced $repo ($b)"
  elif [ $rc -eq 0 ]; then
    uptodate=$((uptodate+1))
  elif printf '%s %s' "$errtxt" "$out" | grep -q 'HTTP 409\|Merge conflict'; then
    conflict=$((conflict+1)); CONFLICTS+=("$repo")
    log "conflict $repo :: $(printf '%s %s' "$errtxt" "$out" | cut -c1-180)"
  elif printf '%s %s' "$errtxt" "$out" | grep -q 'HTTP 404\|Repository access blocked'; then
    gone=$((gone+1)); GONE+=("$repo")
    log "no-upstream $repo :: $(printf '%s %s' "$errtxt" "$out" | cut -c1-180)"
  else
    failed=$((failed+1)); FAILURES+=("$repo")
    log "failed   $repo :: $(printf '%s %s' "$errtxt" "$out" | cut -c1-180)"
  fi
done

summary="synced=$synced uptodate=$uptodate conflicts=$conflict no_upstream=$gone failed=$failed skipped=$skipped checked=$n"
say "$summary"; log "$summary"
[ "${#CONFLICTS[@]}" -gt 0 ] && { say "conflicts: ${CONFLICTS[*]}"; log "conflicts: ${CONFLICTS[*]}"; }
[ "${#GONE[@]}" -gt 0 ]      && { say "upstream gone: ${GONE[*]}"; log "no-upstream: ${GONE[*]}"; }
[ "${#FAILURES[@]}" -gt 0 ]  && { say "failed: ${FAILURES[*]}";  log "failures: ${FAILURES[*]}"; }

rc=$(( (conflict + failed) > 0 ? 1 : 0 ))
log "=== run end rc=$rc ==="
exit $rc
