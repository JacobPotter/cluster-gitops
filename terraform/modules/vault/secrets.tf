# Baseline secrets, seeded once.
#
# Values go through write-only attributes (data_json_wo), so they never reach
# Terraform state or plans. Terraform writes a secret only when it creates it:
# ignore_changes on data_json_wo_version keeps later applies from overwriting
# it, including secrets that were imported (whose config-only flags are also
# ignored, since import leaves them unset). After that, Vault is the source of
# truth; rotate values in Vault (README: Secret Management & Rotation Runbook).
#
# Generated passwords are ephemeral: regenerated on every run, used only when
# a secret is created. Key names must match the consumers: apps/poke-db,
# apps/portfolio, platform/minio, platform/argocd/files/notifications.yaml and
# platform/grafana.

locals {
  placeholder = "REPLACE_ME"
}

ephemeral "random_password" "poke_db" {
  length  = 32
  special = false
}

ephemeral "random_password" "minio_root" {
  length  = 32
  special = false
}

ephemeral "random_password" "grafana_admin" {
  length  = 32
  special = false
}

resource "vault_kv_secret_v2" "poke_db_api" {
  mount = vault_mount.kv.path
  name  = "poke-db/api"
  data_json_wo = jsonencode({
    DB_PASSWORD = coalesce(var.poke_db_password, ephemeral.random_password.poke_db.result)
  })
  data_json_wo_version = 1

  lifecycle {
    # delete_all_versions and disable_read are unset on imported secrets.
    ignore_changes = [data_json_wo_version, delete_all_versions, disable_read]
  }
}

# Same value as poke-db/api DB_PASSWORD when both are created in one run.
resource "vault_kv_secret_v2" "poke_db_postgres" {
  mount = vault_mount.kv.path
  name  = "poke-db/postgres"
  data_json_wo = jsonencode({
    POSTGRES_PASSWORD = coalesce(var.poke_db_password, ephemeral.random_password.poke_db.result)
  })
  data_json_wo_version = 1

  lifecycle {
    # delete_all_versions and disable_read are unset on imported secrets.
    ignore_changes = [data_json_wo_version, delete_all_versions, disable_read]
  }
}

resource "vault_kv_secret_v2" "minio" {
  mount = vault_mount.kv.path
  name  = "minio"
  data_json_wo = jsonencode({
    MINIO_ROOT_USER     = coalesce(var.minio_root_user, "minio-admin")
    MINIO_ROOT_PASSWORD = coalesce(var.minio_root_password, ephemeral.random_password.minio_root.result)
  })
  data_json_wo_version = 1

  lifecycle {
    # delete_all_versions and disable_read are unset on imported secrets.
    ignore_changes = [data_json_wo_version, delete_all_versions, disable_read]
  }
}

resource "vault_kv_secret_v2" "grafana" {
  mount = vault_mount.kv.path
  name  = "grafana"
  data_json_wo = jsonencode({
    "admin-user"     = coalesce(var.grafana_admin_user, "admin")
    "admin-password" = coalesce(var.grafana_admin_password, ephemeral.random_password.grafana_admin.result)
  })
  data_json_wo_version = 1

  lifecycle {
    # delete_all_versions and disable_read are unset on imported secrets.
    ignore_changes = [data_json_wo_version, delete_all_versions, disable_read]
  }
}

# GHCR pull credentials for the private portfolio image (a GitHub PAT with only
# read:packages). Without TF_VAR values, placeholders are seeded and must be
# replaced in Vault; until then the portfolio pod cannot pull its image.
resource "vault_kv_secret_v2" "portfolio_ghcr" {
  mount = vault_mount.kv.path
  name  = "portfolio/ghcr"
  data_json_wo = jsonencode({
    username = coalesce(var.ghcr_username, local.placeholder)
    token    = coalesce(var.ghcr_token, local.placeholder)
  })
  data_json_wo_version = 1

  lifecycle {
    # delete_all_versions and disable_read are unset on imported secrets.
    ignore_changes = [data_json_wo_version, delete_all_versions, disable_read]
  }
}

# GitHub App credentials for Argo CD notifications cannot be generated: without
# TF_VAR values, placeholders are seeded and must be replaced in Vault.
resource "vault_kv_secret_v2" "argocd_notifications" {
  mount = vault_mount.kv.path
  name  = "argocd/notifications"
  data_json_wo = jsonencode({
    "github-app-id"          = coalesce(var.github_app_id, local.placeholder)
    "github-installation-id" = coalesce(var.github_app_installation_id, local.placeholder)
    "github-privateKey"      = coalesce(var.github_app_private_key, local.placeholder)
  })
  data_json_wo_version = 1

  lifecycle {
    # delete_all_versions and disable_read are unset on imported secrets.
    ignore_changes = [data_json_wo_version, delete_all_versions, disable_read]
  }
}
