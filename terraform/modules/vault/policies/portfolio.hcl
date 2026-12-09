# Portfolio site (GHCR image pull credentials): read-only on secret/portfolio/*.
path "secret/data/portfolio/*" {
  capabilities = ["read"]
}

path "secret/metadata/portfolio/*" {
  capabilities = ["read", "list"]
}
