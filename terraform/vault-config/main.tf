# Vault's in-cluster configuration: KV mount, ACL policies, Kubernetes and
# userpass auth, and seed-once baseline secrets.
# Apply with scripts/apply-terraform.sh (ansible/rebuild.yml does this).
module "vault" {
  source = "../modules/vault"

  admin_password             = var.vault_admin_password
  poke_db_password           = var.poke_db_password
  minio_root_user            = var.minio_root_user
  minio_root_password        = var.minio_root_password
  grafana_admin_user         = var.grafana_admin_user
  grafana_admin_password     = var.grafana_admin_password
  github_app_id              = var.github_app_id
  github_app_installation_id = var.github_app_installation_id
  github_app_private_key     = var.github_app_private_key
  ghcr_username              = var.ghcr_username
  ghcr_token                 = var.ghcr_token

  cert_manager_route53_access_key_id     = var.cert_manager_route53_access_key_id
  cert_manager_route53_secret_access_key = var.cert_manager_route53_secret_access_key
  ddns_route53_access_key_id             = var.ddns_route53_access_key_id
  ddns_route53_secret_access_key         = var.ddns_route53_secret_access_key
  tailscale_auth_key                     = var.tailscale_auth_key
}

output "kubernetes_auth_path" {
  value = module.vault.kubernetes_auth_path
}

output "policy_names" {
  value = module.vault.policy_names
}

output "kubernetes_roles" {
  value = module.vault.kubernetes_roles
}
