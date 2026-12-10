# Web Wizards site previews: image pull credentials only, never the mailbox password.
path "secret/data/wwsd-site/ghcr" {
  capabilities = ["read"]
}

path "secret/metadata/wwsd-site/ghcr" {
  capabilities = ["read"]
}
