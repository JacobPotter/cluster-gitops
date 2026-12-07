# Each service user's credentials in Vault KV-v2, the source of truth for the
# user's secret (users.tf reads it back) and for the Vault Secrets Operator
# (poke-db syncs secret/poke-db/minio into poke-db-minio-secret).
#
# The secret is an ephemeral random password written through write-only
# data_json_wo: it never reaches state, and it is written only on create or
# when credential_version changes. To rotate: bump credential_version; Vault
# gets a new value first, then each user is updated from it. If a Vault secret
# is lost while MinIO keeps its user, bump credential_version to re-sync.

ephemeral "random_password" "user" {
  for_each = local.users

  length  = 40
  special = false
}

resource "vault_kv_secret_v2" "user" {
  for_each = local.users

  mount = var.vault_kv_mount
  name  = each.value.vault_path
  data_json_wo = jsonencode({
    AWS_ACCESS_KEY_ID     = each.key
    AWS_SECRET_ACCESS_KEY = ephemeral.random_password.user[each.key].result
    S3_ENDPOINT           = var.s3_endpoint
    S3_BUCKET             = each.value.bucket
    S3_REGION             = var.s3_region
  })
  data_json_wo_version = var.credential_version
}
