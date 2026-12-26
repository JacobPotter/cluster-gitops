# Herbal Natural previews: their own secrets, plus the shared pull credentials and
# Wix client ID. Never production's database, Medusa, Stripe or backup secrets.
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
