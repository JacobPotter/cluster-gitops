#!/usr/bin/env bash
# ==============================================================================
# Apply terraform/vault-config (Vault ACL policies and Kubernetes auth)
# ==============================================================================
# Port-forwards the in-cluster Vault service, then runs terraform init/apply.
# Run after scripts/init-vault.sh has initialized Vault; ansible/rebuild.yml
# calls this script.
#
# Usage:
#   ./scripts/apply-vault-config.sh [--keys-file <path>] [--namespace <ns>] [--auto-approve]
#
# Token: VAULT_TOKEN from the environment, otherwise .root_token from the keys
# file written by init-vault.sh (default: .vault-keys.json).
#
# Environment Variables:
#   VAULT_NAMESPACE   Namespace of the Vault service (default: vault)
#   VAULT_KEYS_FILE   Keys file to read the root token from (default: .vault-keys.json)
#   VAULT_LOCAL_PORT  Local port for the port-forward (default: 18200)
# ==============================================================================

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TF_DIR="${REPO_ROOT}/terraform/vault-config"
VAULT_NAMESPACE="${VAULT_NAMESPACE:-vault}"
VAULT_KEYS_FILE="${VAULT_KEYS_FILE:-.vault-keys.json}"
VAULT_LOCAL_PORT="${VAULT_LOCAL_PORT:-18200}"
AUTO_APPROVE=false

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

for cmd in kubectl terraform jq curl; do
  if ! command -v "${cmd}" &>/dev/null; then
    echo "❌ Error: '${cmd}' is required but not installed." >&2
    exit 1
  fi
done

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
  echo "❌ Error: Vault is not initialized, unsealed and active. Run scripts/init-vault.sh first." >&2
  exit 1
fi

# Header comes from stdin so the token never appears in process arguments.
if ! printf 'X-Vault-Token: %s\n' "${VAULT_TOKEN}" | curl -sf -o /dev/null -H @- "${VAULT_ADDR}/v1/auth/token/lookup-self"; then
  echo "❌ Error: Vault rejected the token from the ${TOKEN_SOURCE}." >&2
  echo "   Tokens from before a rebuild are invalid. Unset VAULT_TOKEN to use ${VAULT_KEYS_FILE}, or export the current root token." >&2
  exit 1
fi

terraform -chdir="${TF_DIR}" init -input=false

# Adopt an auth mount created before Terraform owned it (by the old
# init-vault.sh): creating it again fails with "path is already in use".
AUTH_RESOURCE="module.vault.vault_auth_backend.kubernetes"
if ! terraform -chdir="${TF_DIR}" state list 2>/dev/null | grep -qx "${AUTH_RESOURCE}"; then
  if printf 'X-Vault-Token: %s\n' "${VAULT_TOKEN}" | curl -sf -H @- "${VAULT_ADDR}/v1/sys/auth" \
      | jq -e '.data["kubernetes/"]' >/dev/null; then
    echo "📥 auth/kubernetes already exists in Vault; importing it into Terraform state..."
    terraform -chdir="${TF_DIR}" import -input=false "${AUTH_RESOURCE}" kubernetes
  fi
fi

APPLY_ARGS=(-input=false)
if [[ "${AUTO_APPROVE}" == "true" ]]; then
  APPLY_ARGS+=(-auto-approve)
fi
terraform -chdir="${TF_DIR}" apply "${APPLY_ARGS[@]}"
