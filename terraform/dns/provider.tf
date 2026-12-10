provider "aws" {
  region              = var.aws_region
  allowed_account_ids = [var.aws_account_id]
}

# Route53 Domains (registrar) is only served from us-east-1.
provider "aws" {
  alias               = "us_east_1"
  region              = "us-east-1"
  allowed_account_ids = [var.aws_account_id]
}
