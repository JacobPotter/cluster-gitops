# KV-v2 secrets engine that every workload secret lives in.
resource "vault_mount" "kv" {
  path    = "secret"
  type    = "kv"
  options = { version = "2" }
}
