terraform {
  # The S3 backend's use_lockfile needs Terraform 1.10+.
  required_version = ">= 1.10.0"

  required_providers {
    tailscale = {
      source  = "tailscale/tailscale"
      version = "~> 0.30"
    }
  }
}
