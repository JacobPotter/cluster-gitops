# Tailscale subnet router: read-only on its auth key at
# secret/tailscale/subnet-router.
path "secret/data/tailscale/subnet-router" {
  capabilities = ["read"]
}

path "secret/metadata/tailscale/subnet-router" {
  capabilities = ["read", "list"]
}
