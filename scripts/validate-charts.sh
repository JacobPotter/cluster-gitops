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

# True when every dependency is remote (no file://) and its archive is already
# in charts/ at the locked version. `helm dependency build` re-downloads those
# anyway, and Docker Hub (oci://docker.io) rate-limits anonymous pulls, so CI
# restores the archives from its cache and skips the download. Charts with a
# file:// dependency (charts/common) are always rebuilt, as its archive can be
# stale without a version bump.
remote_deps_present() {
  helm dependency list "$1" 2>/dev/null | awk '
    NR == 1 || NF == 0 { next }
    { n++; if ($3 ~ /^file:\/\// || $NF != "ok") bad = 1 }
    END { exit !(n > 0 && !bad) }
  '
}

# Retries with backoff: registry rate limits (HTTP 429) are usually short bursts.
dependency_build() {
  local attempt
  for attempt in 1 2 3; do
    helm dependency build "$1" >/dev/null && return 0
    [ "$attempt" -lt 3 ] && { echo "dependency build attempt $attempt failed, retrying in $((attempt * 20))s" >&2; sleep $((attempt * 20)); }
  done
  return 1
}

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
  if remote_deps_present "$dir"; then
    echo "    dependencies already present, not downloaded"
  elif ! dependency_build "$dir"; then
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

route_has_host() {
  local render="$1" route_name="$2" host_pattern="$3"
  awk -v route_name="$route_name" -v host_pattern="$host_pattern" '
    BEGIN { RS = "---" }
    /kind: HTTPRoute/ && $0 ~ "name: " route_name "([[:space:]]|$)" {
      if (host_pattern == "" || $0 ~ host_pattern) found = 1
    }
    END { exit !found }
  ' "$render"
}

check_tls_cutover_pairing() {
  local tmp_dir gateway_render preview_render portfolio_render
  local certificate_enabled preview_cutover portfolio_cutover
  tmp_dir="$(mktemp -d)"
  gateway_render="$tmp_dir/gateway.yaml"
  preview_render="$tmp_dir/poke-db-preview.yaml"
  portfolio_render="$tmp_dir/portfolio.yaml"

  if ! helm template gateway "$root/platform/gateway" > "$gateway_render"; then
    echo "TLS cutover pairing check: could not render platform/gateway/values.yaml" >&2
    status=1
    rm -rf "$tmp_dir"
    return
  fi
  if ! helm template poke-db-preview "$root/apps/poke-db" \
    -f "$root/apps/poke-db/values-preview.yaml" > "$preview_render"; then
    echo "TLS cutover pairing check: could not render apps/poke-db/values-preview.yaml" >&2
    status=1
    rm -rf "$tmp_dir"
    return
  fi
  # Rendered with the preview values: production can be offline (no public
  # hosts, see platform/maintenance), while previews always use the personal
  # domain (pr-N.jacoblpotter.me).
  if ! helm template portfolio "$root/apps/portfolio" \
    -f "$root/apps/portfolio/values-preview.yaml" > "$portfolio_render"; then
    echo "TLS cutover pairing check: could not render apps/portfolio/values.yaml with values-preview.yaml" >&2
    status=1
    rm -rf "$tmp_dir"
    return
  fi

  if grep -Eq '^kind: Certificate$' "$gateway_render"; then
    certificate_enabled=1
  else
    certificate_enabled=0
  fi

  if ! route_has_host "$preview_render" frontend-lan ""; then
    echo "TLS cutover pairing check: frontend-lan route is missing from apps/poke-db/values-preview.yaml" >&2
    status=1
    rm -rf "$tmp_dir"
    return
  fi
  if route_has_host "$preview_render" frontend-lan 'webwizardssoftware[.]com'; then
    preview_cutover=0
  else
    preview_cutover=1
  fi

  if ! route_has_host "$portfolio_render" web ""; then
    echo "TLS cutover pairing check: public web route is missing from apps/portfolio/values.yaml" >&2
    status=1
    rm -rf "$tmp_dir"
    return
  fi
  if route_has_host "$portfolio_render" web 'jacoblpotter[.]me'; then
    portfolio_cutover=1
  else
    portfolio_cutover=0
  fi

  if [[ "$certificate_enabled" != "$preview_cutover" ]]; then
    echo "TLS cutover mismatch: platform/gateway/values.yaml and apps/poke-db/values-preview.yaml must switch together (remove the public frontend-lan host only when enabling the Certificate)." >&2
    status=1
  fi
  if [[ "$certificate_enabled" != "$portfolio_cutover" ]]; then
    echo "TLS cutover mismatch: platform/gateway/values.yaml and apps/portfolio/values.yaml must switch together (add jacoblpotter.me hosts only when enabling the Certificate)." >&2
    status=1
  fi

  rm -rf "$tmp_dir"
}

check_tls_cutover_pairing

exit $status
