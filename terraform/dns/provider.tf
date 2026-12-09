provider "aws" {
  region = var.aws_region
}

# Route53 Domains (registrar) is only served from us-east-1.
provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"
}
