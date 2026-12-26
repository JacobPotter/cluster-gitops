# Crossplane: read-only on the AWS key for its OpenTofu state at
# secret/crossplane/opentofu-state.
path "secret/data/crossplane/opentofu-state" {
  capabilities = ["read"]
}

path "secret/metadata/crossplane/opentofu-state" {
  capabilities = ["read"]
}
