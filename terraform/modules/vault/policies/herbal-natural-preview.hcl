# Herbal Natural previews: their own secrets, plus the shared pull credentials,
# Wix client ID and HCP Terraform token (each preview's Stripe webhook). Never production's database, Medusa, Stripe or backup secrets.
path "secret/data/herbal-natural-preview/*" {
  capabilities = ["read"]
}
path "secret/metadata/herbal-natural-preview/*" {
  capabilities = ["read", "list"]
}
path "secret/data/herbal-natural/ghcr" {
  capabilities = ["read"]
}
path "secret/metadata/herbal-natural/ghcr" {
  capabilities = ["read"]
}
path "secret/data/herbal-natural/wix" {
  capabilities = ["read"]
}
path "secret/metadata/herbal-natural/wix" {
  capabilities = ["read"]
}
path "secret/data/hcp-terraform/operator" {
  capabilities = ["read"]
}
path "secret/metadata/hcp-terraform/operator" {
  capabilities = ["read"]
}
