# Service users, one per workload, each attached only to one policy: its bucket's
# read/write policy unless `policy` names a narrower one.
# The access key is the user name. The secret lives in Vault (vault_sync.tf)
# and each user reads it back ephemerally, so a user that is created again
# (deleted out of band, or MinIO lost its data) always gets the value Vault
# holds, and the secret never reaches Terraform state.

locals {
  users = {
    "poke-db-worker" = {
      bucket     = var.assets_bucket
      vault_path = "poke-db/minio"
    }
    # Generic name: no Velero yet; a backup tool can reuse these credentials.
    "backup-agent" = {
      bucket     = var.backups_bucket
      vault_path = "backup-agent/minio"
    }
    "herbal-natural-media" = {
      bucket     = var.media_bucket
      vault_path = "herbal-natural/minio"
    }
    "herbal-natural-preview-media" = {
      bucket     = var.media_previews_bucket
      vault_path = "herbal-natural-preview/minio"
    }
    "herbal-natural-backup" = {
      bucket     = var.backups_bucket
      vault_path = "herbal-natural/backup"
      policy     = minio_iam_policy.herbal_natural_backup.name
    }
  }
}

# Pinned to the version Terraform wrote. While that secret is being created or
# rotated its version is unknown at plan time, which defers this read until
# after the write; depends_on alone would read at plan time, too early.
ephemeral "vault_kv_secret_v2" "user" {
  for_each = local.users

  mount   = vault_kv_secret_v2.user[each.key].mount
  name    = vault_kv_secret_v2.user[each.key].name
  version = tonumber(vault_kv_secret_v2.user[each.key].metadata["version"])
}

resource "minio_iam_user" "this" {
  for_each = local.users

  name              = each.key
  secret_wo         = ephemeral.vault_kv_secret_v2.user[each.key].data["AWS_SECRET_ACCESS_KEY"]
  secret_wo_version = var.credential_version
}

resource "minio_iam_user_policy_attachment" "this" {
  for_each = local.users

  user_name   = minio_iam_user.this[each.key].name
  policy_name = try(each.value.policy, minio_iam_policy.bucket_rw["${each.value.bucket}-rw"].name)
}
