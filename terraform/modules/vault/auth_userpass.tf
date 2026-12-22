# Username/password login for people, so day-to-day work doesn't use the root
# token. Keep the root token for rebuilds and recovery.
resource "vault_auth_backend" "userpass" {
  type = "userpass"
  path = "userpass"
}

# Used only when no admin_password is given: nobody knows it, so set a real one
# with the root token (README: Vault admin user).
ephemeral "random_password" "admin" {
  length  = 32
  special = false
}

# The password is write-only (never in state) and sent only when the user is
# created; change it in Vault afterwards.
resource "vault_userpass_auth_backend_user" "admin" {
  mount               = vault_auth_backend.userpass.path
  username            = var.admin_username
  password_wo         = coalesce(var.admin_password, ephemeral.random_password.admin.result)
  password_wo_version = 1
  token_policies      = [vault_policy.this["admin-policy"].name]
  token_ttl           = 3600
  token_max_ttl       = 28800
}
