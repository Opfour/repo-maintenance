# repo-maintenance

Fast-forward sync of all forked repos with their upstream sources.

## How it works

`sync-forks.sh` runs on the laptop from cron (Sundays 08:00 local) and calls
`POST /repos/{owner}/{repo}/merge-upstream` for every fork, one at a time.
It is fast-forward only, so a fork carrying local commits is never rewritten:
it returns 409 and is reported as a conflict for a manual merge.

- Script: `~/repo-maintenance/sync-forks.sh`, deployed at `~/.local/bin/sync-forks.sh`
- Skip list: `~/.config/fork-sync/skip.txt`
- Log: `~/.hermes/logs/fork-sync.log` (rotated at 5 MB), cron output in `fork-sync.cron.log`
- Exit code: 0 clean, 1 conflicts or hard failures, 2 fatal

## Why not GitHub Actions

This started as `sync-forks.yml` running Sundays 06:00 UTC. It worked, but GitHub
auto-disables scheduled workflows in a public repo after 60 days without repository
activity ("disabled_inactivity"). It was disabled on 2026-10-04 and silently stopped
syncing for ten weeks. The laptop cron has no such expiry, and failures are visible
in a log file instead of a run page nobody opens.

## Usage

```sh
sync-forks.sh              # full run
sync-forks.sh --dry-run    # list what would be synced
sync-forks.sh --only a,b   # specific repos
sync-forks.sh --limit 20   # first N repos
```
