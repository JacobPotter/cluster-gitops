# Grafana admin credentials: read-only on the single secret at secret/grafana.
path "secret/data/grafana" {
  capabilities = ["read"]
}

path "secret/metadata/grafana" {
  capabilities = ["read", "list"]
}