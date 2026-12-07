#!/usr/bin/env bash
# ==============================================================================
# HashiCorp Vault Community Edition - Initialization & Provisioning Script
# ==============================================================================
# This script initializes Vault, unseals the instance, enables KV-v2 secrets
# engine, configures Kubernetes ServiceAccount authentication, defines targeted
# ACL policies, binds Kubernetes auth roles, and seeds initial secrets.
# Safe to re-run: existing secrets are never overwritten (set VAULT_RESEED=true
# to force), and an already-initialized Vault is only configured.
#
# Auto-unseal (e.g. AWS KMS) is detected from `vault status`: Vault is then
# initialized with recovery keys instead of unseal keys.
#
# Usage:
#   ./scripts/init-vault.sh [--namespace <vault-namespace>] [--keys-file <path>]
#
# Environment Variables:
#   VAULT_NAMESPACE   Kubernetes namespace where Vault is running (default: vault)
#   VAULT_KEYS_FILE   Path to save/load unseal keys and root token (default: .vault-keys.json)
#   VAULT_ADDR        Vault address (default: http://127.0.0.1:8200 or in-pod exec)
#   VAULT_RESEED      Overwrite existing seeded secrets when "true" (default: false)
#
# Seed values (placeholders are used when unset; never pass real values as CLI args):
#   POKE_DB_PASSWORD                    poke-db/api DB_PASSWORD and poke-db/postgres POSTGRES_PASSWORD
#   MINIO_ROOT_USER, MINIO_ROOT_PASSWORD
#   GITHUB_APP_ID, GITHUB_APP_INSTALLATION_ID, GITHUB_APP_PRIVATE_KEY   (Argo CD notifications)
# ==============================================================================

set -euo pipefail

VAULT_NAMESPACE="${VAULT_NAMESPACE:-vault}"
VAULT_POD="vault-0"
VAULT_KEYS_FILE="${VAULT_KEYS_FILE:-.vault-keys.json}"
USE_KUBECTL=false

while [[ $# -gt 0 ]]; do
  case $1 in
    --namespace|-n)
      VAULT_NAMESPACE="$2"
      shift 2
      ;;
    --keys-file|-k)
      VAULT_KEYS_FILE="$2"
      shift 2
      ;;
    --help|-h)
      echo "Usage: $0 [--namespace <vault-namespace>] [--keys-file <path>]"
      exit 0
      ;;
    *)
      shift
      ;;
  esac
done

echo "================================================================="
echo "  HashiCorp Vault Community Edition - Provisioner & Initializer  "
echo "================================================================="
echo "Vault Namespace : ${VAULT_NAMESPACE}"
echo "Keys File       : ${VAULT_KEYS_FILE}"
echo ""

# Helper to run vault commands either via local vault binary or kubectl exec
vault_cmd() {
  if [[ "${USE_KUBECTL}" == "true" ]]; then
    kubectl exec -n "${VAULT_NAMESPACE}" "${VAULT_POD}" -- env VAULT_TOKEN="${VAULT_TOKEN:-}" vault "$@"
  else
    vault "$@"
  fi
}

# Determine execution strategy
if command -v vault &> /dev/null && [[ -n "${VAULT_ADDR:-}" ]]; then
  echo "🚀 Using local 'vault' CLI targeting ${VAULT_ADDR}..."
  USE_KUBECTL=false
elif command -v kubectl &> /dev/null; then
  echo "🚀 Using 'kubectl exec' against ${VAULT_NAMESPACE}/${VAULT_POD}..."
  USE_KUBECTL=true
  
  if ! kubectl get pod "${VAULT_POD}" -n "${VAULT_NAMESPACE}" &> /dev/null; then
    echo "⚠️  Pod ${VAULT_POD} not found in namespace ${VAULT_NAMESPACE}."
    echo "⏳ Waiting up to 30s for ${VAULT_POD} to appear..."
    for i in {1..30}; do
      if kubectl get pod "${VAULT_POD}" -n "${VAULT_NAMESPACE}" &> /dev/null; then
        break
      fi
      sleep 1
    done
  fi

  if ! kubectl get pod "${VAULT_POD}" -n "${VAULT_NAMESPACE}" &> /dev/null; then
    echo "❌ Error: Pod '${VAULT_POD}' does not exist in namespace '${VAULT_NAMESPACE}'."
    echo ""
    echo "👉 To resolve this, sync the 'vault' Argo CD Application first:"
    echo "   argocd app sync vault"
    exit 1
  fi

  echo "⏳ Waiting for pod ${VAULT_POD} to reach Running state..."
  for i in {1..30}; do
    POD_PHASE=$(kubectl get pod "${VAULT_POD}" -n "${VAULT_NAMESPACE}" -o jsonpath='{.status.phase}' 2>/dev/null || echo "Unknown")
    if [[ "${POD_PHASE}" == "Running" ]]; then
      break
    fi
    sleep 1
  done
  if [[ "${POD_PHASE}" != "Running" ]]; then
    echo "❌ Error: Pod ${VAULT_POD} is in phase '${POD_PHASE}' (expected 'Running')."
    echo "   Check pod events: kubectl describe pod -n ${VAULT_NAMESPACE} ${VAULT_POD}"
    exit 1
  fi
else
  echo "❌ Error: Neither 'vault' nor 'kubectl' CLI is available."
  exit 1
fi

# ------------------------------------------------------------------------------
# 1. Check Initialization Status
# ------------------------------------------------------------------------------
echo "🔍 Checking Vault initialization status..."
INIT_STATUS=""
for attempt in {1..10}; do
  INIT_STATUS=$(vault_cmd status -format=json 2>/dev/null || true)
  if [[ -n "${INIT_STATUS}" ]] && echo "${INIT_STATUS}" | jq -e '.initialized != null' &>/dev/null; then
    break
  fi
  echo "⏳ Vault is starting up or unreachable. Waiting for service (attempt ${attempt}/10)..."
  sleep 3
done

if [[ -z "${INIT_STATUS}" ]] || ! echo "${INIT_STATUS}" | jq -e '.initialized != null' &>/dev/null; then
  echo "❌ Error: Could not retrieve valid initialization status from Vault."
  echo "   Inspect container logs: kubectl logs -n ${VAULT_NAMESPACE} ${VAULT_POD}"
  exit 1
fi

IS_INITIALIZED=$(echo "${INIT_STATUS}" | jq -r '.initialized')
IS_SEALED=$(echo "${INIT_STATUS}" | jq -r '.sealed')
SEAL_TYPE=$(echo "${INIT_STATUS}" | jq -r '.type // "shamir"')
echo "ℹ️  Seal type: ${SEAL_TYPE}"

UNSEAL_KEY=""
ROOT_TOKEN=""

if [[ "${IS_INITIALIZED}" == "false" ]]; then
  if [[ "${SEAL_TYPE}" == "shamir" ]]; then
    echo "📦 Initializing Vault instance (1 unseal key share, threshold 1)..."
    INIT_OUTPUT=$(vault_cmd operator init -key-shares=1 -key-threshold=1 -format=json)
  else
    # Auto-unseal: -key-shares is rejected; Vault issues recovery keys instead.
    echo "📦 Initializing Vault instance with ${SEAL_TYPE} auto-unseal (1 recovery key share, threshold 1)..."
    INIT_OUTPUT=$(vault_cmd operator init -recovery-shares=1 -recovery-threshold=1 -format=json)
  fi
  echo "${INIT_OUTPUT}" > "${VAULT_KEYS_FILE}"
  chmod 600 "${VAULT_KEYS_FILE}" 2>/dev/null || true
  
  UNSEAL_KEY=$(echo "${INIT_OUTPUT}" | jq -r '.unseal_keys_b64[0]')
  ROOT_TOKEN=$(echo "${INIT_OUTPUT}" | jq -r '.root_token')
  
  echo "✅ Vault initialized successfully!"
  echo "🔑 Root token and keys saved to: ${VAULT_KEYS_FILE} (move them to a password manager)"
  if [[ "${SEAL_TYPE}" != "shamir" ]]; then
    echo "⏳ Waiting for ${SEAL_TYPE} auto-unseal..."
    for attempt in {1..20}; do
      if vault_cmd status -format=json 2>/dev/null | jq -e '.sealed == false' &>/dev/null; then
        IS_SEALED=false; break
      fi
      sleep 3
    done
  else
    IS_SEALED=true
  fi
else
  echo "ℹ️  Vault is already initialized."
  if [[ -f "${VAULT_KEYS_FILE}" ]]; then
    UNSEAL_KEY=$(jq -r '.unseal_keys_b64[0] // .unseal_keys_hex[0]' "${VAULT_KEYS_FILE}")
    ROOT_TOKEN=$(jq -r '.root_token' "${VAULT_KEYS_FILE}")
  elif [[ -n "${VAULT_UNSEAL_KEY:-}" && -n "${VAULT_TOKEN:-}" ]]; then
    UNSEAL_KEY="${VAULT_UNSEAL_KEY}"
    ROOT_TOKEN="${VAULT_TOKEN}"
  fi
fi

# ------------------------------------------------------------------------------
# 2. Unseal Vault
# ------------------------------------------------------------------------------
if [[ "${IS_SEALED}" == "true" ]]; then
  if [[ -n "${UNSEAL_KEY}" && "${UNSEAL_KEY}" != "null" ]]; then
    echo "🔓 Unsealing Vault instance..."
    vault_cmd operator unseal "${UNSEAL_KEY}" > /dev/null
    echo "✅ Vault unsealed successfully!"
  else
    echo "⚠️  Vault is sealed but no unseal key was found in ${VAULT_KEYS_FILE} or environment."
    echo "   Please unseal Vault manually with: vault operator unseal"
  fi
else
  echo "ℹ️  Vault is already unsealed."
fi

# Set VAULT_TOKEN for subsequent commands
if [[ -n "${ROOT_TOKEN}" && "${ROOT_TOKEN}" != "null" ]]; then
  export VAULT_TOKEN="${ROOT_TOKEN}"
fi

# ------------------------------------------------------------------------------
# 3. Enable KV-v2 Secrets Engine
# ------------------------------------------------------------------------------
echo "⚙️  Configuring KV-v2 secrets engine at path 'secret/'..."
SECRETS_LIST=$(vault_cmd secrets list -format=json 2>/dev/null || echo "{}")
if echo "${SECRETS_LIST}" | jq -e '."secret/"' > /dev/null 2>&1; then
  echo "ℹ️  KV secrets engine at 'secret/' is already enabled."
else
  vault_cmd secrets enable -path=secret kv-v2
  echo "✅ Enabled KV-v2 at 'secret/'"
fi

# ------------------------------------------------------------------------------
# 4. Enable & Configure Kubernetes Authentication
# ------------------------------------------------------------------------------
echo "⚙️  Configuring Kubernetes authentication method..."
AUTH_LIST=$(vault_cmd auth list -format=json 2>/dev/null || echo "{}")
if echo "${AUTH_LIST}" | jq -e '."kubernetes/"' > /dev/null 2>&1; then
  echo "ℹ️  Kubernetes auth method is already enabled."
else
  vault_cmd auth enable kubernetes
  echo "✅ Enabled Kubernetes auth method."
fi

echo "⚙️  Writing in-cluster Kubernetes auth engine configuration..."
vault_cmd write auth/kubernetes/config \
  kubernetes_host="https://kubernetes.default.svc:443"

# ------------------------------------------------------------------------------
# 5. Define Targeted Vault ACL Policies
# ------------------------------------------------------------------------------
echo "📜 Writing ACL policy: poke-db-policy..."
if [[ "${USE_KUBECTL}" == "true" ]]; then
  kubectl exec -i -n "${VAULT_NAMESPACE}" "${VAULT_POD}" -- env VAULT_TOKEN="${VAULT_TOKEN:-}" vault policy write poke-db-policy - << 'EOF'
path "secret/data/poke-db/*" {
  capabilities = ["read"]
}
path "secret/metadata/poke-db/*" {
  capabilities = ["read", "list"]
}
EOF
else
  vault policy write poke-db-policy - << 'EOF'
path "secret/data/poke-db/*" {
  capabilities = ["read"]
}
path "secret/metadata/poke-db/*" {
  capabilities = ["read", "list"]
}
EOF
fi

echo "📜 Writing ACL policy: minio-policy..."
if [[ "${USE_KUBECTL}" == "true" ]]; then
  kubectl exec -i -n "${VAULT_NAMESPACE}" "${VAULT_POD}" -- env VAULT_TOKEN="${VAULT_TOKEN:-}" vault policy write minio-policy - << 'EOF'
path "secret/data/minio" {
  capabilities = ["read"]
}
path "secret/metadata/minio" {
  capabilities = ["read", "list"]
}
EOF
else
  vault policy write minio-policy - << 'EOF'
path "secret/data/minio" {
  capabilities = ["read"]
}
path "secret/metadata/minio" {
  capabilities = ["read", "list"]
}
EOF
fi

echo "📜 Writing ACL policy: argocd-policy..."
if [[ "${USE_KUBECTL}" == "true" ]]; then
  kubectl exec -i -n "${VAULT_NAMESPACE}" "${VAULT_POD}" -- env VAULT_TOKEN="${VAULT_TOKEN:-}" vault policy write argocd-policy - << 'EOF'
path "secret/data/argocd/*" {
  capabilities = ["read"]
}
path "secret/metadata/argocd/*" {
  capabilities = ["read", "list"]
}
EOF
else
  vault policy write argocd-policy - << 'EOF'
path "secret/data/argocd/*" {
  capabilities = ["read"]
}
path "secret/metadata/argocd/*" {
  capabilities = ["read", "list"]
}
EOF
fi

# ------------------------------------------------------------------------------
# 6. Bind Kubernetes Auth Roles
# ------------------------------------------------------------------------------
echo "🔗 Binding Kubernetes auth role: poke-db..."
vault_cmd write auth/kubernetes/role/poke-db \
  bound_service_account_names=poke-db-sa \
  bound_service_account_namespaces=poke-db,poke-db-pr-*,default \
  policies=poke-db-policy \
  ttl=1h

echo "🔗 Binding Kubernetes auth role: minio..."
vault_cmd write auth/kubernetes/role/minio \
  bound_service_account_names=default,minio-sa \
  bound_service_account_namespaces=minio \
  policies=minio-policy \
  ttl=1h

echo "🔗 Binding Kubernetes auth role: argocd..."
vault_cmd write auth/kubernetes/role/argocd \
  bound_service_account_names=default,argocd-sa,argocd-notifications-controller \
  bound_service_account_namespaces=argocd \
  policies=argocd-policy \
  ttl=1h

# ------------------------------------------------------------------------------
# 7. Seed Initial Secrets
# ------------------------------------------------------------------------------
# Values are piped as JSON on stdin (`vault kv put <path> -`) so they never
# appear in process arguments. Existing secrets are left alone unless
# VAULT_RESEED=true.
seed_secret() {
  local path="$1" json="$2"
  if [[ "${VAULT_RESEED:-false}" != "true" ]] && vault_cmd kv get -mount=secret "${path}" &>/dev/null; then
    echo "ℹ️  secret/${path} already exists; leaving it unchanged."
    return
  fi
  echo "🌱 Seeding secret/${path}..."
  if [[ "${USE_KUBECTL}" == "true" ]]; then
    printf '%s\n' "${json}" | kubectl exec -i -n "${VAULT_NAMESPACE}" "${VAULT_POD}" -- \
      env VAULT_TOKEN="${VAULT_TOKEN:-}" vault kv put -mount=secret "${path}" - > /dev/null
  else
    printf '%s\n' "${json}" | vault kv put -mount=secret "${path}" - > /dev/null
  fi
}

warn_placeholder() {
  if [[ -z "${!1:-}" ]]; then
    echo "⚠️  ${1} is not set; seeding a placeholder value. Replace it in Vault before relying on it."
  fi
}
for var in POKE_DB_PASSWORD MINIO_ROOT_PASSWORD GITHUB_APP_ID GITHUB_APP_INSTALLATION_ID GITHUB_APP_PRIVATE_KEY; do
  warn_placeholder "${var}"
done

POKE_DB_PASSWORD="${POKE_DB_PASSWORD:-postgres}"
seed_secret poke-db/api "$(jq -n --arg pw "${POKE_DB_PASSWORD}" '{DB_PASSWORD: $pw}')"
seed_secret poke-db/postgres "$(jq -n --arg pw "${POKE_DB_PASSWORD}" '{POSTGRES_PASSWORD: $pw}')"

seed_secret minio "$(jq -n \
  --arg user "${MINIO_ROOT_USER:-minioadmin}" \
  --arg pw "${MINIO_ROOT_PASSWORD:-minioadminpassword}" \
  '{MINIO_ROOT_USER: $user, MINIO_ROOT_PASSWORD: $pw}')"

# Key names must match the $-references in platform/argocd/files/notifications.yaml.
seed_secret argocd/notifications "$(jq -n \
  --arg id "${GITHUB_APP_ID:-12345}" \
  --arg inst "${GITHUB_APP_INSTALLATION_ID:-67890}" \
  --arg key "${GITHUB_APP_PRIVATE_KEY:-placeholder}" \
  '{"github-app-id": $id, "github-installation-id": $inst, "github-privateKey": $key}')"

echo ""
echo "================================================================="
echo "🎉 HashiCorp Vault initialization and bootstrapping complete!"
echo "================================================================="
