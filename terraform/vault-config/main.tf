# Vault's in-cluster configuration: ACL policies and Kubernetes auth.
# Apply with scripts/apply-vault-config.sh (ansible/rebuild.yml does this).
module "vault" {
  source = "../modules/vault"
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
