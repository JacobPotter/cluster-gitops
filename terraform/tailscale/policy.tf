# The tailnet policy file. Import the live policy before the first plan (see
# README.md); the import makes the plan show every change, so no overwrite flag
# is needed. The policy is replaced in full, so this file is the source of truth
# once it is applied.
resource "tailscale_acl" "this" {
  acl = file("${path.module}/policy.hujson")
}
