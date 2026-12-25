# The tailnet policy file. policy.hujson is a starting point and must be merged
# with the live policy before the first apply (see README.md). The policy is
# replaced in full, so this file is the source of truth once it is applied.
resource "tailscale_acl" "this" {
  acl                        = file("${path.module}/policy.hujson")
  overwrite_existing_content = var.overwrite_existing_policy
}
