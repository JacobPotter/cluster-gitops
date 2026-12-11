terraform {
  # The S3 backend's use_lockfile needs Terraform 1.10+ (import blocks with
  # for_each need 1.7+).
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}
