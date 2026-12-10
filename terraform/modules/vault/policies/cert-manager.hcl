# cert-manager Route53 DNS-01 credentials: read-only on the single secret at
# secret/cert-manager/route53.
path "secret/data/cert-manager/route53" {
  capabilities = ["read"]
}

path "secret/metadata/cert-manager/route53" {
  capabilities = ["read", "list"]
}
