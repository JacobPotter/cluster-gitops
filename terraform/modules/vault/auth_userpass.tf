# Username/password login for people, so day-to-day work doesn't use the root
# token. Keep the root token for rebuilds and recovery.
#
# The "admin" user itself is created once by scripts/apply-terraform.sh, not
# here: vault_userpass_auth_backend_user re-sends the password on every update,
# which would undo a password changed in Vault.
resource "vault_auth_backend" "userpass" {
  type = "userpass"
  path = "userpass"
}
