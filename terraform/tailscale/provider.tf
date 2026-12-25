# The OAuth client needs the policy_file and dns scopes. Its ID and secret come
# from TF_VAR_tailscale_oauth_client_id and TF_VAR_tailscale_oauth_client_secret
# (never from a committed file). Terraform does not write the provider
# configuration to state, but a saved plan file (terraform plan -out) does hold
# the variable values, so delete any plan file after use.
provider "tailscale" {
  tailnet             = var.tailnet
  oauth_client_id     = var.tailscale_oauth_client_id
  oauth_client_secret = var.tailscale_oauth_client_secret
}
