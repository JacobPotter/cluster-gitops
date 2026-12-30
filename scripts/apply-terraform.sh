#!/usr/bin/env bash
# ==============================================================================
# Apply the in-cluster Terraform stacks
# ==============================================================================
#   vault-config  KV mount, policies, Kubernetes auth, baseline secrets
#   minio-config  MinIO buckets, lifecycle rules, service users and policies,
#                 and the users' credentials in Vault (needs vault-config and a
#                 running MinIO)
#
# Port-forwards the in-cluster services each stack needs, adopts Vault objects
# that exist but are missing from vault-config's state, then runs terraform
# init/apply. Vault must be initialized and unsealed; ansible/rebuild.yml does
# that and then calls this script.
#
# Usage:
#   ./scripts/apply-terraform.sh [--keys-file <path>] [--auto-approve] [stack ...]
#   Stacks default to: vault-config minio-config (applied in that order).
#
# State lives in S3 (docs/terraform-state.md): terraform init needs a valid
# dns-paid AWS profile session (aws login --profile dns-paid).
#
# Token: VAULT_TOKEN from the environment, otherwise .root_token from the keys
# file written by `vault operator init` (default: .vault-keys.json).
#
# After vault-config, the userpass user "admin" (admin-policy) is created with
# VAULT_ADMIN_PASSWORD if it does not exist. An existing user is never changed.
#
# Seed values for baseline secrets are read from TF_VAR_poke_db_password,
# TF_VAR_minio_root_user, TF_VAR_minio_root_password, TF_VAR_github_app_id,
# TF_VAR_github_app_installation_id, TF_VAR_github_app_private_key,
# TF_VAR_cert_manager_route53_access_key_id,
# TF_VAR_cert_manager_route53_secret_access_key,
# TF_VAR_ddns_route53_access_key_id, TF_VAR_ddns_route53_secret_access_key
# and TF_VAR_tailscale_auth_key
# (the Route53 keys come from `aws iam create-access-key` for the IAM users in
# terraform/dns; see docs/route53-cutover.md). They are used only when a secret
# does not exist yet (random or placeholder otherwise).
#
# Environment Variables:
#   VAULT_ADMIN_PASSWORD  Password for the "admin" user when it is created
#   VAULT_NAMESPACE   Namespace of the Vault service (default: vault)
#   VAULT_KEYS_FILE   Keys file to read the root token from (default: .vault-keys.json)
#   VAULT_LOCAL_PORT  Local port for the Vault port-forward (default: 18200)
#   MINIO_NAMESPACE   Namespace of the MinIO service (default: minio)
#   MINIO_LOCAL_PORT  Local port for the MinIO port-forward (default: 19000)
#   TERRAFORM         Terraform binary (default: terraform; needs >= 1.11)
# ==============================================================================

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VAULT_NAMESPACE="${VAULT_NAMESPACE:-vault}"
MINIO_NAMESPACE="${MINIO_NAMESPACE:-minio}"
MINIO_LOCAL_PORT="${MINIO_LOCAL_PORT:-19000}"
VAULT_KEYS_FILE="${VAULT_KEYS_FILE:-.vault-keys.json}"
VAULT_LOCAL_PORT="${VAULT_LOCAL_PORT:-18200}"
AUTO_APPROVE=false
TERRAFORM="${TERRAFORM:-terraform}"
TF_MIN_VERSION="1.11.0"
STACKS=()

while [[ $# -gt 0 ]]; do
  case $1 in
    --namespace|-n) VAULT_NAMESPACE="$2"; shift 2 ;;
    --keys-file|-k) VAULT_KEYS_FILE="$2"; shift 2 ;;
    --auto-approve) AUTO_APPROVE=true; shift ;;
    --help|-h)
      echo "Usage: $0 [--keys-file <path>] [--namespace <vault-ns>] [--auto-approve] [vault-config] [minio-config]"
      exit 0
      ;;
    vault-config|minio-config) STACKS+=("$1"); shift ;;
    *) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done
if [[ ${#STACKS[@]} -eq 0 ]]; then
  STACKS=(vault-config minio-config)
fi

for cmd in kubectl "${TERRAFORM}" jq curl; do
  if ! command -v "${cmd}" &>/dev/null; then
    echo "❌ Error: '${cmd}' is required but not installed." >&2
    exit 1
  fi
done

TF_VERSION="$("${TERRAFORM}" version -json | jq -r .terraform_version)"
if [[ "$(printf '%s\n%s\n' "${TF_MIN_VERSION}" "${TF_VERSION}" | sort -V | head -1)" != "${TF_MIN_VERSION}" ]]; then
  echo "❌ Error: Terraform ${TF_VERSION} is too old; ${TF_MIN_VERSION}+ is required (ephemeral values, write-only attributes)." >&2
  echo "   Install it with: brew install hashicorp/tap/terraform" >&2
  exit 1
fi

TOKEN_SOURCE="VAULT_TOKEN environment variable"
if [[ -z "${VAULT_TOKEN:-}" ]]; then
  if [[ -f "${VAULT_KEYS_FILE}" ]]; then
    VAULT_TOKEN="$(jq -r '.root_token // empty' "${VAULT_KEYS_FILE}")"
    TOKEN_SOURCE="root_token in ${VAULT_KEYS_FILE}"
  fi
  if [[ -z "${VAULT_TOKEN:-}" ]]; then
    echo "❌ Error: no Vault token. Set VAULT_TOKEN or pass --keys-file with a root_token." >&2
    exit 1
  fi
fi
export VAULT_TOKEN

if ! KUBE_ERR="$(kubectl get --raw /version 2>&1 >/dev/null)"; then
  echo "❌ Error: cannot reach the Kubernetes API (context: $(kubectl config current-context 2>/dev/null || echo none))." >&2
  echo "   ${KUBE_ERR}" >&2
  echo "   After a rebuild, use the fetched kubeconfig: export KUBECONFIG=~/.kube/cluster-gitops.yaml" >&2
  exit 1
fi

PF_PIDS=()
trap 'for pid in "${PF_PIDS[@]}"; do kill "${pid}" 2>/dev/null || true; done' EXIT

# port_forward <namespace> <service> <local-port> <remote-port> <url to probe>
# Any HTTP answer from the probe URL means the tunnel is up.
port_forward() {
  local ns="$1" svc="$2" lport="$3" rport="$4" probe="$5" pid attempt
  echo "🔌 Port-forwarding svc/${svc} (${ns}) to 127.0.0.1:${lport}..."
  kubectl -n "${ns}" port-forward "svc/${svc}" "${lport}:${rport}" >/dev/null &
  pid=$!
  PF_PIDS+=("${pid}")
  for attempt in {1..30}; do
    if curl -s -o /dev/null "${probe}"; then
      return 0
    fi
    if ! kill -0 "${pid}" 2>/dev/null; then
      echo "❌ Error: kubectl port-forward exited. Is svc/${svc} in namespace ${ns}, and is local port ${lport} free?" >&2
      exit 1
    fi
    sleep 1
  done
  echo "❌ Error: svc/${svc} did not answer on 127.0.0.1:${lport}." >&2
  exit 1
}

export VAULT_ADDR="http://127.0.0.1:${VAULT_LOCAL_PORT}"
port_forward "${VAULT_NAMESPACE}" vault "${VAULT_LOCAL_PORT}" 8200 "${VAULT_ADDR}/v1/sys/health"

if ! curl -sf -o /dev/null "${VAULT_ADDR}/v1/sys/health"; then
  echo "❌ Error: Vault is not initialized, unsealed and active (ansible/rebuild.yml initializes it)." >&2
  exit 1
fi

# Header comes from stdin so the token never appears in process arguments.
if ! printf 'X-Vault-Token: %s\n' "${VAULT_TOKEN}" | curl -sf -o /dev/null -H @- "${VAULT_ADDR}/v1/auth/token/lookup-self"; then
  echo "❌ Error: Vault rejected the token from the ${TOKEN_SOURCE}." >&2
  echo "   Tokens from before a rebuild are invalid. Unset VAULT_TOKEN to use ${VAULT_KEYS_FILE}, or export the current root token." >&2
  exit 1
fi

vault_get() { # GET /v1/<path> with the token header from stdin; prints the body
  printf 'X-Vault-Token: %s\n' "${VAULT_TOKEN}" | curl -sf -H @- "${VAULT_ADDR}/v1/$1"
}

# Adopt objects created before Terraform owned them (by the retired
# init-vault.sh): creating them again fails ("path is already in use") or, for
# secrets, would overwrite live values. Imported secrets keep their values: the
# module never rewrites a secret it did not create.
#   <terraform address> | <Vault API path to probe> | <jq test on the body> | <import id>
VAULT_CONFIG_IMPORTS=(
  'module.vault.vault_auth_backend.kubernetes|sys/auth|.data["kubernetes/"]|kubernetes'
  'module.vault.vault_auth_backend.userpass|sys/auth|.data["userpass/"]|userpass'
  'module.vault.vault_mount.kv|sys/mounts|.data["secret/"]|secret'
  'module.vault.vault_kv_secret_v2.poke_db_api|secret/data/poke-db/api|.data.data|secret/data/poke-db/api'
  'module.vault.vault_kv_secret_v2.poke_db_postgres|secret/data/poke-db/postgres|.data.data|secret/data/poke-db/postgres'
  'module.vault.vault_kv_secret_v2.minio|secret/data/minio|.data.data|secret/data/minio'
  'module.vault.vault_kv_secret_v2.argocd_notifications|secret/data/argocd/notifications|.data.data|secret/data/argocd/notifications'
  'module.vault.vault_kv_secret_v2.cert_manager_route53|secret/data/cert-manager/route53|.data.data|secret/data/cert-manager/route53'
  'module.vault.vault_kv_secret_v2.wwsd_site_ghcr|secret/data/wwsd-site/ghcr|.data.data|secret/data/wwsd-site/ghcr'
  'module.vault.vault_kv_secret_v2.wwsd_site_smtp|secret/data/wwsd-site/smtp|.data.data|secret/data/wwsd-site/smtp'
  'module.vault.vault_kv_secret_v2.herbal_natural_ghcr|secret/data/herbal-natural/ghcr|.data.data|secret/data/herbal-natural/ghcr'
  'module.vault.vault_kv_secret_v2.herbal_natural_wix|secret/data/herbal-natural/wix|.data.data|secret/data/herbal-natural/wix'
  'module.vault.vault_kv_secret_v2.herbal_natural_medusa|secret/data/herbal-natural/medusa|.data.data|secret/data/herbal-natural/medusa'
  'module.vault.vault_kv_secret_v2.herbal_natural_postgres|secret/data/herbal-natural/postgres|.data.data|secret/data/herbal-natural/postgres'
  'module.vault.vault_kv_secret_v2.herbal_natural_stripe|secret/data/herbal-natural/stripe|.data.data|secret/data/herbal-natural/stripe'
  'module.vault.vault_kv_secret_v2.herbal_natural_smtp|secret/data/herbal-natural/smtp|.data.data|secret/data/herbal-natural/smtp'
  'module.vault.vault_kv_secret_v2.herbal_natural_preview_medusa|secret/data/herbal-natural-preview/medusa|.data.data|secret/data/herbal-natural-preview/medusa'
  'module.vault.vault_kv_secret_v2.herbal_natural_preview_postgres|secret/data/herbal-natural-preview/postgres|.data.data|secret/data/herbal-natural-preview/postgres'
  'module.vault.vault_kv_secret_v2.herbal_natural_preview_admin|secret/data/herbal-natural-preview/admin|.data.data|secret/data/herbal-natural-preview/admin'
  'module.vault.vault_kv_secret_v2.herbal_natural_preview_stripe|secret/data/herbal-natural-preview/stripe|.data.data|secret/data/herbal-natural-preview/stripe'
  'module.vault.vault_kv_secret_v2.crossplane_opentofu_state|secret/data/crossplane/opentofu-state|.data.data|secret/data/crossplane/opentofu-state'
  'module.vault.vault_kv_secret_v2.ddns|secret/data/dns/ddns|.data.data|secret/data/dns/ddns'
  'module.vault.vault_kv_secret_v2.tailscale_subnet_router|secret/data/tailscale/subnet-router|.data.data|secret/data/tailscale/subnet-router'
)

import_existing() { # <tf dir> <entries...>
  local dir="$1" entry address probe test id state
  shift
  state="$("${TERRAFORM}" -chdir="${dir}" state list 2>/dev/null || true)"
  for entry in "$@"; do
    IFS='|' read -r address probe test id <<< "${entry}"
    if grep -qxF "${address}" <<< "${state}"; then
      continue
    fi
    if vault_get "${probe}" 2>/dev/null | jq -e "${test}" >/dev/null 2>&1; then
      echo "📥 ${id} already exists in Vault; importing it as ${address}..."
      "${TERRAFORM}" -chdir="${dir}" import -input=false "${address}" "${id}"
    fi
  done
}

ensure_admin_user() { # creates userpass/users/admin if missing; never updates it
  local url="${VAULT_ADDR}/v1/auth/userpass/users/admin" status create_status
  # "|| true": a failed connection still prints 000, so the case below reports it.
  status="$(printf 'X-Vault-Token: %s\n' "${VAULT_TOKEN}" | curl -s -o /dev/null -w '%{http_code}' -H @- "${url}" || true)"
  case "${status}" in
    200) echo "👤 Vault user 'admin' already exists; leaving it unchanged." ;;
    404)
      if [[ -z "${VAULT_ADMIN_PASSWORD:-}" ]]; then
        echo "⚠️  Vault user 'admin' was not created: VAULT_ADMIN_PASSWORD is not set (README: Vault admin user)."
        return 0
      fi
      # jq reads the password from the environment and the header comes from a
      # file descriptor, so neither secret appears in process arguments.
      create_status="$(jq -n '{password: env.VAULT_ADMIN_PASSWORD, token_policies: "admin-policy", token_ttl: "1h", token_max_ttl: "8h"}' |
        curl -s -o /dev/null -w '%{http_code}' -H @<(printf 'X-Vault-Token: %s\n' "${VAULT_TOKEN}") --data-binary @- "${url}" || true)"
      if [[ "${create_status}" != 2?? ]]; then
        echo "❌ Error: could not create the Vault user 'admin' (HTTP ${create_status})." >&2
        return 1
      fi
      echo "👤 Created Vault user 'admin'."
      ;;
    *)
      echo "❌ Error: could not check for the Vault user 'admin' (HTTP ${status})." >&2
      return 1
      ;;
  esac
}

APPLY_ARGS=(-input=false)
if [[ "${AUTO_APPROVE}" == "true" ]]; then
  APPLY_ARGS+=(-auto-approve)
fi

for stack in "${STACKS[@]}"; do
  TF_DIR="${REPO_ROOT}/terraform/${stack}"
  echo ""
  echo "=== terraform/${stack} ==="
  "${TERRAFORM}" -chdir="${TF_DIR}" init -input=false

  case "${stack}" in
    vault-config)
      import_existing "${TF_DIR}" "${VAULT_CONFIG_IMPORTS[@]}"
      ;;
    minio-config)
      port_forward "${MINIO_NAMESPACE}" minio "${MINIO_LOCAL_PORT}" 9000 \
        "http://127.0.0.1:${MINIO_LOCAL_PORT}/minio/health/ready"
      if ! curl -sf -o /dev/null "http://127.0.0.1:${MINIO_LOCAL_PORT}/minio/health/ready"; then
        echo "❌ Error: MinIO is not ready (check: kubectl -n ${MINIO_NAMESPACE} get pods)." >&2
        exit 1
      fi
      export TF_VAR_minio_server="127.0.0.1:${MINIO_LOCAL_PORT}"
      ;;
  esac

  "${TERRAFORM}" -chdir="${TF_DIR}" apply "${APPLY_ARGS[@]}"
  if [[ "${stack}" == "vault-config" ]]; then
    ensure_admin_user
  fi
done
