# Remote state in the shared bucket (docs/terraform-state.md). Backend blocks
# can't use variables, so every value is literal.
terraform {
  backend "s3" {
    bucket              = "webwizards-tfstate-124393376418"
    key                 = "tailscale/terraform.tfstate"
    region              = "us-east-2"
    profile             = "dns-paid"
    allowed_account_ids = ["124393376418"]
    encrypt             = true
    use_lockfile        = true
  }
}
