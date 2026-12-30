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
# apps/portfolio, apps/wwsd-site, apps/herbal-natural, platform/minio, platform/argocd/files/notifications.yaml,
# platform/grafana, platform/cert-manager, platform/dns and platform/tailscale.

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

# GHCR pull credentials (a GitHub PAT with only read:packages) and SMTP settings
# for the Web Wizards site. Always seeded as placeholders and replaced in Vault.
# Until then the pods cannot pull their images, and the contact service refuses
# to start because the placeholder is not an email address.
resource "vault_kv_secret_v2" "wwsd_site_ghcr" {
  mount = vault_mount.kv.path
  name  = "wwsd-site/ghcr"
  data_json_wo = jsonencode({
    username = local.placeholder
    token    = local.placeholder
  })
  data_json_wo_version = 1

  lifecycle {
    # delete_all_versions and disable_read are unset on imported secrets.
    ignore_changes = [data_json_wo_version, delete_all_versions, disable_read]
  }
}

resource "vault_kv_secret_v2" "wwsd_site_smtp" {
  mount = vault_mount.kv.path
  name  = "wwsd-site/smtp"
  data_json_wo = jsonencode({
    SMTP_USERNAME = local.placeholder
    SMTP_PASSWORD = local.placeholder
    MAIL_FROM     = local.placeholder
    MAIL_TO       = local.placeholder
  })
  data_json_wo_version = 1

  lifecycle {
    # delete_all_versions and disable_read are unset on imported secrets.
    ignore_changes = [data_json_wo_version, delete_all_versions, disable_read]
  }
}

# GHCR pull credentials (a GitHub PAT with only read:packages) and the Wix OAuth
# client ID for the Herbal Natural storefront. Seeded as placeholders and replaced
# in Vault; until then the pod cannot pull its image.
resource "vault_kv_secret_v2" "herbal_natural_ghcr" {
  mount = vault_mount.kv.path
  name  = "herbal-natural/ghcr"
  data_json_wo = jsonencode({
    username = local.placeholder
    token    = local.placeholder
  })
  data_json_wo_version = 1

  lifecycle {
    # delete_all_versions and disable_read are unset on imported secrets.
    ignore_changes = [data_json_wo_version, delete_all_versions, disable_read]
  }
}

resource "vault_kv_secret_v2" "herbal_natural_wix" {
  mount = vault_mount.kv.path
  name  = "herbal-natural/wix"
  data_json_wo = jsonencode({
    WIX_CLIENT_ID = local.placeholder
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

# Route53 access keys of the IAM users in terraform/dns, created out of band
# with `aws iam create-access-key`. Without TF_VAR values, placeholders are
# seeded and must be replaced in Vault; until then DNS-01 challenges
# (cert-manager) and apex A updates (DDNS) fail with an auth error.
resource "vault_kv_secret_v2" "cert_manager_route53" {
  mount = vault_mount.kv.path
  name  = "cert-manager/route53"
  data_json_wo = jsonencode({
    "access-key-id"     = coalesce(var.cert_manager_route53_access_key_id, local.placeholder)
    "secret-access-key" = coalesce(var.cert_manager_route53_secret_access_key, local.placeholder)
  })
  data_json_wo_version = 1

  lifecycle {
    # delete_all_versions and disable_read are unset on imported secrets.
    ignore_changes = [data_json_wo_version, delete_all_versions, disable_read]
  }
}

resource "vault_kv_secret_v2" "ddns" {
  mount = vault_mount.kv.path
  name  = "dns/ddns"
  data_json_wo = jsonencode({
    "access-key-id"     = coalesce(var.ddns_route53_access_key_id, local.placeholder)
    "secret-access-key" = coalesce(var.ddns_route53_secret_access_key, local.placeholder)
  })
  data_json_wo_version = 1

  lifecycle {
    # delete_all_versions and disable_read are unset on imported secrets.
    ignore_changes = [data_json_wo_version, delete_all_versions, disable_read]
  }
}

# Medusa (apps/herbal-natural). The secrets and password are generated here.
ephemeral "random_password" "herbal_natural" {
  for_each = toset(["jwt", "cookie", "postgres"])

  length  = 48
  special = false # the database password goes into a URL
}

resource "vault_kv_secret_v2" "herbal_natural_medusa" {
  mount = vault_mount.kv.path
  name  = "herbal-natural/medusa"
  data_json_wo = jsonencode({
    JWT_SECRET    = ephemeral.random_password.herbal_natural["jwt"].result
    COOKIE_SECRET = ephemeral.random_password.herbal_natural["cookie"].result
  })
  data_json_wo_version = 1

  lifecycle {
    # delete_all_versions and disable_read are unset on imported secrets.
    ignore_changes = [data_json_wo_version, delete_all_versions, disable_read]
  }
}

resource "vault_kv_secret_v2" "herbal_natural_postgres" {
  mount = vault_mount.kv.path
  name  = "herbal-natural/postgres"
  data_json_wo = jsonencode({
    POSTGRES_PASSWORD = ephemeral.random_password.herbal_natural["postgres"].result
  })
  data_json_wo_version = 1

  lifecycle {
    # delete_all_versions and disable_read are unset on imported secrets.
    ignore_changes = [data_json_wo_version, delete_all_versions, disable_read]
  }
}

# Seeded empty rather than with a placeholder: Medusa turns Stripe on whenever
# the key is set. Replace both values in Vault.
resource "vault_kv_secret_v2" "herbal_natural_stripe" {
  mount = vault_mount.kv.path
  name  = "herbal-natural/stripe"
  data_json_wo = jsonencode({
    STRIPE_API_KEY        = ""
    STRIPE_WEBHOOK_SECRET = ""
  })
  data_json_wo_version = 1

  lifecycle {
    # delete_all_versions and disable_read are unset on imported secrets.
    ignore_changes = [data_json_wo_version, delete_all_versions, disable_read]
  }
}

# Google Workspace mailbox for order confirmations and password resets. Seeded
# empty: Medusa sends no email until MAIL_FROM is set. Replace the values in Vault.
resource "vault_kv_secret_v2" "herbal_natural_smtp" {
  mount = vault_mount.kv.path
  name  = "herbal-natural/smtp"
  data_json_wo = jsonencode({
    SMTP_USERNAME = ""
    SMTP_PASSWORD = ""
    MAIL_FROM     = ""
  })
  data_json_wo_version = 1

  lifecycle {
    # delete_all_versions and disable_read are unset on imported secrets.
    ignore_changes = [data_json_wo_version, delete_all_versions, disable_read]
  }
}

# The same for Herbal Natural previews, so they never see production secrets.
# All previews share these (role herbal-natural-preview).
ephemeral "random_password" "herbal_natural_preview" {
  for_each = toset(["jwt", "cookie", "postgres", "admin"])

  length  = 48
  special = false # the database password goes into a URL
}

resource "vault_kv_secret_v2" "herbal_natural_preview_medusa" {
  mount = vault_mount.kv.path
  name  = "herbal-natural-preview/medusa"
  data_json_wo = jsonencode({
    JWT_SECRET    = ephemeral.random_password.herbal_natural_preview["jwt"].result
    COOKIE_SECRET = ephemeral.random_password.herbal_natural_preview["cookie"].result
  })
  data_json_wo_version = 1

  lifecycle {
    # delete_all_versions and disable_read are unset on imported secrets.
    ignore_changes = [data_json_wo_version, delete_all_versions, disable_read]
  }
}

resource "vault_kv_secret_v2" "herbal_natural_preview_postgres" {
  mount = vault_mount.kv.path
  name  = "herbal-natural-preview/postgres"
  data_json_wo = jsonencode({
    POSTGRES_PASSWORD = ephemeral.random_password.herbal_natural_preview["postgres"].result
  })
  data_json_wo_version = 1

  lifecycle {
    # delete_all_versions and disable_read are unset on imported secrets.
    ignore_changes = [data_json_wo_version, delete_all_versions, disable_read]
  }
}

# Password of the Medusa admin each preview creates.
resource "vault_kv_secret_v2" "herbal_natural_preview_admin" {
  mount = vault_mount.kv.path
  name  = "herbal-natural-preview/admin"
  data_json_wo = jsonencode({
    ADMIN_PASSWORD = ephemeral.random_password.herbal_natural_preview["admin"].result
  })
  data_json_wo_version = 1

  lifecycle {
    # delete_all_versions and disable_read are unset on imported secrets.
    ignore_changes = [data_json_wo_version, delete_all_versions, disable_read]
  }
}

# Test-mode Stripe values only. Seeded empty, like production's.
resource "vault_kv_secret_v2" "herbal_natural_preview_stripe" {
  mount = vault_mount.kv.path
  name  = "herbal-natural-preview/stripe"
  data_json_wo = jsonencode({
    STRIPE_API_KEY        = ""
    STRIPE_WEBHOOK_SECRET = ""
  })
  data_json_wo_version = 1

  lifecycle {
    # delete_all_versions and disable_read are unset on imported secrets.
    ignore_changes = [data_json_wo_version, delete_all_versions, disable_read]
  }
}

# Access key of the crossplane-opentofu IAM user (terraform/state-backend), for
# the state of the modules Crossplane runs (docs/crossplane.md). Seeded as a
# placeholder and replaced in Vault.
resource "vault_kv_secret_v2" "crossplane_opentofu_state" {
  mount = vault_mount.kv.path
  name  = "crossplane/opentofu-state"
  data_json_wo = jsonencode({
    "access-key-id"     = local.placeholder
    "secret-access-key" = local.placeholder
  })
  data_json_wo_version = 1

  lifecycle {
    # delete_all_versions and disable_read are unset on imported secrets.
    ignore_changes = [data_json_wo_version, delete_all_versions, disable_read]
  }
}

# Tailscale OAuth client secret for the subnet router (docs/vpn.md), created in
# the Tailscale admin console. A placeholder is seeded without a TF_VAR value;
# until it is replaced in Vault the router pod cannot log in.
resource "vault_kv_secret_v2" "tailscale_subnet_router" {
  mount = vault_mount.kv.path
  name  = "tailscale/subnet-router"
  data_json_wo = jsonencode({
    authkey = coalesce(var.tailscale_auth_key, local.placeholder)
  })
  data_json_wo_version = 1

  lifecycle {
    # delete_all_versions and disable_read are unset on imported secrets.
    ignore_changes = [data_json_wo_version, delete_all_versions, disable_read]
  }
}
