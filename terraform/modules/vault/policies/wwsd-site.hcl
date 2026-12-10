# Web Wizards site (GHCR pull and SMTP credentials): read-only on secret/wwsd-site/*.
path "secret/data/wwsd-site/*" {
  capabilities = ["read"]
}

path "secret/metadata/wwsd-site/*" {
  capabilities = ["read", "list"]
}
