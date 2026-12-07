#!/usr/bin/env bash
# ==============================================================================
# Apply terraform/vault-config (KV mount, policies, Kubernetes auth, secrets)
# ==============================================================================
# Port-forwards the in-cluster Vault service, adopts objects that exist in
# Vault but not in Terraform state, then runs terraform init/apply.
# Vault must be initialized and unsealed; ansible/rebuild.yml does that and
# then calls this script.
#
# Usage:
#   ./scripts/apply-vault-config.sh [--keys-file <path>] [--namespace <ns>] [--auto-approve]
#
# Token: VAULT_TOKEN from the environment, otherwise .root_token from the keys
# file written by `vault operator init` (default: .vault-keys.json).
#
# Seed values for baseline secrets are read from TF_VAR_poke_db_password,
# TF_VAR_minio_root_user, TF_VAR_minio_root_password, TF_VAR_github_app_id,
# TF_VAR_github_app_installation_id and TF_VAR_github_app_private_key. They are
# used only when a secret does not exist yet (random or placeholder otherwise).
#
# Environment Variables:
#   VAULT_NAMESPACE   Namespace of the Vault service (default: vault)
#   VAULT_KEYS_FILE   Keys file to read the root token from (default: .vault-keys.json)
#   VAULT_LOCAL_PORT  Local port for the port-forward (default: 18200)
#   TERRAFORM         Terraform binary (default: terraform; needs >= 1.11)
# ==============================================================================

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TF_DIR="${REPO_ROOT}/terraform/vault-config"
VAULT_NAMESPACE="${VAULT_NAMESPACE:-vault}"
VAULT_KEYS_FILE="${VAULT_KEYS_FILE:-.vault-keys.json}"
VAULT_LOCAL_PORT="${VAULT_LOCAL_PORT:-18200}"
AUTO_APPROVE=false
TERRAFORM="${TERRAFORM:-terraform}"
TF_MIN_VERSION="1.11.0"

while [[ $# -gt 0 ]]; do
  case $1 in
    --namespace|-n) VAULT_NAMESPACE="$2"; shift 2 ;;
    --keys-file|-k) VAULT_KEYS_FILE="$2"; shift 2 ;;
    --auto-approve) AUTO_APPROVE=true; shift ;;
    --help|-h)
      echo "Usage: $0 [--keys-file <path>] [--namespace <ns>] [--auto-approve]"
      exit 0
      ;;
    *) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done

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

echo "🔌 Port-forwarding svc/vault (${VAULT_NAMESPACE}) to 127.0.0.1:${VAULT_LOCAL_PORT}..."
kubectl -n "${VAULT_NAMESPACE}" port-forward svc/vault "${VAULT_LOCAL_PORT}:8200" >/dev/null &
PF_PID=$!
trap 'kill "${PF_PID}" 2>/dev/null || true' EXIT

export VAULT_ADDR="http://127.0.0.1:${VAULT_LOCAL_PORT}"
for attempt in {1..30}; do
  # sys/health returns non-2xx when sealed or standby; any HTTP answer means the tunnel is up.
  if curl -s -o /dev/null "${VAULT_ADDR}/v1/sys/health"; then
    break
  fi
  if ! kill -0 "${PF_PID}" 2>/dev/null; then
    echo "❌ Error: kubectl port-forward exited. Is svc/vault in namespace ${VAULT_NAMESPACE}?" >&2
    exit 1
  fi
  if [[ "${attempt}" == 30 ]]; then
    echo "❌ Error: Vault did not answer on ${VAULT_ADDR}." >&2
    exit 1
  fi
  sleep 1
done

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

"${TERRAFORM}" -chdir="${TF_DIR}" init -input=false

# Adopt objects created before Terraform owned them (by the retired
# init-vault.sh): creating them again fails ("path is already in use") or, for
# secrets, would overwrite live values. Imported secrets keep their values: the
# module never rewrites a secret it did not create.
#   <terraform address> | <Vault API path to probe> | <jq test on the body> | <import id>
IMPORTS=(
  'module.vault.vault_auth_backend.kubernetes|sys/auth|.data["kubernetes/"]|kubernetes'
  'module.vault.vault_mount.kv|sys/mounts|.data["secret/"]|secret'
  'module.vault.vault_kv_secret_v2.poke_db_api|secret/data/poke-db/api|.data.data|secret/data/poke-db/api'
  'module.vault.vault_kv_secret_v2.poke_db_postgres|secret/data/poke-db/postgres|.data.data|secret/data/poke-db/postgres'
  'module.vault.vault_kv_secret_v2.minio|secret/data/minio|.data.data|secret/data/minio'
  'module.vault.vault_kv_secret_v2.argocd_notifications|secret/data/argocd/notifications|.data.data|secret/data/argocd/notifications'
)
STATE="$("${TERRAFORM}" -chdir="${TF_DIR}" state list 2>/dev/null || true)"
for entry in "${IMPORTS[@]}"; do
  IFS='|' read -r address probe test id <<< "${entry}"
  if grep -qxF "${address}" <<< "${STATE}"; then
    continue
  fi
  if vault_get "${probe}" 2>/dev/null | jq -e "${test}" >/dev/null 2>&1; then
    echo "📥 ${id} already exists in Vault; importing it as ${address}..."
    "${TERRAFORM}" -chdir="${TF_DIR}" import -input=false "${address}" "${id}"
  fi
done

APPLY_ARGS=(-input=false)
if [[ "${AUTO_APPROVE}" == "true" ]]; then
  APPLY_ARGS+=(-auto-approve)
fi
"${TERRAFORM}" -chdir="${TF_DIR}" apply "${APPLY_ARGS[@]}"
