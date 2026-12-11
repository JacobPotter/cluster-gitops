# Remote state in the shared bucket (docs/terraform-state.md). Backend blocks
# can't use variables, so every value is literal. The profile is fixed so the
# backend always reaches the paid account, whatever credentials the providers
# in this stack use, and allowed_account_ids refuses any other account.
terraform {
  backend "s3" {
    bucket              = "webwizards-tfstate-124393376418"
    key                 = "minio-config/terraform.tfstate"
    region              = "us-east-2"
    profile             = "dns-paid"
    allowed_account_ids = ["124393376418"]
    encrypt             = true
    use_lockfile        = true
  }
}
