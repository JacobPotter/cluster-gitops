# Argo CD notifications (GitHub App credentials): read-only on secret/argocd/*.
path "secret/data/argocd/*" {
  capabilities = ["read"]
}

path "secret/metadata/argocd/*" {
  capabilities = ["read", "list"]
}
