output "kubernetes_auth_path" {
  description = "Mount path of the Kubernetes auth method."
  value       = vault_auth_backend.kubernetes.path
}

output "policy_names" {
  description = "Names of the managed ACL policies."
  value       = sort([for p in vault_policy.this : p.name])
}

output "kubernetes_roles" {
  description = "Names of the Kubernetes auth roles."
  value       = sort(keys(vault_kubernetes_auth_backend_role.this))
}
