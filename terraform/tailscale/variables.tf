variable "tailnet" {
  description = "Tailnet to manage. \"-\" is the tailnet the OAuth client belongs to."
  type        = string
  default     = "-"
}

variable "tailscale_oauth_client_id" {
  description = "OAuth client ID with the policy_file and dns scopes. Set via TF_VAR_tailscale_oauth_client_id."
  type        = string
}

variable "tailscale_oauth_client_secret" {
  description = "OAuth client secret (tskey-client-...). Set via TF_VAR_tailscale_oauth_client_secret."
  type        = string
  sensitive   = true
}

variable "overwrite_existing_policy" {
  description = <<-EOT
    Allow the first apply to replace a policy that is not Tailscale's default.
    Keep false unless you have exported the live policy and reviewed the plan:
    the policy file is replaced in full, so any rule not in policy.hujson is lost.
  EOT
  type        = bool
  default     = false
}

variable "split_dns_domains" {
  description = "Domains whose DNS queries go to the home resolver (docs/vpn.md, step 6)."
  type        = set(string)
  default = [
    "webwizards-lab",
    "home.arpa",
    "herbal.webwizardssoftware.com",
    "herbal-api.webwizardssoftware.com",
  ]
}

variable "home_dns_server" {
  description = "Blocky, the home DNS resolver, reachable from the tailnet through the subnet router."
  type        = string
  default     = "192.168.0.214"
}
