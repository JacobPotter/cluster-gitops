# MinIO root credentials: read-only on the single secret at secret/minio.
path "secret/data/minio" {
  capabilities = ["read"]
}

path "secret/metadata/minio" {
  capabilities = ["read", "list"]
}
