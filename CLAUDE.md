# Repo Maintenance

Fast-forward sync of every Opfour fork with its upstream, run from laptop cron.

## How It Works

- `sync-forks.sh` lists all forks and calls `POST /repos/{owner}/{repo}/merge-upstream`
  for each fork's default branch
- Fast-forward only: a fork carrying local commits returns 409 and is reported,
  never rewritten
- Cron: Sundays 08:00 local, `~/.local/bin/sync-forks.sh --quiet`
- Deployed copy: `~/.local/bin/sync-forks.sh` (this repo is the source)
- Skip list: `~/.config/fork-sync/skip.txt`
- Logs: `~/.hermes/logs/fork-sync.log`, cron output `~/.hermes/logs/fork-sync.cron.log`
- Exit code: 0 clean, 1 conflicts or hard failures, 2 fatal

## Why Not GitHub Actions

The previous `sync-forks.yml` ran Sundays 06:00 UTC, but GitHub auto-disables
scheduled workflows in public repos after 60 days without repository activity
(`disabled_inactivity`). It died on 2026-10-04 and ten weeks of syncs were missed.

## Conventions

- Never add `--force` or a hard reset anywhere in the script.
- Keep the exit code meaningful so cron failures are visible.
- Usage: `sync-forks.sh [--dry-run] [--only a,b] [--limit N] [--quiet]`
