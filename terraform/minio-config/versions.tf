terraform {
  required_version = ">= 1.11.0"

  required_providers {
    minio = {
      source  = "aminueza/minio"
      version = "~> 3.48"
    }
    vault = {
      source  = "hashicorp/vault"
      version = "~> 5.14"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
  }
}
