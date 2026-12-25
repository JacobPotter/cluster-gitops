# The OAuth client needs the policy_file and dns scopes. Its ID and secret come
# from TF_VAR_tailscale_oauth_client_id and TF_VAR_tailscale_oauth_client_secret
# (never from a committed file). The client secret is sensitive, not ephemeral,
# so keep this stack's state in the private bucket only.
provider "tailscale" {
  tailnet             = var.tailnet
  oauth_client_id     = var.tailscale_oauth_client_id
  oauth_client_secret = var.tailscale_oauth_client_secret
}
