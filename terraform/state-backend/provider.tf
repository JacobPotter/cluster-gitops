# Credentials come from the operator's dns-paid profile (AWS_PROFILE=dns-paid),
# like terraform/dns. allowed_account_ids stops an apply in the wrong account.
provider "aws" {
  region              = var.aws_region
  allowed_account_ids = [var.aws_account_id]

  default_tags {
    tags = {
      ManagedBy = "Terraform"
      Stack     = "state-backend"
    }
  }
}
