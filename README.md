# repo-maintenance

Automated weekly sync of all forked repos with their upstream sources.

## How it works

A GitHub Action runs every Sunday at 06:00 UTC and uses the GitHub API to merge upstream changes into each fork's default branch. Failures (merge conflicts, missing upstreams) are logged in the Action run output.

## Setup

Requires a Personal Access Token stored as `FORK_SYNC_TOKEN` in this repo's secrets, with `repo` scope.

## Manual trigger

Go to Actions > "Sync Forks with Upstream" > Run workflow.
