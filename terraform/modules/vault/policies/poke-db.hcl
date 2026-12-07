# poke-db API, Postgres, and preview environments: read-only on secret/poke-db/*.
path "secret/data/poke-db/*" {
  capabilities = ["read"]
}

path "secret/metadata/poke-db/*" {
  capabilities = ["read", "list"]
}
