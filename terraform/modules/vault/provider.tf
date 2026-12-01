terraform {
  required_providers {
    vault = {
      source  = "hashicorp/vault"
      version = "~> 4.0"
    }
  }
}

provider "vault" {}

data "vault_auth_backend" "kubernetes" {
  path = "kubernetes"
}
