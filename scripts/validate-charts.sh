#!/usr/bin/env bash
# Builds dependencies, lints, and renders every Helm chart in the repo with each
# of its values-<env>.yaml files. Used locally and by .github/workflows/validate.yml.
# Usage: scripts/validate-charts.sh [output-dir]   (rendered manifests are written there if given)
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
out="${1:-}"
[ -n "$out" ] && mkdir -p "$out"
status=0

# `helm dependency build` only resolves repositories registered with `helm repo add`.
# Register every remote dependency repository referenced by any chart, using an
# isolated repo list so local runs don't modify the user's Helm configuration.
# file:// (charts/common) and oci:// dependencies need no registration.
HELM_REPOSITORY_CONFIG="$(mktemp -d)/repositories.yaml"
export HELM_REPOSITORY_CONFIG
find "$root" -name Chart.yaml -not -path '*/.git/*' -exec grep -hE '^[[:space:]]*repository:[[:space:]]*["'\'']?https?://' {} + \
  | sed -E 's/^[[:space:]]*repository:[[:space:]]*//; s/["'\'']//g' | sort -u \
  | while read -r url; do
      repo_name="$(echo "$url" | sed -E 's#^https?://##; s#[^A-Za-z0-9]+#-#g; s#-+$##')"
      echo "==> helm repo add $repo_name $url"
      helm repo add "$repo_name" "$url" --force-update >/dev/null
    done

while IFS= read -r chart_file; do
  dir="$(dirname "$chart_file")"
  rel="${dir#"$root"/}"
  if grep -q '^type: library' "$chart_file"; then
    echo "==> $rel (library, lint only)"
    helm lint "$dir" >/dev/null || status=1
    continue
  fi
  name="$(basename "$dir")"
  echo "==> $rel"
  if ! helm dependency build "$dir" >/dev/null; then
    echo "dependency build failed: $rel" >&2; status=1; continue
  fi

  envs=("")
  for f in "$dir"/values-*.yaml; do [ -e "$f" ] && envs+=("$(basename "$f")"); done

  for env_file in "${envs[@]}"; do
    args=()
    label="default"
    if [ -n "$env_file" ]; then
      args=(-f "$dir/$env_file"); label="${env_file#values-}"; label="${label%.yaml}"
    fi
    if ! helm lint "$dir" ${args[@]+"${args[@]}"} >/dev/null; then
      echo "lint failed: $rel ($label)" >&2; status=1; continue
    fi
    if [ -n "$out" ]; then
      helm template "$name" "$dir" -n "$name" ${args[@]+"${args[@]}"} > "$out/${rel//\//_}-$label.yaml" || status=1
    else
      helm template "$name" "$dir" -n "$name" ${args[@]+"${args[@]}"} >/dev/null || status=1
    fi
  done
done < <(find "$root" -name Chart.yaml -not -path '*/.git/*' | sort)

exit $status
