# Address and token come from VAULT_ADDR and VAULT_TOKEN
# (scripts/apply-vault-config.sh sets both); nothing secret lives here.
provider "vault" {}
