# Herbal Natural storefront (GHCR pull credentials and Wix client ID): read-only on secret/herbal-natural/*.
path "secret/data/herbal-natural/*" {
  capabilities = ["read"]
}

path "secret/metadata/herbal-natural/*" {
  capabilities = ["read", "list"]
}
