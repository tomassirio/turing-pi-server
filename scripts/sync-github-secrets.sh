#!/usr/bin/env bash
# Pushes the CI secrets in config/github/<app>.yaml (sops, one file per app) to GitHub: the repo's repository secrets
# and its environments' secrets. A scope's `common` list takes those values from config/github/common.yaml, so a
# shared one (the kubeconfig) is changed once there. Empty values are skipped: GitHub keeps what it has.
#   scripts/sync-github-secrets.sh                 # every app (after editing common.yaml)
#   scripts/sync-github-secrets.sh PPPPv2          # config/github/PPPPv2.yaml only
#   DRY_RUN=1 scripts/sync-github-secrets.sh       # list what would be set, values never shown
set -euo pipefail
cd "$(dirname "$0")/.."
common=$(sops -d --output-type json config/github/common.yaml | jq -c '.data')

for file in config/github/${1:-*}.yaml; do
  [ "$(basename "$file")" = common.yaml ] && continue
  # One line per secret: repo, environment ("-" = repository secret), name, base64 value (keeps newlines).
  sops -d --output-type json "$file" |
    jq -r --argjson common "$common" '
      def secrets: ((.common // []) | map({key: ., value: ($common[.] // "")})) + ((.data // {}) | to_entries);
      .repo as $repo
      | ((if .repository then .repository | secrets[] | [$repo, "-", .key, (.value | @base64)] else empty end),
         ((.environments // {}) | to_entries[] | .key as $env | .value | secrets[] | [$repo, $env, .key, (.value | @base64)]))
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
