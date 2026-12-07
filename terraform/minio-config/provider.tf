# Vault address and token come from VAULT_ADDR and VAULT_TOKEN.
provider "vault" {}

# MinIO root credentials are read ephemerally from Vault (seeded by
# terraform/vault-config), so they never reach state. This is why MinIO is a
# separate stack: a provider cannot be configured from a secret that the same
# apply creates.
ephemeral "vault_kv_secret_v2" "minio_root" {
  mount = "secret"
  name  = "minio"
}

provider "minio" {
  minio_server   = var.minio_server
  minio_ssl      = false
  minio_user     = ephemeral.vault_kv_secret_v2.minio_root.data["MINIO_ROOT_USER"]
  minio_password = ephemeral.vault_kv_secret_v2.minio_root.data["MINIO_ROOT_PASSWORD"]
}
