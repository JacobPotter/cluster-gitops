# Kubernetes ServiceAccount authentication. Vault runs in-cluster, so it
# reviews tokens with its own pod ServiceAccount and the in-cluster CA.
resource "vault_auth_backend" "kubernetes" {
  type = "kubernetes"
  path = var.kubernetes_auth_path
}

resource "vault_kubernetes_auth_backend_config" "this" {
  backend         = vault_auth_backend.kubernetes.path
  kubernetes_host = var.kubernetes_host
}

# Each role binds exactly one ServiceAccount (least privilege). Role names
# match the `vault.role` values used by the VaultAuth resources in the charts.
locals {
  roles = {
    "poke-db" = {
      service_accounts = ["poke-db-sa"]
      namespaces       = ["poke-db", "poke-db-pr-*"]
      policy           = "poke-db-policy"
    }
    "minio" = {
      service_accounts = ["minio-sa"]
      namespaces       = ["minio"]
      policy           = "minio-policy"
    }
    "argocd" = {
      service_accounts = ["argocd-notifications-controller"]
      namespaces       = ["argocd"]
      policy           = "argocd-policy"
    }
    "grafana" = {
      service_accounts = ["grafana"]
      namespaces       = ["monitoring"]
      policy           = "grafana-policy"
    }
    "portfolio" = {
      service_accounts = ["portfolio-sa"]
      namespaces       = ["portfolio", "portfolio-pr-*"]
      policy           = "portfolio-policy"
    }
    "wwsd-site" = {
      service_accounts = ["wwsd-site-sa"]
      namespaces       = ["wwsd-site"]
      policy           = "wwsd-site-policy"
    }
    "wwsd-site-preview" = {
      service_accounts = ["wwsd-site-sa"]
      namespaces       = ["wwsd-site-pr-*"]
      policy           = "wwsd-site-preview-policy"
    }
    "herbal-natural" = {
      service_accounts = ["herbal-natural-sa"]
      namespaces       = ["herbal-natural"]
      policy           = "herbal-natural-policy"
    }
    "herbal-natural-preview" = {
      service_accounts = ["herbal-natural-sa"]
      namespaces       = ["herbal-natural-pr-*"]
      policy           = "herbal-natural-preview-policy"
    }
    "cert-manager" = {
      service_accounts = ["cert-manager"]
      namespaces       = ["cert-manager"]
      policy           = "cert-manager-policy"
    }
    "ddns" = {
      service_accounts = ["ddns-updater"]
      namespaces       = ["dns"]
      policy           = "ddns-policy"
    }
    "tailscale" = {
      service_accounts = ["tailscale"]
      namespaces       = ["tailscale"]
      policy           = "tailscale-policy"
    }
    "crossplane" = {
      service_accounts = ["crossplane"]
      namespaces       = ["crossplane-system"]
      policy           = "crossplane-policy"
    }
  }
}

resource "vault_kubernetes_auth_backend_role" "this" {
  for_each = local.roles

  backend                          = vault_auth_backend.kubernetes.path
  role_name                        = each.key
  bound_service_account_names      = each.value.service_accounts
  bound_service_account_namespaces = each.value.namespaces
  token_policies                   = [vault_policy.this[each.value.policy].name]
  token_ttl                        = 3600

  depends_on = [vault_kubernetes_auth_backend_config.this]
}
