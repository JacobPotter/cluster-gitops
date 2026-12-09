# ACL policies, one HCL file per workload under policies/.
locals {
  policies = {
    "poke-db-policy"   = "poke-db.hcl"
    "minio-policy"     = "minio.hcl"
    "argocd-policy"    = "argocd.hcl"
    "grafana-policy"   = "grafana.hcl"
    "portfolio-policy" = "portfolio.hcl"
  }
}

resource "vault_policy" "this" {
  for_each = local.policies

  name   = each.key
  policy = file("${path.module}/policies/${each.value}")
}
