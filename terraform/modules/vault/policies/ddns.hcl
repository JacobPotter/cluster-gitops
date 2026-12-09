# DDNS updater Route53 credentials: read-only on the single secret at
# secret/dns/ddns.
path "secret/data/dns/ddns" {
  capabilities = ["read"]
}

path "secret/metadata/dns/ddns" {
  capabilities = ["read", "list"]
}
