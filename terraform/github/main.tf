# External stack with local state, like vault-kms and dns: it needs a GitHub
# admin token rather than the cluster, so scripts/apply-terraform.sh skips it.
module "github" {
  source = "../modules/github"

  repository    = var.repository
  enforcement   = var.enforcement
  bypass_app_id = var.promoter_app_id
}
