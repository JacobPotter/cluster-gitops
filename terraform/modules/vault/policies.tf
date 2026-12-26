# ACL policies, one HCL file per workload under policies/.
locals {
  policies = {
    "admin-policy"                  = "admin.hcl"
    "poke-db-policy"                = "poke-db.hcl"
    "minio-policy"                  = "minio.hcl"
    "argocd-policy"                 = "argocd.hcl"
    "grafana-policy"                = "grafana.hcl"
    "portfolio-policy"              = "portfolio.hcl"
    "wwsd-site-policy"              = "wwsd-site.hcl"
    "wwsd-site-preview-policy"      = "wwsd-site-preview.hcl"
    "herbal-natural-policy"         = "herbal-natural.hcl"
    "herbal-natural-preview-policy" = "herbal-natural-preview.hcl"
    "cert-manager-policy"           = "cert-manager.hcl"
    "ddns-policy"                   = "ddns.hcl"
    "tailscale-policy"              = "tailscale.hcl"
    "crossplane-policy"             = "crossplane.hcl"
  }
}

resource "vault_policy" "this" {
  for_each = local.policies

  name   = each.key
  policy = file("${path.module}/policies/${each.value}")
}
