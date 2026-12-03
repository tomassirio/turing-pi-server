#!/usr/bin/env bash
# Pushes the CI secrets in config/github/secrets.yaml (sops) to GitHub: each repo's repository secrets and its
# environments' secrets. Empty values are skipped, so a secret not filled in yet keeps whatever GitHub has.
#   scripts/sync-github-secrets.sh                 # every repo
#   scripts/sync-github-secrets.sh PPPPv2          # repos whose name contains PPPPv2
#   DRY_RUN=1 scripts/sync-github-secrets.sh       # list what would be set, values never shown
set -euo pipefail
cd "$(dirname "$0")/.."
filter="${1:-}"

# One line per secret: repo, environment ("" = repository secret), name, base64 value (keeps newlines).
sops -d --output-type json config/github/secrets.yaml |
  jq -r '.github | to_entries[] | .key as $repo
    | ((.value.repository.data // {}) | to_entries[] | [$repo, "-", .key, (.value | @base64)]),
      ((.value.environments // {}) | to_entries[] | .key as $env
        | .value.data | to_entries[] | [$repo, $env, .key, (.value | @base64)])
    | @tsv' |
  while IFS=$'\t' read -r repo env key value; do
    [[ -z "$filter" || "$repo" == *"$filter"* ]] || continue
    [ "$env" = "-" ] && env=""
    where="$repo ${env:+($env) }$key"
    if [ -z "$value" ]; then echo "skip  $where: empty"; continue; fi
    if [ -n "${DRY_RUN:-}" ]; then echo "would $where"; continue; fi
    printf '%s' "$value" | base64 -d | gh secret set "$key" -R "$repo" ${env:+--env "$env"}
    echo "set   $where"
  done
