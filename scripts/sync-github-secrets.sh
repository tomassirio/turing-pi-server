#!/usr/bin/env bash
# Pushes the CI secrets in config/github/<app>.yaml (sops, one file per app) to GitHub: the repo's repository secrets
# and its environments' secrets. Empty values are skipped, so a secret not filled in yet keeps whatever GitHub has.
#   scripts/sync-github-secrets.sh                 # every app
#   scripts/sync-github-secrets.sh PPPPv2          # config/github/PPPPv2.yaml only
#   DRY_RUN=1 scripts/sync-github-secrets.sh       # list what would be set, values never shown
set -euo pipefail
cd "$(dirname "$0")/.."

for file in config/github/${1:-*}.yaml; do
  # One line per secret: repo, environment ("-" = repository secret), name, base64 value (keeps newlines).
  sops -d --output-type json "$file" |
    jq -r '.repo as $repo
      | ((.repository.data // {}) | to_entries[] | [$repo, "-", .key, (.value | @base64)]),
        ((.environments // {}) | to_entries[] | .key as $env
          | .value.data | to_entries[] | [$repo, $env, .key, (.value | @base64)])
      | @tsv' |
    while IFS=$'\t' read -r repo env key value; do
      [ "$env" = "-" ] && env=""
      where="$repo ${env:+($env) }$key"
      if [ -z "$value" ]; then echo "skip  $where: empty"; continue; fi
      if [ -n "${DRY_RUN:-}" ]; then echo "would $where"; continue; fi
      printf '%s' "$value" | base64 -d | gh secret set "$key" -R "$repo" ${env:+--env "$env"}
      echo "set   $where"
    done
done
