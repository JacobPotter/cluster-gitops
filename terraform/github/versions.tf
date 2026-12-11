terraform {
  # The S3 backend's use_lockfile needs Terraform 1.10+.
  required_version = ">= 1.10.0"

  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.0"
    }
  }
}
