# This stack creates the bucket it stores its own state in. The first apply
# runs on local state through a temporary, git-ignored backend_override.tf;
# the owner then deletes the override and migrates into this backend
# (docs/terraform-state.md, runbook steps 1 and 2).
#
# Backend blocks can't use variables, so every value is literal. The profile is
# set here rather than taken from AWS_PROFILE so the backend always reaches the
# paid account, and allowed_account_ids refuses any other account.
terraform {
  backend "s3" {
    bucket              = "webwizards-tfstate-124393376418"
    key                 = "state-backend/terraform.tfstate"
    region              = "us-east-2"
    profile             = "dns-paid"
    allowed_account_ids = ["124393376418"]
    encrypt             = true
    use_lockfile        = true
  }
}
