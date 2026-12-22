# Herbal Natural storefront and Medusa: read-only on secret/herbal-natural/*.
path "secret/data/herbal-natural/*" {
  capabilities = ["read"]
}

path "secret/metadata/herbal-natural/*" {
  capabilities = ["read", "list"]
}
