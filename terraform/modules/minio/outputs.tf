output "buckets" {
  description = "Managed bucket names."
  value       = sort([for b in minio_s3_bucket.this : b.bucket])
}

output "users" {
  description = "Service users and the Vault path holding their credentials."
  value       = { for name, u in local.users : name => "${var.vault_kv_mount}/${u.vault_path}" }
}
