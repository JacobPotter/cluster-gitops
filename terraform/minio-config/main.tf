# MinIO buckets, lifecycle rules, service users and policies, and the users'
# credentials in Vault. Apply with scripts/apply-terraform.sh after
# terraform/vault-config (ansible/rebuild.yml does both).
module "minio" {
  source = "../modules/minio"

  credential_version = var.credential_version
}

output "buckets" {
  value = module.minio.buckets
}

output "users" {
  value = module.minio.users
}
